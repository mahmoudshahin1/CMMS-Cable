#!/usr/bin/env bash
# Daily backup: database (pg_dump custom format, all schemas incl. auth/storage),
# storage files, edge functions and the .env (secrets!) into $BACKUP_DIR/<stamp>/.
# Keeps $BACKUP_RETENTION_DAYS days locally and, if BACKUP_REMOTE_DIR is set
# (e.g. a mounted NAS share), copies each backup there too.
#
# Cron (root):  15 2 * * *  /opt/cmms/deploy/factory/backup.sh >> /var/log/cmms-backup.log 2>&1
source "$(dirname "$0")/lib.sh"
require_running_db

DIR="$(env_get BACKUP_DIR)"; DIR="${DIR:-$DEPLOY_DIR/backups}"
KEEP="$(env_get BACKUP_RETENTION_DAYS)"; KEEP="${KEEP:-14}"
REMOTE="$(env_get BACKUP_REMOTE_DIR)"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$DIR/$STAMP"
umask 077
mkdir -p "$OUT"

log "dumping database -> $OUT/db.dump"
docker exec -e PGPASSWORD="$(env_get POSTGRES_PASSWORD)" "$DB_CONTAINER" \
  pg_dump -U postgres -d "$(env_get POSTGRES_DB)" -Fc -Z 6 --no-comments > "$OUT/db.dump"
docker exec -e PGPASSWORD="$(env_get POSTGRES_PASSWORD)" "$DB_CONTAINER" \
  pg_dumpall -U postgres --roles-only --no-role-passwords > "$OUT/roles.sql"

log "archiving storage files and functions"
tar -C "$DEPLOY_DIR/volumes" -czf "$OUT/storage.tar.gz" storage
tar -C "$REPO_DIR/supabase" -czf "$OUT/functions.tar.gz" functions
cp "$ENV_FILE" "$OUT/env.backup"
# The key that opens the saved mail and WhatsApp passwords. Without it they must be typed again.
docker exec "$DB_CONTAINER" cat /etc/postgresql-custom/pgsodium_root.key > "$OUT/vault.key" 2>/dev/null || { rm -f "$OUT/vault.key"; warn "vault key not found; mail and WhatsApp passwords would need typing again after a restore"; }

# Integrity: the dump must be readable and list the core tables.
docker exec -i "$DB_CONTAINER" pg_restore --list < "$OUT/db.dump" > "$OUT/db.toc"
for t in work_orders machines user_profiles; do
  grep -q "TABLE DATA public $t " "$OUT/db.toc" || die "backup TOC missing public.$t"
done
( cd "$OUT" && sha256sum db.dump roles.sql storage.tar.gz functions.tar.gz env.backup $([ -f vault.key ] && echo vault.key) > SHA256SUMS )
log "backup OK: $OUT ($(du -sh "$OUT" | cut -f1))"

if [ -n "$REMOTE" ]; then
  if [ -d "$REMOTE" ] && [ -w "$REMOTE" ]; then
    cp -r "$OUT" "$REMOTE/" && log "copied to $REMOTE/$STAMP"
  else
    warn "BACKUP_REMOTE_DIR=$REMOTE is not a writable directory; off-box copy SKIPPED"
  fi
else
  warn "BACKUP_REMOTE_DIR is empty: backups exist only on this server's disk"
fi

# Retention (local only; manage the NAS retention there).
find "$DIR" -mindepth 1 -maxdepth 1 -type d -name '20*' -mtime +"$KEEP" -print -exec rm -r {} + \
  | sed 's/^/[cmms] pruned /'
