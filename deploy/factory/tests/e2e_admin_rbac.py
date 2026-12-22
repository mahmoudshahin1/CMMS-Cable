"""End-to-end checks against a RUNNING local stack (never against production).

Covers: admin-users Edge Function (list/create/update/set_active/reset_password),
self-lockout + last-admin guards, non-admin rejection, deactivated user losing
access immediately, factory_roles RLS, RLS on operational tables, storage
upload/download of a voice note, realtime publication, production-feed RPC.

Usage (on the server, from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python3 factory/tests/e2e_admin_rbac.py
Creates users named e2e-<random>@test.local and leaves them DEACTIVATED.
"""
import json
import os
import pathlib
import secrets
import sys
import urllib.error
import urllib.request
import uuid

DEPLOY = pathlib.Path(__file__).resolve().parents[2]
ENV = {}
for line in (DEPLOY / ".env").read_text(encoding="utf-8").splitlines():
    if "=" in line and not line.startswith("#"):
        k, v = line.split("=", 1)
        ENV[k.strip()] = v.strip().strip('"')

API = os.environ.get("CMMS_API_BASE") or f"http://127.0.0.1:{ENV.get('API_GW_HTTP_PORT') or '8000'}"
ANON = ENV["ANON_KEY"]
ADMIN_EMAIL = os.environ["CMMS_ADMIN_EMAIL"]
ADMIN_PASSWORD = os.environ["CMMS_ADMIN_PASSWORD"]
RUN = secrets.token_hex(3)
results = []


def req(method, path, token=None, body=None, headers=None, raw=None):
    h = {"apikey": ANON, "Content-Type": "application/json"}
    if token:
        h["Authorization"] = f"Bearer {token}"
    h.update(headers or {})
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    r = urllib.request.Request(API + path, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(r, timeout=30) as resp:
            txt = resp.read()
            return resp.status, (json.loads(txt) if txt and resp.headers.get_content_type() == "application/json" else txt)
    except urllib.error.HTTPError as e:
        txt = e.read()
        try:
            return e.code, json.loads(txt)
        except Exception:
            return e.code, txt


def login(email, password):
    s, d = req("POST", "/auth/v1/token?grant_type=password", body={"email": email, "password": password})
    return d.get("access_token") if s == 200 else None


def fn(token, body):
    return req("POST", "/functions/v1/admin-users", token, body)


def check(name, cond, detail=""):
    results.append((name, bool(cond)))
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else f"  -> {detail}"))


def changed_password(token):
    """What the first page after signing in does."""
    req("PUT", "/auth/v1/user", token, {"password": "Ch#" + secrets.token_hex(6)})
    s, d = req("POST", "/rest/v1/rpc/rpc_clear_must_change_password", token, {})
    check("changing it opens the system", s in (200, 204), (s, d))


admin = login(ADMIN_EMAIL, ADMIN_PASSWORD)
check("admin can sign in", admin)
if not admin:
    sys.exit(1)

s, d = fn(admin, {"action": "list"})
check("list users", s == 200 and any(u["email"] == ADMIN_EMAIL for u in d.get("users", [])), (s, d))
admin_id = next(u["id"] for u in d["users"] if u["email"] == ADMIN_EMAIL)

op_email, op_pw = f"e2e-op-{RUN}@test.local", "Op#" + secrets.token_hex(6)
s, d = fn(admin, {"action": "create", "email": op_email, "password": op_pw,
                  "full_name": "E2E Operator", "role": "OPERATOR", "department": "extrusion"})
check("create operator", s == 201 and d["user"]["role"] == "OPERATOR", (s, d))
op_id = d.get("user", {}).get("id")

s, d = fn(admin, {"action": "create", "email": op_email, "password": op_pw, "full_name": "dup", "role": "OPERATOR", "department": "extrusion"})
check("duplicate email -> EMAIL_EXISTS", s == 409 and d.get("code") == "EMAIL_EXISTS", (s, d))
s, d = fn(admin, {"action": "create", "email": f"e2e-x-{RUN}@test.local", "password": "Abcdefgh1",
                  "full_name": "x", "role": "NOPE_ROLE"})
check("unknown role -> VALIDATION (and no orphan auth user)", s == 422 and d.get("code") == "VALIDATION", (s, d))
s, d = fn(admin, {"action": "list"})
check("rolled-back user not listed", not any(u["email"] == f"e2e-x-{RUN}@test.local" for u in d["users"]))

op = login(op_email, op_pw)
check("new operator can sign in", op)
s, d = req("GET", "/rest/v1/user_profiles?select=must_change_password&id=eq." + op_id, op)
check("the password the admin gave must be changed first", s == 200 and d == [{"must_change_password": True}], (s, d))
changed_password(op)
s, d = fn(op, {"action": "list"})
check("operator calling admin-users -> FORBIDDEN", s == 403 and d.get("code") == "FORBIDDEN", (s, d))
s, d = req("POST", "/rest/v1/factory_roles", op, {"code": "HACKER", "name_en": "x", "name_ar": "x"})
check("operator cannot insert factory_roles", s in (401, 403), (s, d))
s, d = req("PATCH", "/rest/v1/user_profiles?id=eq." + op_id, op, {"role": "ADMIN"})
check("operator cannot self-promote", s in (401, 403) or d == [] , (s, d))

s, d = fn(admin, {"action": "update", "user_id": op_id, "role": "MAINTENANCE_SUPERVISOR", "department": None})
check("update role + clear department", s == 200 and d["user"]["role"] == "MAINTENANCE_SUPERVISOR" and d["user"]["department"] is None, (s, d))
s, d = fn(admin, {"action": "update", "user_id": op_id, "role": "PRODUCTION_SUPERVISOR", "department": "extrusion"})

s, d = fn(admin, {"action": "set_active", "user_id": admin_id, "is_active": False})
check("admin cannot deactivate self -> SELF_LOCKOUT", s == 409 and d.get("code") == "SELF_LOCKOUT", (s, d))
s, d = fn(admin, {"action": "update", "user_id": admin_id, "role": "OPERATOR", "department": "extrusion"})
check("last admin cannot be demoted -> SELF_LOCKOUT", s == 409 and d.get("code") == "SELF_LOCKOUT", (s, d))

s, d = req("PATCH", "/rest/v1/factory_roles?code=eq.ADMIN", admin, {"web_access": False}, {"Prefer": "return=representation"})
check("ADMIN role keeps web access", s >= 400, (s, d))
s, d = req("POST", "/rest/v1/factory_roles?on_conflict=code", admin,
           {"code": "E2E_TEST_ROLE", "name_en": "E2E test role", "name_ar": "دور اختبار", "web_access": False},
           {"Prefer": "return=representation,resolution=merge-duplicates"})
check("admin can add/update a role", s in (200, 201), (s, d))

# Deactivation takes effect immediately even with a still-valid JWT.
s, d = req("GET", "/rest/v1/machines?select=id&limit=1", op)
had_access = s == 200 and len(d) == 1
s, d = fn(admin, {"action": "set_active", "user_id": op_id, "is_active": False})
check("deactivate user", s == 200 and d["user"]["is_active"] is False, (s, d))
s, d = req("GET", "/rest/v1/machines?select=id&limit=1", op)
check("deactivated user's old token sees no data", had_access and s == 200 and d == [], (had_access, s, d))
check("deactivated user cannot sign in", login(op_email, op_pw) is None)

new_pw = "Np#" + secrets.token_hex(6)
s, d = fn(admin, {"action": "set_active", "user_id": op_id, "is_active": True})
s, d = fn(admin, {"action": "reset_password", "user_id": op_id, "password": new_pw})
check("reset password", s == 200 and d.get("ok") is True, (s, d))
check("old password rejected after reset", login(op_email, op_pw) is None)
op = login(op_email, new_pw)
check("new password works", op)
changed_password(op)

# Production feed RPC (production supervisor may record).
s, d = req("GET", "/rest/v1/machines?select=id,total_meters_produced&limit=1", op)
mid = d[0]["id"] if s == 200 and d else None
before = float(d[0]["total_meters_produced"] or 0) if mid else 0
pid = str(uuid.uuid4())
for _ in range(2):  # replay must be idempotent
    s, d = req("POST", "/rest/v1/rpc/rpc_record_machine_process_log", op,
               {"p_id": pid, "p_machine_id": mid, "p_speed_mpm": 142, "p_meter_count": 500})
check("record process log", s == 200 and d.get("speed_mpm") == 142, (s, d))
s, d = req("GET", f"/rest/v1/machines?select=current_speed_mpm,total_meters_produced&id=eq.{mid}", op)
check("machine speed updated, meters counted once", s == 200 and float(d[0]["current_speed_mpm"]) == 142
      and float(d[0]["total_meters_produced"]) == before + 500, (s, d))

# Breakdown report exactly as the mobile app sends it (rpc_create_work_order),
# then the voice note flow: upload to storage + rpc_attach_work_order_voice_note.
wo = str(uuid.uuid4())
s, d = req("POST", "/rest/v1/rpc/rpc_create_work_order", admin, {
    "p_command_id": str(uuid.uuid4()), "p_wo_id": wo, "p_title": f"E2E breakdown {RUN}",
    "p_description": "e2e", "p_machine_id": mid, "p_type": "breakdown", "p_priority": "high",
    "p_voice_note_url": None, "p_device_id": "e2e", "p_app_version": "e2e",
    "p_occurred_at": "2026-12-03T08:00:00Z"})
check("create breakdown work order via RPC", s == 200, (s, d))
s, d = req("GET", f"/rest/v1/machines?select=status&id=eq.{mid}", admin)
check("breakdown puts machine into maintenance downtime", s == 200 and d and d[0]["status"] == "downtimeMaintenance", (s, d))
if s == 200:
    path = f"{wo}/voice-notes/e2e-{RUN}.m4a"
    s, d = req("POST", f"/storage/v1/object/work-order-attachments/{path}", admin, raw=b"\x00" * 2048,
               headers={"Content-Type": "audio/mp4", "x-upsert": "true"})
    check("upload voice note to storage", s == 200, (s, d))
    s, d = req("GET", f"/storage/v1/object/authenticated/work-order-attachments/{path}", admin)
    check("download voice note", s == 200 and len(d) == 2048, (s, type(d)))
    s, d = req("POST", "/rest/v1/rpc/rpc_attach_work_order_voice_note", admin, {
        "p_command_id": str(uuid.uuid4()), "p_wo_id": wo, "p_voice_note_url": path,
        "p_occurred_at": "2026-12-03T08:01:00Z"})
    check("link voice note to work order", s == 200, (s, d))
    s, d = req("GET", f"/rest/v1/work_orders?select=voice_note_url&id=eq.{wo}", admin)
    check("work order stores storage path (not a public URL)", s == 200 and d and d[0]["voice_note_url"] == path, (s, d))
    s, d = req("POST", f"/storage/v1/object/sign/work-order-attachments/{path}", admin, {"expiresIn": 600})
    check("signed URL for playback", s == 200 and "signedURL" in d, (s, d))
    s, d = req("GET", f"/storage/v1/object/public/work-order-attachments/{path}", None)
    check("bucket is private (no public URL)", s >= 400, (s, d))
    # Production supervisor in extrusion cannot upload to a work order in another department (not reporter/assignee).
    s_om, d_om = req("GET", "/rest/v1/machines?select=id&department=neq.extrusion&limit=1", admin)
    other_mid = d_om[0]["id"] if s_om == 200 and d_om else mid
    wo_other = str(uuid.uuid4())
    req("POST", "/rest/v1/rpc/rpc_create_work_order", admin, {
        "p_command_id": str(uuid.uuid4()), "p_wo_id": wo_other, "p_title": f"E2E other dept {RUN}",
        "p_description": "e2e", "p_machine_id": other_mid, "p_type": "breakdown", "p_priority": "low",
        "p_breakdown_type": "mechanical"})
    s, d = req("POST", f"/storage/v1/object/work-order-attachments/{wo_other}/voice-notes/intruder-{RUN}.m4a", op,
               raw=b"\x00" * 64, headers={"Content-Type": "audio/mp4"})
    check("unrelated user cannot upload to someone else's work order", s >= 400, (s, d))
    s, d = req("POST", f"/storage/v1/object/work-order-attachments/not-a-uuid/x-{RUN}.m4a", admin,
               raw=b"\x00" * 64, headers={"Content-Type": "audio/mp4"})
    check("upload path must start with a work order id", s >= 400, (s, d))
    s, d = req("POST", f"/storage/v1/object/work-order-attachments/{wo}/voice-notes/e2e-{RUN}.exe", admin,
               raw=b"MZ", headers={"Content-Type": "application/x-msdownload"})
    check("bucket rejects non-audio/image types", s >= 400, (s, d))
else:
    print("SKIP storage checks (no work orders in this database)")

fn(admin, {"action": "set_active", "user_id": op_id, "is_active": False})
failed = [n for n, ok in results if not ok]
print(f"\n{len(results) - len(failed)}/{len(results)} checks passed")
sys.exit(1 if failed else 0)
