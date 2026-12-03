#!/usr/bin/env bash
# Creates the FIRST system administrator (afterwards admins manage users from
# the web dashboard: Users & roles). Password is read from the terminal and is
# never echoed or written to disk.
#
# Usage: factory/create-admin.sh <email> "<full name>"
source "$(dirname "$0")/lib.sh"
require_running_db

EMAIL="${1:-}"; NAME="${2:-System Admin}"
[ -n "$EMAIL" ] || die "Usage: $0 <email> \"<full name>\""
if [ -n "${CMMS_ADMIN_PASSWORD:-}" ]; then
  PASS="$CMMS_ADMIN_PASSWORD"            # non-interactive (CI / tests)
else
  read -r -s -p "Password for $EMAIL (min 8 chars): " PASS; echo
  read -r -s -p "Repeat password: " PASS2; echo
  [ "$PASS" = "$PASS2" ] || die "Passwords do not match"
fi
[ "${#PASS}" -ge 8 ] || die "Password must be at least 8 characters"

SERVICE_KEY="$(env_get SERVICE_ROLE_KEY)"
API="$(local_api)"
body="$(EMAIL="$EMAIL" PASS="$PASS" NAME="$NAME" python3 -c 'import json,os;print(json.dumps({"email":os.environ["EMAIL"],"password":os.environ["PASS"],"email_confirm":True,"user_metadata":{"full_name":os.environ["NAME"]}}))')"
resp="$(curl -sS -X POST "$API/auth/v1/admin/users" \
  -H "apikey: $SERVICE_KEY" -H "Authorization: Bearer $SERVICE_KEY" \
  -H 'Content-Type: application/json' --data-binary @- <<<"$body")"
uid="$(printf '%s' "$resp" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("id",""))' 2>/dev/null || true)"
[ -n "$uid" ] || die "Could not create auth user: $(printf '%s' "$resp" | head -c 300)"

db_psql -v uid="$uid" -v email="$EMAIL" -v name="$NAME" <<'SQL'
INSERT INTO public.factory_roles (code, name_en, name_ar, web_access)
VALUES ('ADMIN', 'System Admin', 'مدير النظام', true)
ON CONFLICT (code) DO UPDATE SET web_access = true;
INSERT INTO public.user_profiles (id, email, full_name, role, is_active)
VALUES (:'uid', :'email', :'name', 'ADMIN', true)
ON CONFLICT (id) DO UPDATE SET role = 'ADMIN', is_active = true, email = EXCLUDED.email;
INSERT INTO public.admin_audit_log (actor_id, action, target_user_id, details)
VALUES (NULL, 'bootstrap.create_admin', :'uid', '{"via":"create-admin.sh"}');
SQL
log "Admin $EMAIL created (id $uid)."
