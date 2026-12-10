#!/usr/bin/env bash
# Creates one PRODUCTION_SUPERVISOR per department (from factory_departments)
# on the factory server. Passwords are generated randomly and printed ONCE to
# the terminal (never written to disk); hand them to each supervisor, who
# should change it on first login.
#
# Usage: factory/seed-dept-supervisors.sh <email-domain>   e.g. energya.com
# Emails: prod.sup.<department>@<email-domain>   (idempotent: skips existing)
source "$(dirname "$0")/lib.sh"
require_running_db

DOMAIN="${1:-}"; [ -n "$DOMAIN" ] || die "Usage: $0 <email-domain>"
SERVICE_KEY="$(env_get SERVICE_ROLE_KEY)"
API="$(local_api)"

depts="$(db_psql -tA -c "SELECT code FROM public.factory_departments ORDER BY code")"
[ -n "$depts" ] || die "factory_departments is empty (run apply-migrations.sh first)"

for dept in $depts; do
  email="prod.sup.$(printf '%s' "$dept" | tr 'A-Z' 'a-z')@$DOMAIN"
  name="Production Supervisor $dept"
  exists="$(db_psql -tA -c "SELECT 1 FROM auth.users WHERE lower(email)=lower('$email')")"
  if [ "$exists" = "1" ]; then log "exists   $email"; continue; fi
  pass="$(openssl rand -base64 18 | tr -d '/+=' | head -c 14)Aa1"
  body="$(EMAIL="$email" PASS="$pass" NAME="$name" python3 -c 'import json,os;print(json.dumps({"email":os.environ["EMAIL"],"password":os.environ["PASS"],"email_confirm":True,"user_metadata":{"full_name":os.environ["NAME"]}}))')"
  resp="$(curl -sS -X POST "$API/auth/v1/admin/users" \
    -H "apikey: $SERVICE_KEY" -H "Authorization: Bearer $SERVICE_KEY" \
    -H 'Content-Type: application/json' --data-binary @- <<<"$body")"
  uid="$(printf '%s' "$resp" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("id",""))' 2>/dev/null || true)"
  [ -n "$uid" ] || die "Could not create $email: $(printf '%s' "$resp" | head -c 200)"
  db_psql -v uid="$uid" -v email="$email" -v name="$name" -v dept="$dept" <<'SQL'
INSERT INTO public.user_profiles (id, email, full_name, role, department, is_active)
VALUES (:'uid', :'email', :'name', 'PRODUCTION_SUPERVISOR', :'dept', true)
ON CONFLICT (id) DO UPDATE SET role='PRODUCTION_SUPERVISOR', department=EXCLUDED.department, is_active=true;
SQL
  printf '%-45s  %-12s  %s\n' "$email" "$dept" "$pass"
done
log "Done. Save the passwords above now; they are not stored anywhere."
