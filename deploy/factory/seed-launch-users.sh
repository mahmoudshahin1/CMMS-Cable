#!/usr/bin/env bash
# Seeds production launch accounts from a JSON config file (launch-users.json)
# and public.factory_departments, generating random strong temporary passwords
# and setting must_change_password = true on every created user.
#
# Passwords are written ONLY to deploy/factory/out/initial-passwords.csv
# (gitignored, chmod 600) and are NEVER printed to stdout/logs.
#
# Usage:
#   bash factory/seed-launch-users.sh [path/to/launch-users.json] [email-domain-override]
source "$(dirname "$0")/lib.sh"
require_running_db

CONFIG="${1:-$DEPLOY_DIR/factory/launch-users.json}"
[ -f "$CONFIG" ] || die "Config file not found: $CONFIG"
command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1 || die "python3 or python is required"
PY="$(command -v python3 || command -v python)"

DOMAIN_OVERRIDE="${2:-}"
SERVICE_KEY="$(env_get SERVICE_ROLE_KEY)"
API="$(local_api)"

OUT_DIR="$DEPLOY_DIR/factory/out"
mkdir -p "$OUT_DIR"
OUT_CSV="$OUT_DIR/initial-passwords.csv"
touch "$OUT_CSV"
chmod 600 "$OUT_CSV"
if [ ! -s "$OUT_CSV" ]; then
  printf 'email,full_name,role,department,specialty,temp_password\n' > "$OUT_CSV"
fi

DEPTS="$(db_psql -tA -c "SELECT code FROM public.factory_departments ORDER BY code")"
[ -n "$DEPTS" ] || die "factory_departments is empty (run apply-migrations.sh first)"

gen_pass() {
  # 16-char strong temporary password with upper, lower, digit, symbol
  local raw
  raw="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 12)"
  printf '%s!Aa9' "$raw"
}

create_user() {
  local email="$1" name="$2" role="$3" dept="$4" spec="$5"
  local exists uid pass body resp
  exists="$(db_psql -tA -c "SELECT 1 FROM auth.users WHERE lower(email)=lower('$email')")"
  if [ "$exists" = "1" ]; then
    log "exists  $email ($role)"
    return 0
  fi

  pass="$(gen_pass)"
  body="$(EMAIL="$email" PASS="$pass" NAME="$name" "$PY" -c 'import json,os;print(json.dumps({"email":os.environ["EMAIL"],"password":os.environ["PASS"],"email_confirm":True,"user_metadata":{"full_name":os.environ["NAME"]}}))')"
  resp="$(curl -sS -X POST "$API/auth/v1/admin/users" \
    -H "apikey: $SERVICE_KEY" -H "Authorization: Bearer $SERVICE_KEY" \
    -H 'Content-Type: application/json' --data-binary @- <<<"$body")"
  uid="$(printf '%s' "$resp" | "$PY" -c 'import json,sys;print(json.load(sys.stdin).get("id",""))' 2>/dev/null || true)"
  [ -n "$uid" ] || die "Could not create $email: $(printf '%s' "$resp" | head -c 200)"

  db_psql -v uid="$uid" -v email="$email" -v name="$name" -v role="$role" -v dept="$dept" -v spec="$spec" <<'SQL'
INSERT INTO public.user_profiles (
  id, email, full_name, role, department, specialty, is_active, must_change_password
) VALUES (
  :'uid', :'email', :'name', :'role', NULLIF(:'dept', ''), NULLIF(:'spec', ''), true, true
)
ON CONFLICT (id) DO UPDATE SET
  full_name = EXCLUDED.full_name,
  role = EXCLUDED.role,
  department = EXCLUDED.department,
  specialty = EXCLUDED.specialty,
  is_active = true,
  must_change_password = true;
SQL

  printf '%s,"%s",%s,%s,%s,%s\n' "$email" "$name" "$role" "$dept" "$spec" "$pass" >> "$OUT_CSV"
  log "created $email ($role${dept:+ / $dept}${spec:+ / $spec})"
}

# Parse JSON config into tab-separated lines: role \t username \t full_name \t dept \t spec
PLAN_LINES="$("$PY" - "$CONFIG" "$DOMAIN_OVERRIDE" "$DEPTS" <<'PY'
import json, sys
cfg_path, dom_ovr, depts_raw = sys.argv[1], sys.argv[2], sys.argv[3]
with open(cfg_path, encoding='utf-8') as f:
    cfg = json.load(f)
domain = dom_ovr or cfg['email_domain']
depts = [d.strip() for d in depts_raw.splitlines() if d.strip()]

for a in cfg.get('admins', []):
    print(f"ADMIN\t{a['username']}@{domain}\t{a['full_name']}\t\t")
for e in cfg.get('maintenance_engineers', []):
    print(f"MAINTENANCE_ENGINEER\t{e['username']}@{domain}\t{e['full_name']}\t\t{e.get('specialty','both')}")
for m in cfg.get('maintenance_supervisors', []):
    print(f"MAINTENANCE_SUPERVISOR\t{m['username']}@{domain}\t{m['full_name']}\t\t{m.get('specialty','')}")

shifts = cfg.get('shifts', ['s1', 's2', 's3'])
op_count = int(cfg.get('operators_per_department', 1))
for d in depts:
    dl = d.lower()
    for i, s in enumerate(shifts, 1):
        print(f"PRODUCTION_SUPERVISOR\tprod.sup.{dl}.{s}@{domain}\t{d} Production Supervisor {s.upper()}\t{d}\t")
    for i in range(1, op_count + 1):
        suffix = '' if op_count == 1 else f'.{i}'
        print(f"OPERATOR\toperator.{dl}{suffix}@{domain}\t{d} Operator {i}\t{d}\t")
PY
)"
PLAN_LINES="$(printf '%s\n' "$PLAN_LINES" | tr -d '\r')"

while IFS=$'\t' read -r -u 3 role email name dept spec; do
  [ -n "$email" ] || continue
  create_user "$email" "$name" "$role" "$dept" "$spec"
done 3<<< "$PLAN_LINES"

OUT_HTML="$OUT_DIR/initial-passwords.html"
python3 - "$OUT_CSV" "$OUT_HTML" <<'PYHTML'
import csv, html, sys
src, dst = sys.argv[1], sys.argv[2]
with open(src, newline='', encoding='utf-8') as f:
    rows = list(csv.DictReader(f))
trs = []
for i, r in enumerate(rows, 1):
    trs.append(
        f"<tr><td>{i}</td>"
        f"<td>{html.escape(r.get('full_name',''))}</td>"
        f"<td><code>{html.escape(r.get('role',''))}</code></td>"
        f"<td>{html.escape(r.get('department','') or '—')}</td>"
        f"<td>{html.escape(r.get('specialty','') or '—')}</td>"
        f"<td dir='ltr'><code>{html.escape(r.get('email',''))}</code></td>"
        f"<td dir='ltr'><code>{html.escape(r.get('password',''))}</code></td>"
        f"<td>{'نعم' if r.get('must_change_password','true').lower()=='true' else 'لا'}</td></tr>"
    )
doc = f"""<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<title>CMMS Launch Accounts</title>
<style>
  body{{font-family:Segoe UI,Tahoma,sans-serif;margin:24px;color:#0f172a;background:#f8fafc}}
  h1{{margin:0 0 6px;font-size:20px;color:#0f294a}}
  p{{margin:0 0 16px;color:#475569;font-size:13px}}
  table{{width:100%;border-collapse:collapse;background:#fff;box-shadow:0 1px 4px rgba(0,0,0,.08)}}
  th,td{{border:1px solid #cbd5e1;padding:8px 10px;text-align:right;font-size:13px}}
  th{{background:#0f294a;color:#fff}}
  tr:nth-child(even){{background:#f1f5f9}}
  code{{font-family:Consolas,monospace;background:#e2e8f0;padding:2px 5px;border-radius:4px}}
  @media print{{body{{margin:8px;background:#fff}}}}
</style>
</head>
<body>
<h1>حسابات التشغيل — Energya Cables CMMS ({len(rows)} حساب)</h1>
<p>كلمات السر مؤقتة ويجب تغييرها عند أول تسجيل دخول. احذف هذا الملف بعد تسليم البيانات.</p>
<table>
<thead><tr><th>#</th><th>الاسم / المسمى</th><th>الدور</th><th>القسم</th><th>التخصص</th><th>البريد الإلكتروني</th><th>كلمة السر المؤقتة</th><th>تغيير إجباري</th></tr></thead>
<tbody>{''.join(trs)}</tbody>
</table>
</body>
</html>"""
with open(dst, 'w', encoding='utf-8') as f:
    f.write(doc)
PYHTML
chmod 600 "$OUT_HTML"
log "Launch users seeded. Temporary passwords written ONLY to $OUT_CSV and $OUT_HTML (chmod 600)."
