#!/usr/bin/env bash
# Imports an export made by export-cloud.sh into a FRESH local stack
# (the database must not contain the app schema yet — do not run
# apply-migrations.sh before this). Then applies only the repo migrations
# that are newer than the cloud, and verifies row counts.
#
# Usage: factory/import-cloud.sh <export-dir> <baseline-version>
#   <baseline-version> = newest repo migration already present in the cloud
#   (see supabase/PRODUCTION_BASELINE.md), e.g. 20261108153924
source "$(dirname "$0")/lib.sh"
require_running_db

SRC="${1:-}"; BASELINE="${2:-}"
[ -d "$SRC" ] && [ -n "$BASELINE" ] || die "Usage: $0 <export-dir> <baseline-version>"
(cd "$SRC" && sha256sum -c SHA256SUMS >/dev/null) || die "checksum mismatch in $SRC"

existing="$(db_psql -tA -c "SELECT count(*) FROM information_schema.tables WHERE table_schema='public' AND table_name='work_orders'")"
[ "$existing" = "0" ] || die "public.work_orders already exists: import needs a fresh database."

su_psql() {  # supabase_admin is the superuser in the supabase/postgres image
  docker exec -i -e PGPASSWORD="$(env_get POSTGRES_PASSWORD)" "$DB_CONTAINER" \
    psql -v ON_ERROR_STOP=1 -X -q -U supabase_admin -d "$(env_get POSTGRES_DB)" "$@"
}

log "1/5 schema"
su_psql -c 'CREATE SCHEMA IF NOT EXISTS private;' >/dev/null
sed -e '/^CREATE SCHEMA "public";/d' -e '/^COMMENT ON SCHEMA "public"/d' \
    -e 's/^CREATE SCHEMA "private";/CREATE SCHEMA IF NOT EXISTS "private";/' \
    "$SRC/schema.sql" | su_psql >/dev/null

log "2/5 data (triggers disabled during load)"
{ echo "SET session_replication_role = replica;"; cat "$SRC/data.sql"; } | su_psql >/dev/null

log "3/5 storage policies + realtime publication"
su_psql < "$SRC/storage_policies.sql" >/dev/null
su_psql < "$SRC/realtime_publication.sql" >/dev/null

log "4/5 resetting sequences"
su_psql >/dev/null <<'SQL'
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT s.relname AS seq, n.nspname AS sch, t.relname AS tbl, a.attname AS col
    FROM pg_class s
    JOIN pg_depend d ON d.objid = s.oid AND d.deptype IN ('a','i')
    JOIN pg_class t ON t.oid = d.refobjid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = d.refobjsubid
    WHERE s.relkind = 'S' AND n.nspname IN ('public','private')
  LOOP
    EXECUTE format('SELECT setval(pg_get_serial_sequence(%L, %L), coalesce(max(%I), 0) + 1, false) FROM %I.%I',
                   r.sch || '.' || r.tbl, r.col, r.col, r.sch, r.tbl);
  END LOOP;
END $$;
SQL

log "5/5 newer repo migrations (baseline $BASELINE)"
"$(dirname "$0")/apply-migrations.sh" --baseline "$BASELINE"

log "verifying row counts against the cloud inventory"
REPORT="$SRC/import_verification.tsv"; fail=0
printf 'table\tcloud\tlocal\tstatus\n' > "$REPORT"
while IFS=$'\t' read -r kind obj cnt; do
  [ "$kind" = "rows" ] || continue
  [ "$obj" = "storage.objects" ] && continue   # copied by migrate-storage.sh
  local_cnt="$(db_psql -tA -c "SELECT count(*) FROM $obj" 2>/dev/null || echo MISSING)"
  status=OK; [ "$local_cnt" = "$cnt" ] || { status=MISMATCH; fail=1; }
  printf '%s\t%s\t%s\t%s\n' "$obj" "$cnt" "$local_cnt" "$status" >> "$REPORT"
done < "$SRC/inventory.tsv"
column -t -s $'\t' "$REPORT"
db_psql -c "NOTIFY pgrst, 'reload schema';" >/dev/null
[ "$fail" = "0" ] || die "row count mismatches — see $REPORT"
log "import verified: $REPORT"
log "Users keep their passwords; everyone must sign in again (new JWT secret)."
