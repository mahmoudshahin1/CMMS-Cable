#!/usr/bin/env bash
# Live updates accept 200 devices at once by default. The factory has more people
# than that, so this raises it to 1000. Safe to run more than once.
# Usage (from deploy/): bash factory/raise-live-limit.sh
set -euo pipefail
source "$(dirname "$0")/lib.sh"

docker exec -i -e PGPASSWORD="$(env_get POSTGRES_PASSWORD)" "$DB_CONTAINER" \
  psql -v ON_ERROR_STOP=1 -X -q -U supabase_admin -d "$(env_get POSTGRES_DB)" \
  -c "UPDATE _realtime.tenants SET max_concurrent_users = GREATEST(max_concurrent_users, 1000), max_joins_per_second = GREATEST(max_joins_per_second, 500)"
log "live updates: up to 1000 devices. If devices are still refused after a minute, restart the realtime container."
