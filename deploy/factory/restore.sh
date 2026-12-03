#!/usr/bin/env bash
# Restores a backup made by backup.sh into the running LOCAL stack.
#
# Usage: factory/restore.sh <backup-dir> [--yes]
#
# Safety: before touching anything it takes a fresh "pre-restore" backup of
# the current state, verifies the checksums of the backup being restored, and
# asks for confirmation (unless --yes). The database is restored into a new
# database first and only swapped in after pg_restore succeeded.
source "$(dirname "$0")/lib.sh"
require_running_db

SRC="${1:-}"; YES="${2:-}"
[ -d "$SRC" ] || die "Usage: $0 <backup-dir> [--yes]"
(cd "$SRC" && sha256sum -c SHA256SUMS >/dev/null) || die "checksum mismatch in $SRC"

if [ "$YES" != "--yes" ]; then
  read -r -p "Restore $SRC over the CURRENT data? Type RESTORE: " ans
  [ "$ans" = "RESTORE" ] || die "aborted"
fi

log "safety backup of current state first"
"$(dirname "$0")/backup.sh"

DB="$(env_get POSTGRES_DB)"; TMPDB="${DB}_restore_$$"
PGPW="$(env_get POSTGRES_PASSWORD)"
log "stopping API services (db stays up)"
compose stop auth rest realtime storage functions meta studio supavisor caddy api-gw >/dev/null

log "restoring into temporary database $TMPDB"
docker exec -e PGPASSWORD="$PGPW" "$DB_CONTAINER" createdb -U postgres -T template0 "$TMPDB"
if ! docker exec -i -e PGPASSWORD="$PGPW" "$DB_CONTAINER" \
     pg_restore -U postgres -d "$TMPDB" --no-owner --role=postgres --exit-on-error < "$SRC/db.dump"; then
  docker exec -e PGPASSWORD="$PGPW" "$DB_CONTAINER" dropdb -U postgres "$TMPDB" || true
  compose start >/dev/null
  die "pg_restore failed; current database left untouched"
fi

log "swapping databases ($DB -> ${DB}_pre_restore_$$, $TMPDB -> $DB)"
docker exec -i -e PGPASSWORD="$PGPW" "$DB_CONTAINER" psql -X -v ON_ERROR_STOP=1 -U postgres -d template1 <<SQL
SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname IN ('$DB','$TMPDB') AND pid <> pg_backend_pid();
ALTER DATABASE "$DB" RENAME TO "${DB}_pre_restore_$$";
ALTER DATABASE "$TMPDB" RENAME TO "$DB";
SQL

log "restoring storage files"
mv "$DEPLOY_DIR/volumes/storage" "$DEPLOY_DIR/volumes/storage.pre_restore_$$"
tar -C "$DEPLOY_DIR/volumes" -xzf "$SRC/storage.tar.gz"

compose start >/dev/null
log "restore complete. Previous data kept as database ${DB}_pre_restore_$$ and"
log "volumes/storage.pre_restore_$$ — drop them manually once verified."
