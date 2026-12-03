#!/usr/bin/env bash
# Applies supabase/migrations/*.sql to the LOCAL stack in order, each in its own
# transaction, recording them in factory_meta.schema_migrations so re-runs only
# apply new files. Use for:
#   * a fresh install (no cloud data):    factory/apply-migrations.sh --seed
#   * after importing the cloud database: factory/apply-migrations.sh --baseline <last-version-already-in-cloud>
#     (marks everything up to that version as applied without running it,
#      then applies only newer migrations)
source "$(dirname "$0")/lib.sh"
require_running_db

SEED=0; BASELINE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --seed) SEED=1 ;;
    --baseline) BASELINE="${2:?version required}"; shift ;;
    *) die "Unknown option $1" ;;
  esac
  shift
done

db_psql <<'SQL'
CREATE SCHEMA IF NOT EXISTS factory_meta;
REVOKE ALL ON SCHEMA factory_meta FROM public, anon, authenticated;
CREATE TABLE IF NOT EXISTS factory_meta.schema_migrations (
  version TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  applied_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  baseline BOOLEAN NOT NULL DEFAULT false
);
SQL

applied=0; skipped=0
for f in "$REPO_DIR"/supabase/migrations/*.sql; do
  name="$(basename "$f")"; version="${name%%_*}"
  exists="$(db_psql -tA -c "SELECT 1 FROM factory_meta.schema_migrations WHERE version = '$version'")"
  if [ "$exists" = "1" ]; then skipped=$((skipped+1)); continue; fi
  if [ -n "$BASELINE" ] && [ "$version" \< "$BASELINE" -o "$version" = "$BASELINE" ]; then
    db_psql -c "INSERT INTO factory_meta.schema_migrations(version,name,baseline) VALUES ('$version','$name',true)"
    log "baseline  $name"; skipped=$((skipped+1)); continue
  fi
  log "applying  $name"
  { echo "BEGIN;"; cat "$f"; echo;
    echo "INSERT INTO factory_meta.schema_migrations(version,name) VALUES ('$version','$name');";
    echo "COMMIT;"; } | db_psql >/dev/null
  applied=$((applied+1))
done
log "migrations applied: $applied, already present/baseline: $skipped"

if [ "$SEED" = "1" ]; then
  log "loading supabase/seed.sql (reference data only)"
  db_psql < "$REPO_DIR/supabase/seed.sql" >/dev/null
fi

# PostgREST caches the schema; tell it to reload.
db_psql -c "NOTIFY pgrst, 'reload schema';" >/dev/null
log "done"
