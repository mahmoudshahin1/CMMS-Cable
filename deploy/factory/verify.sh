#!/usr/bin/env bash
# Health / security check of the running factory server. Exit code 1 if any
# check fails. Safe to run any time (read-only). Suitable for cron/monitoring:
#   */10 * * * * /opt/cmms/deploy/factory/verify.sh --quiet || <alert command>
source "$(dirname "$0")/lib.sh"
QUIET="${1:-}"
fails=0
ok()   { [ "$QUIET" = "--quiet" ] || printf '  \033[32mOK\033[0m   %s\n' "$*"; }
bad()  { printf '  \033[31mFAIL\033[0m %s\n' "$*"; fails=$((fails+1)); }

DOMAIN="$(env_get PROXY_DOMAIN)"
ANON="$(env_get ANON_KEY)"

# 1. Containers
while read -r name health; do
  case "$health" in healthy) ok "container $name";; *) bad "container $name is '$health'";; esac
done < <(compose ps -a --format '{{.Name}} {{if .Health}}{{.Health}}{{else}}{{.State}}{{end}}')

# 2. Endpoints through Caddy (same path the devices use)
code() { curl -sk -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:${2:-443}:127.0.0.1" "https://$DOMAIN:${2:-443}$1" -H "apikey: $ANON"; }
[ "$(code /)" = 200 ]                     && ok "web dashboard https://$DOMAIN/"      || bad "web dashboard not served"
[ "$(code /auth/v1/health)" = 200 ]       && ok "auth API"                            || bad "auth API"
[ "$(code '/rest/v1/')" -lt 500 ]         && ok "REST API"                            || bad "REST API"
[ "$(code /storage/v1/status)" -lt 500 ]  && ok "storage API"                         || bad "storage API"
[ "$(code / 8443)" = 401 ]                && ok "Studio requires a password"         || bad "Studio is not password-protected"

# 3. Nothing but Caddy listens on all interfaces
exposed="$(docker ps --format '{{.Names}} {{.Ports}}' | grep -E '0\.0\.0\.0:|\[::\]:' | grep -v '^cmms-caddy ' || true)"
[ -z "$exposed" ] && ok "only the proxy is exposed to the LAN" || bad "exposed ports: $exposed"

# 4. Database sanity
db_ok="$(db_psql -tA -c "SELECT count(*) FROM public.factory_roles WHERE code='ADMIN' AND web_access" 2>/dev/null || echo 0)"
[ "$db_ok" = 1 ] && ok "ADMIN role present with web access" || bad "ADMIN role missing/without web access"
admins="$(db_psql -tA -c "SELECT count(*) FROM public.user_profiles WHERE upper(role)='ADMIN' AND is_active" 2>/dev/null || echo 0)"
[ "${admins:-0}" -ge 1 ] && ok "$admins active admin(s)" || bad "no active admin (run factory/create-admin.sh)"
leak="$(db_psql -tA -c "SELECT has_table_privilege('anon','public.user_profiles','SELECT')" 2>/dev/null)"
[ "$leak" = f ] && ok "anon cannot read user_profiles" || bad "anon can read user_profiles (privilege regression)"

docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' supabase-auth 2>/dev/null | grep -qx 'GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_ENABLED=true' \
  && ok "accounts lock after wrong passwords" || bad "password guessing is not limited (run factory/enable-login-lock.sh)"

# 5. Backups
BDIR="$(env_get BACKUP_DIR)"; BDIR="${BDIR:-$DEPLOY_DIR/backups}"
latest="$(ls -1d "$BDIR"/20* 2>/dev/null | tail -n 1)"
if [ -n "$latest" ] && [ -n "$(find "$latest" -maxdepth 0 -mmin -1560)" ]; then ok "latest backup $(basename "$latest") (< 26h)"
else bad "no backup in the last 26h under $BDIR"; fi
[ -n "$(env_get BACKUP_REMOTE_DIR)" ] && ok "off-server backup copy configured" || bad "BACKUP_REMOTE_DIR not set (backups only on this disk)"

# 6. Disk
use="$(df -P "$DEPLOY_DIR" | awk 'NR==2 {gsub("%","",$5); print $5}')"
[ "${use:-100}" -lt 85 ] && ok "disk ${use}% used" || bad "disk ${use}% used"

[ "$fails" = 0 ] && { [ "$QUIET" = "--quiet" ] || log "all checks passed"; exit 0; }
die "$fails check(s) failed"
