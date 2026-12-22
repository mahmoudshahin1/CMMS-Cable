#!/usr/bin/env bash
# Disaster-recovery restore of a backup made by backup.sh.
#
# Usage: factory/restore.sh <backup-dir> [--yes]
#
# Procedure (verified by a restore drill, see docs/deployment/BACKUP_AND_RECOVERY.md):
#   1. verify SHA256SUMS of the backup, ask for confirmation
#   2. take a safety backup of the current state (if the DB is running)
#   3. stop the stack and MOVE the current database/storage directories aside
#      (nothing is deleted)
#   4. start a fresh database, create roles that services normally create on
#      first start, then pg_restore --clean --if-exists as supabase_admin
#   5. put back the storage files and start the whole stack
#
# On a NEW server: copy env.backup to deploy/.env first (same secrets), then run this.
# Test setups that keep Postgres in a named Docker volume can set
# CMMS_DB_NAMED_VOLUME=<volume>; that volume is then REMOVED in step 3.
source "$(dirname "$0")/lib.sh"

SRC="${1:-}"; YES="${2:-}"
[ -f "$SRC/db.dump" ] || die "Usage: $0 <backup-dir> [--yes]"
(cd "$SRC" && sha256sum -c SHA256SUMS >/dev/null) || die "checksum mismatch in $SRC"
if [ "$YES" != "--yes" ]; then
  read -r -p "Replace the CURRENT database and files with $SRC? Type RESTORE: " ans
  [ "$ans" = "RESTORE" ] || die "aborted"
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
if docker inspect -f '{{.State.Health.Status}}' "$DB_CONTAINER" 2>/dev/null | grep -q healthy; then
  log "1/5 safety backup of the current state"
  "$(dirname "$0")/backup.sh"
fi

log "2/5 stopping the stack and moving current data aside"
compose down >/dev/null 2>&1 || true
if [ -n "${CMMS_DB_NAMED_VOLUME:-}" ]; then
  docker volume rm "$CMMS_DB_NAMED_VOLUME" >/dev/null
else
  [ -d "$DEPLOY_DIR/volumes/db/data" ] && mv "$DEPLOY_DIR/volumes/db/data" "$DEPLOY_DIR/volumes/db/data.pre_restore_$STAMP"
fi
[ -d "$DEPLOY_DIR/volumes/storage" ] && mv "$DEPLOY_DIR/volumes/storage" "$DEPLOY_DIR/volumes/storage.pre_restore_$STAMP"
mkdir -p "$DEPLOY_DIR/volumes/storage"

log "3/5 starting a fresh database"
compose up -d --no-deps db >/dev/null
for _ in $(seq 1 90); do
  docker inspect -f '{{.State.Health.Status}}' "$DB_CONTAINER" 2>/dev/null | grep -q healthy && break
  sleep 2
done
require_running_db

PGPW="$(env_get POSTGRES_PASSWORD)"; DB="$(env_get POSTGRES_DB)"
su() { docker exec -i -e PGPASSWORD="$PGPW" "$DB_CONTAINER" "$@"; }

if [ -f "$SRC/vault.key" ]; then
  docker exec -i -u root "$DB_CONTAINER" sh -c 'cat > /etc/postgresql-custom/pgsodium_root.key && chown postgres:postgres /etc/postgresql-custom/pgsodium_root.key && chmod 600 /etc/postgresql-custom/pgsodium_root.key' < "$SRC/vault.key"
  docker restart "$DB_CONTAINER" >/dev/null
  for _ in $(seq 1 60); do docker inspect -f '{{.State.Health.Status}}' "$DB_CONTAINER" 2>/dev/null | grep -q healthy && break; sleep 2; done
  require_running_db
fi

log "4/5 restoring database"
# Roles created lazily by services (e.g. supabase_realtime_admin) must exist
# before objects owned by / granted to them are restored.
grep -oE '^CREATE ROLE [A-Za-z0-9_"]+' "$SRC/roles.sql" | awk '{print $3}' | tr -d '"' |
  while read -r r; do
    printf "DO \$\$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='%s') THEN CREATE ROLE \"%s\" NOLOGIN; END IF; END \$\$;\n" "$r" "$r"
  done | su psql -q -v ON_ERROR_STOP=1 -U supabase_admin -d "$DB"
restore_as_clean_role "$SRC/db.dump" \
  || die "pg_restore failed. Previous data is untouched in volumes/*.pre_restore_$STAMP"

log "5/5 restoring storage files, bringing the database up to this version, starting all services"
tar -C "$DEPLOY_DIR/volumes" -xzf "$SRC/storage.tar.gz"
# The sign-in service asks the database about locked accounts: an older backup has no such
# function, and nobody could sign in. So the database is brought up to date before it starts.
"$(dirname "$0")/apply-migrations.sh"
compose up -d >/dev/null

for t in public.work_orders public.machines public.user_profiles auth.users storage.objects; do
  printf '  %-24s %s rows\n' "$t" "$(db_psql -tA -c "SELECT count(*) FROM $t")"
done
log "restore complete. Old data kept in volumes/*.pre_restore_$STAMP (delete after verification)."
log "Run factory/verify.sh and sign in to the dashboard to confirm."
