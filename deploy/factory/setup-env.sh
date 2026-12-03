#!/usr/bin/env bash
# Creates deploy/.env with fresh secrets for the factory server.
#
# Usage: factory/setup-env.sh <lan-hostname>   e.g. cmms.energya.local
#
# Refuses to overwrite an existing .env (secrets would no longer match the
# database / issued keys). Delete it yourself only on a brand-new install.
source "$(dirname "$0")/lib.sh"

DOMAIN="${1:-}"
[ -n "$DOMAIN" ] || die "Usage: $0 <lan-hostname>"
[ -f "$ENV_FILE" ] && die "$ENV_FILE already exists; refusing to overwrite secrets."
command -v openssl >/dev/null || die "openssl is required"

cp "$DEPLOY_DIR/.env.example" "$ENV_FILE"
chmod 600 "$ENV_FILE"
(cd "$DEPLOY_DIR" && sh utils/generate-keys.sh --update-env >/dev/null)
rm -f "$ENV_FILE.old"

URL="https://$DOMAIN"
env_set COMPOSE_PATH_SEPARATOR ":"
env_set COMPOSE_FILE "docker-compose.yml:docker-compose.factory.yml"
env_set PROXY_DOMAIN "$DOMAIN"
env_set TLS_MODE "internal"
env_set SUPABASE_PUBLIC_URL "$URL"
env_set API_EXTERNAL_URL "$URL/auth/v1"
env_set SITE_URL "$URL"
env_set ADDITIONAL_REDIRECT_URLS ""
# Accounts are created only by the admin (web: Users & roles).
env_set DISABLE_SIGNUP "true"
env_set ENABLE_EMAIL_SIGNUP "true"
env_set ENABLE_EMAIL_AUTOCONFIRM "true"
env_set ENABLE_PHONE_SIGNUP "false"
env_set ENABLE_PHONE_AUTOCONFIRM "false"
env_set ENABLE_ANONYMOUS_USERS "false"
env_set FUNCTIONS_VERIFY_JWT "true"
env_set STUDIO_DEFAULT_ORGANIZATION "Energya Cables"
env_set STUDIO_DEFAULT_PROJECT "Cable Ops CMMS"
env_set OPENAI_API_KEY ""
env_set POOLER_TENANT_ID "cmms"
env_set STUDIO_HTTPS_PORT "8443"
env_set BACKUP_DIR "/var/backups/cmms"
env_set BACKUP_RETENTION_DAYS "14"
env_set BACKUP_REMOTE_DIR ""

log "Created $ENV_FILE (mode 600) for $URL"
log "Studio admin user: $(env_get DASHBOARD_USERNAME) (password is in .env)"
log "Next: docker compose pull && docker compose up -d   (inside $DEPLOY_DIR)"
