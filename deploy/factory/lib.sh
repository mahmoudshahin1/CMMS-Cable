#!/usr/bin/env bash
# Shared helpers for the factory scripts. Source it; do not run it.
set -euo pipefail

DEPLOY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_DIR="$(cd "$DEPLOY_DIR/.." && pwd)"
ENV_FILE="$DEPLOY_DIR/.env"
DB_CONTAINER="${DB_CONTAINER:-supabase-db}"

log()  { printf '\033[1;34m[cmms]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[cmms] WARN:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[cmms] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# Reads KEY from deploy/.env without echoing secrets.
env_get() {
  [ -f "$ENV_FILE" ] || die "Missing $ENV_FILE (run factory/setup-env.sh first)"
  local line
  line="$(grep -E "^$1=" "$ENV_FILE" | tail -n 1 || true)"
  line="${line#*=}"
  line="${line%\"}"; line="${line#\"}"
  printf '%s' "$line"
}

# Sets KEY=VALUE in deploy/.env (adds the key if missing).
env_set() {
  local key="$1" value="$2" tmp
  tmp="$(mktemp)"
  if grep -qE "^${key}=" "$ENV_FILE"; then
    awk -v k="$key" -v v="$value" 'BEGIN{FS=OFS="="} $1==k {print k "=" v; next} {print}' "$ENV_FILE" > "$tmp"
  else
    cat "$ENV_FILE" > "$tmp"; printf '%s=%s\n' "$key" "$value" >> "$tmp"
  fi
  cat "$tmp" > "$ENV_FILE"; rm -f "$tmp"
}

# Path usable in `docker run -v` (Git-Bash on Windows needs D:/... form).
host_path() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
export MSYS_NO_PATHCONV=1

compose() { (cd "$DEPLOY_DIR" && docker compose "$@"); }

# psql inside the db container as the postgres superuser (local stack only).
db_psql() {
  docker exec -i -e PGPASSWORD="$(env_get POSTGRES_PASSWORD)" \
    -e PGOPTIONS='-c client_min_messages=warning' "$DB_CONTAINER" \
    psql -v ON_ERROR_STOP=1 -X -q -U postgres -d "$(env_get POSTGRES_DB)" "$@"
}

# A temporary superuser with NO "ALTER DEFAULT PRIVILEGES". Restoring or
# importing as postgres/supabase_admin would silently re-grant anon /
# authenticated privileges that the migrations revoked (found in the restore
# drill). Objects keep the owners recorded in the dump; anything the temp role
# still owns at the end is reassigned to postgres.
clean_role_begin() {
  CLEAN_ROLE="cmms_restore_$$"; CLEAN_PW="$(openssl rand -hex 24)"
  docker exec -i -e PGPASSWORD="$(env_get POSTGRES_PASSWORD)" "$DB_CONTAINER" \
    psql -q -v ON_ERROR_STOP=1 -U supabase_admin -d "$(env_get POSTGRES_DB)" \
    -c "CREATE ROLE $CLEAN_ROLE LOGIN SUPERUSER PASSWORD '$CLEAN_PW'" >/dev/null
}
clean_psql() {
  docker exec -i -e PGPASSWORD="$CLEAN_PW" -e PGOPTIONS='-c client_min_messages=warning' \
    "$DB_CONTAINER" psql -q -v ON_ERROR_STOP=1 -X -h 127.0.0.1 -U "$CLEAN_ROLE" \
    -d "$(env_get POSTGRES_DB)" "$@"
}
clean_role_end() {
  [ -n "${CLEAN_ROLE:-}" ] || return 0
  docker exec -i -e PGPASSWORD="$(env_get POSTGRES_PASSWORD)" "$DB_CONTAINER" \
    psql -q -U supabase_admin -d "$(env_get POSTGRES_DB)" \
    -c "REASSIGN OWNED BY $CLEAN_ROLE TO postgres; DROP OWNED BY $CLEAN_ROLE; DROP ROLE $CLEAN_ROLE;" \
    >/dev/null || true
  CLEAN_ROLE=""
}
restore_as_clean_role() {
  local dump="$1" rc=0
  clean_role_begin
  docker exec -i -e PGPASSWORD="$CLEAN_PW" "$DB_CONTAINER" \
    pg_restore -h 127.0.0.1 -U "$CLEAN_ROLE" -d "$(env_get POSTGRES_DB)" \
    --clean --if-exists --exit-on-error < "$dump" || rc=$?
  clean_role_end
  return $rc
}

require_running_db() {
  docker inspect -f '{{.State.Health.Status}}' "$DB_CONTAINER" 2>/dev/null | grep -q healthy \
    || die "Database container $DB_CONTAINER is not healthy. Start the stack first."
}

# Local API base for scripts running ON the server (bypasses TLS/proxy).
local_api() { local p; p="$(env_get API_GW_HTTP_PORT)"; printf 'http://127.0.0.1:%s' "${p:-8000}"; }
