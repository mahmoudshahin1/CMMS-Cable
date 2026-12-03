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

compose() { (cd "$DEPLOY_DIR" && docker compose "$@"); }

# psql inside the db container as the postgres superuser (local stack only).
db_psql() {
  docker exec -i -e PGPASSWORD="$(env_get POSTGRES_PASSWORD)" \
    -e PGOPTIONS='-c client_min_messages=warning' "$DB_CONTAINER" \
    psql -v ON_ERROR_STOP=1 -X -q -U postgres -d "$(env_get POSTGRES_DB)" "$@"
}

require_running_db() {
  docker inspect -f '{{.State.Health.Status}}' "$DB_CONTAINER" 2>/dev/null | grep -q healthy \
    || die "Database container $DB_CONTAINER is not healthy. Start the stack first."
}

# Local API base for scripts running ON the server (bypasses TLS/proxy).
local_api() { local p; p="$(env_get API_GW_HTTP_PORT)"; printf 'http://127.0.0.1:%s' "${p:-8000}"; }
