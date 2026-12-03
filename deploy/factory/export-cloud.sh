#!/usr/bin/env bash
# READ-ONLY export of the Supabase Cloud database (source of truth).
#
# Usage:
#   SOURCE_DB_URL='postgresql://postgres.<ref>:<password>@<pooler-host>:5432/postgres' \
#     factory/export-cloud.sh [output-dir]
#
# * Every session is forced read-only (default_transaction_read_only=on), so a
#   bug here cannot modify production. Nothing is written to the source.
# * SOURCE_DB_URL is taken from the environment only (never stored, never
#   printed). Use the "Session pooler" or direct connection string from
#   Supabase Dashboard -> Project Settings -> Database.
# * Output goes OUTSIDE the repository (default /var/backups/cmms/...), mode 700.
source "$(dirname "$0")/lib.sh"

[ -n "${SOURCE_DB_URL:-}" ] || die "Set SOURCE_DB_URL in the environment (see header)."
OUT="${1:-/var/backups/cmms/cloud-export-$(date +%Y%m%d-%H%M%S)}"
case "$OUT" in "$REPO_DIR"*) die "Refusing to write production data inside the repository";; esac
umask 077; mkdir -p "$OUT"

PGIMAGE="${PGIMAGE:-supabase/postgres:17.6.1.136}"
pg() {  # run a pg client tool against the SOURCE, read-only
  docker run --rm -i --network "${SOURCE_DOCKER_NETWORK:-host}" \
    -e PGOPTIONS='-c default_transaction_read_only=on -c statement_timeout=0' \
    -e SOURCE_DB_URL \
    --entrypoint "$1" "$PGIMAGE" "${@:2}"
}

log "checking source connectivity (read-only)"
ro="$(pg psql "$SOURCE_DB_URL" -tAX -c 'SHOW default_transaction_read_only')"
[ "$ro" = "on" ] || die "could not enforce read-only session on source"
pg psql "$SOURCE_DB_URL" -tAX -c 'SELECT version()' > "$OUT/source_version.txt"

log "1/5 schema (public, private)"
pg pg_dump "$SOURCE_DB_URL" --schema-only --no-owner \
  --schema=public --schema=private --quote-all-identifiers > "$OUT/schema.sql"

log "2/5 data (public, private, auth users/identities, storage buckets)"
pg pg_dump "$SOURCE_DB_URL" --data-only --no-owner --quote-all-identifiers \
  --schema=public --schema=private --schema=auth --schema=storage \
  --exclude-table='auth.schema_migrations' \
  --exclude-table='auth.sessions' --exclude-table='auth.refresh_tokens' \
  --exclude-table='auth.mfa_amr_claims' --exclude-table='auth.flow_state' \
  --exclude-table='auth.one_time_tokens' \
  --exclude-table='storage.migrations' --exclude-table='storage.objects' \
  --exclude-table='storage.s3_multipart_uploads*' \
  > "$OUT/data.sql"

log "3/5 storage policies and realtime publication membership"
pg psql "$SOURCE_DB_URL" -tAX > "$OUT/storage_policies.sql" <<'SQL'
SELECT format('DROP POLICY IF EXISTS %I ON storage.objects; CREATE POLICY %I ON storage.objects AS %s FOR %s TO %s%s%s;',
  policyname, policyname, permissive, cmd, array_to_string(roles, ', '),
  CASE WHEN qual IS NOT NULL THEN ' USING (' || qual || ')' ELSE '' END,
  CASE WHEN with_check IS NOT NULL THEN ' WITH CHECK (' || with_check || ')' ELSE '' END)
FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' ORDER BY policyname;
SQL
pg psql "$SOURCE_DB_URL" -tAX > "$OUT/realtime_publication.sql" <<'SQL'
SELECT format('DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname=''supabase_realtime'' AND schemaname=%L AND tablename=%L) THEN ALTER PUBLICATION supabase_realtime ADD TABLE %I.%I; END IF; END $$;',
  schemaname, tablename, schemaname, tablename)
FROM pg_publication_tables WHERE pubname = 'supabase_realtime' ORDER BY 1;
SQL

log "4/5 inventory (exact row counts, object counts)"
pg psql "$SOURCE_DB_URL" -tAX -F $'\t' > "$OUT/inventory.tsv" <<'SQL'
SELECT 'rows', n.nspname || '.' || c.relname,
  (xpath('/row/c/text()', query_to_xml(format('SELECT count(*) AS c FROM %I.%I', n.nspname, c.relname), false, true, '')))[1]::text
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r','p') AND n.nspname IN ('public','private')
   OR (n.nspname = 'auth' AND c.relname IN ('users','identities'))
   OR (n.nspname = 'storage' AND c.relname IN ('buckets','objects'))
UNION ALL SELECT 'functions', n.nspname, count(*)::text FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('public','private') GROUP BY n.nspname
UNION ALL SELECT 'policies', schemaname, count(*)::text FROM pg_policies WHERE schemaname IN ('public','storage') GROUP BY schemaname
UNION ALL SELECT 'views', table_schema, count(*)::text FROM information_schema.views WHERE table_schema='public' GROUP BY table_schema
UNION ALL SELECT 'triggers', event_object_schema, count(DISTINCT trigger_name)::text FROM information_schema.triggers WHERE event_object_schema='public' GROUP BY event_object_schema
ORDER BY 1, 2;
SQL

log "5/5 storage object list (for factory/migrate-storage.sh)"
pg psql "$SOURCE_DB_URL" -tAX -F $'\t' -c \
  "SELECT bucket_id, name, coalesce(metadata->>'size','0'), coalesce(metadata->>'mimetype','application/octet-stream') FROM storage.objects ORDER BY bucket_id, name" \
  > "$OUT/storage_objects.tsv"

( cd "$OUT" && sha256sum *.sql *.tsv *.txt > SHA256SUMS )
log "export complete: $OUT"
log "tables: $(grep -c '^rows' "$OUT/inventory.tsv"), storage objects: $(wc -l < "$OUT/storage_objects.tsv")"
