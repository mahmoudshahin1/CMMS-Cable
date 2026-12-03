#!/usr/bin/env bash
# Copies every file listed in <export-dir>/storage_objects.tsv from Supabase
# Cloud Storage to the local Storage API (same bucket + same path, so the paths
# stored in work_orders.voice_note_url keep working). Read-only on the source.
#
# Usage:
#   SOURCE_URL='https://<ref>.supabase.co' SOURCE_SERVICE_ROLE_KEY='...' \
#     factory/migrate-storage.sh <export-dir>
# Re-runnable: files already present locally with the same size are skipped.
source "$(dirname "$0")/lib.sh"

SRC="${1:-}"
[ -f "$SRC/storage_objects.tsv" ] || die "Usage: $0 <export-dir>"
[ -n "${SOURCE_URL:-}" ] && [ -n "${SOURCE_SERVICE_ROLE_KEY:-}" ] \
  || die "Set SOURCE_URL and SOURCE_SERVICE_ROLE_KEY in the environment"

docker run --rm -i --network host \
  -e SOURCE_URL -e SOURCE_SERVICE_ROLE_KEY \
  -e TARGET_URL="$(local_api)" -e TARGET_KEY="$(env_get SERVICE_ROLE_KEY)" \
  -v "$(host_path "$SRC"):/data" -v "$(host_path "$DEPLOY_DIR/factory/migrate-storage.mjs"):/app/m.mjs:ro" \
  node:22-bookworm-slim node /app/m.mjs /data/storage_objects.tsv /data/storage_migration_report.tsv
