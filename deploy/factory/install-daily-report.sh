#!/usr/bin/env bash
# Puts the function that sends the daily report e-mail on the server. Safe to run again.
# Usage (from deploy/): bash factory/install-daily-report.sh
# Then: Admin page > الإيميل اليومي: type the company mail server, send a test, switch it on.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

FN_CONTAINER="${FN_CONTAINER:-supabase-edge-functions}"
SRC="$REPO_DIR/supabase/functions/daily-report"
[ -f "$SRC/index.ts" ] || die "Missing $SRC"
docker inspect "$FN_CONTAINER" >/dev/null 2>&1 || die "Container $FN_CONTAINER is not there. Start the stack first."

docker exec -u 0 "$FN_CONTAINER" mkdir -p /home/deno/functions/daily-report
for f in index.ts smtp.ts html.ts; do
  docker cp "$(host_path "$SRC/$f")" "$FN_CONTAINER:/home/deno/functions/daily-report/$f" >/dev/null
done
docker restart "$FN_CONTAINER" >/dev/null

# Without its key the function must answer "no": that shows it is there and closed.
ask="exec 3<>/dev/tcp/127.0.0.1/9000; printf 'POST /daily-report HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer $(env_get ANON_KEY)\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}' >&3; head -1 <&3"
for _ in $(seq 1 20); do
  answer="$(docker exec "$FN_CONTAINER" timeout 10 bash -c "$ask" 2>/dev/null || true)"
  case "$answer" in *" 403"*) log "daily report function is installed"; exit 0;; esac
  sleep 1
done
die "The function did not answer as expected (${answer:-no answer}). See: docker logs --tail 50 $FN_CONTAINER"
