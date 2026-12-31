"""Tries to break in: what a stranger, an ordinary user and a dismissed user can reach through the API.

Local stack only. Creates its own temporary users and removes them afterwards.
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python3 factory/tests/e2e_security.py
"""
import base64
import json
import uuid

import lib_http as h
from lib_http import req

results = []


def check(name, ok, info=""):
    results.append(ok)
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else f"  -> {str(info)[:220]}"))


sql = h.sql


def refused(status, body):
    """Refused outright, or answered with nothing changed / nothing shown."""
    return status >= 400 or body in ([], b"", None, b"[]")


TABLES = [t for t in sql("SELECT string_agg(c.relname, ' ' ORDER BY 1) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relkind IN ('r','v')").split()]
FUNCS = [f for f in sql("SELECT string_agg(p.proname, ' ') FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname LIKE 'rpc\\_%' AND has_function_privilege('anon', p.oid, 'execute')").split()
         # The message box of the sign-in page, and what a closed phone asks with its own secret.
         if f not in ("rpc_contact_admin", "rpc_poll_notifications", "rpc_unwatch_device")]

admin = h.login(h.ADMIN_EMAIL, h.ADMIN_PASSWORD)
assert admin, "admin login failed"
made = []
draw = sql("SELECT id FROM public.machines m WHERE department='drawing' AND status='running' ORDER BY code LIMIT 1")


def user(role, dept=None, spec=None):
    uid, email, password = h.admin_create_user(admin, role, dept, spec)
    made.append(uid)
    # The forced first password change has its own test; here the user is past it.
    sql(f"UPDATE public.user_profiles SET must_change_password=false WHERE id='{uid}'")
    return {"id": uid, "email": email, "password": password, "token": h.login(email, password)}


try:
    # ---- a stranger, with only the public key ----
    open_tables = []
    for t in TABLES:
        s, b = req("GET", f"/rest/v1/{t}?limit=5")
        # The sign-in page shows how to reach the admin, and only that.
        if t == "app_settings" and {r["key"] for r in b} <= {"admin_contact_email", "admin_whatsapp"}:
            continue
        if not refused(s, b):
            open_tables.append(t)
    check(f"A1: no table or view of {len(TABLES)} shows a row without signing in", not open_tables, open_tables)
    check("A2: no business function can be called without signing in", not FUNCS, FUNCS)
    s, b = req("POST", "/rest/v1/rpc/rpc_poll_notifications", body={"p_secret": "guess"})
    check("A2b: a wrong phone secret reads nothing", s == 200 and b == {"ok": False}, (s, b))
    s, b = req("POST", "/rest/v1/rpc/rpc_watch_device", body={"p_device": "x" * 20})
    check("A2c: a stranger gets no phone secret", s >= 400, (s, b))
    s, b = req("POST", "/auth/v1/signup", body={"email": f"x-{uuid.uuid4().hex[:8]}@test.local", "password": "Abcd1234!x"})
    check("A3: nobody can create an account for themselves", s >= 400, (s, b))
    s, b = req("POST", "/functions/v1/admin-users", body={"action": "list"})
    check("A4: user management is closed to strangers", s in (401, 403), (s, b))
    s, b = req("GET", "/storage/v1/bucket")
    check("A5: files are closed to strangers", refused(s, b), (s, b))
    s, b = req("POST", "/graphql/v1", body={"query": "{ __schema { types { name } } }"})
    names = json.dumps(b) if isinstance(b, dict) else ""
    check("A6: GraphQL shows a stranger no tables", s >= 400 or "work_orders" not in names, s)
    forged = ".".join(base64.urlsafe_b64encode(json.dumps(p).encode()).decode().rstrip("=") for p in ({"alg": "none", "typ": "JWT"}, {"role": "service_role", "iss": "supabase", "exp": 4102444800})) + "."
    s, b = req("GET", "/rest/v1/user_profiles?limit=1", token=forged)
    check("A7: a forged token is refused", s in (401, 403), (s, b))

    # ---- an ordinary technician and an operator ----
    tech, oper, other = user("MAINTENANCE_TECH", None, "mechanical"), user("OPERATOR", "drawing"), user("OPERATOR", "stranding")
    tid, tok = tech["id"], tech["token"]
    s, b = req("PATCH", f"/rest/v1/user_profiles?id=eq.{tid}", tok, {"role": "ADMIN"}, {"Prefer": "return=representation"})
    check("U1: a user cannot make themselves admin", refused(s, b) and sql(f"SELECT role FROM public.user_profiles WHERE id='{tid}'") == "MAINTENANCE_TECH", (s, b))
    s, b = req("PUT", "/auth/v1/user", tok, {"data": {"role": "ADMIN"}, "app_metadata": {"role": "ADMIN"}})
    s2, b2 = req("POST", "/functions/v1/admin-users", tok, {"action": "list"})
    check("U2: editing their own login record gives no admin rights", s2 in (401, 403), (s2, b2))
    s, b = req("POST", "/rest/v1/user_factory_access", tok, {"user_id": tid, "factory_code": "telecom"})
    check("U3: a user cannot give themselves another plant", s >= 400, (s, b))
    s, b = req("POST", "/rest/v1/user_machine_assignments", oper["token"], {"user_id": oper["id"], "machine_id": sql("SELECT id FROM public.machines LIMIT 1"), "kind": "primary"})
    check("U4: a user cannot assign machines to themselves", s >= 400, (s, b))
    before = sql(f"SELECT status FROM public.machines WHERE id='{draw}'")
    s, b = req("PATCH", f"/rest/v1/machines?id=eq.{draw}", tok, {"status": "offline", "name": "hacked"}, {"Prefer": "return=representation"})
    check("U5: machines cannot be edited directly", refused(s, b) and sql(f"SELECT status FROM public.machines WHERE id='{draw}'") == before, (s, b))
    s, b = req("PATCH", "/rest/v1/app_settings?key=neq.x", tok, {"value": "x"}, {"Prefer": "return=representation"})
    check("U6: settings cannot be edited", refused(s, b), (s, b))

    wo = str(uuid.uuid4())
    s, b = req("POST", "/rest/v1/rpc/rpc_create_work_order", oper["token"], {"p_command_id": str(uuid.uuid4()), "p_wo_id": wo, "p_title": "<img src=x onerror=alert(1)>", "p_description": "'; DROP TABLE work_orders;--", "p_machine_id": draw, "p_type": "breakdown", "p_priority": "high", "p_failure_categories": ["mechanical"], "p_breakdown_type": "mechanical"})
    check("U7: text with code in it is stored as plain text", s == 200 and sql(f"SELECT title FROM public.work_orders WHERE id='{wo}'") == "<img src=x onerror=alert(1)>", (s, b))
    s, b = req("GET", f"/rest/v1/work_orders?id=eq.{wo}&select=id", tok)
    check("U8: a technician cannot read an order that is not theirs", b == [], (s, b))
    s, b = req("GET", f"/rest/v1/work_orders?id=eq.{wo}&select=id", other["token"])
    check("U9: an operator cannot read another department's order", b == [], (s, b))
    s, b = req("PATCH", f"/rest/v1/work_orders?id=eq.{wo}", oper["token"], {"status": "verifiedClosed", "code": "HACK-1"}, {"Prefer": "return=representation"})
    check("U10: an order cannot be closed by editing the table", sql(f"SELECT status FROM public.work_orders WHERE id='{wo}'") == "open", (s, b))
    s, b = req("POST", "/rest/v1/work_orders", other["token"], {"id": str(uuid.uuid4()), "title": "x", "machine_id": draw, "type": "breakdown"})
    check("U11: orders cannot be added around the checks", s >= 400, (s, b))
    for name, fn, extra in (("close", "rpc_close_work_order", {}), ("assign", "rpc_assign_work_order", {"p_technician_id": tid}), ("start", "rpc_start_work_order", {})):
        s, b = req("POST", f"/rest/v1/rpc/{fn}", other["token"], {"p_command_id": str(uuid.uuid4()), "p_wo_id": wo, "p_expected_version": 1, **extra})
        check(f"U12: an operator of another department cannot {name} it", s >= 400, (s, b))
    sql(f"UPDATE public.work_orders SET status='completed' WHERE id='{wo}'")
    version = int(sql(f"SELECT version FROM public.work_orders WHERE id='{wo}'"))
    s, b = req("POST", "/rest/v1/rpc/rpc_confirm_test_run", other["token"], {"p_command_id": str(uuid.uuid4()), "p_wo_id": wo, "p_expected_version": version, "p_outcome": "fixed"})
    check("U13: an operator cannot confirm another department's repair", s >= 400 and sql(f"SELECT status FROM public.work_orders WHERE id='{wo}'") == "completed", (s, b))
    s, b = req("GET", "/rest/v1/work_orders?select=id&title=eq.x'%20OR%201=1--", oper["token"])
    check("U14: a filter cannot inject SQL", b == [] or s >= 400, (s, b))
    s, b = req("GET", "/rest/v1/user_profiles?select=id,email,role", tok)
    check("U15: a technician sees only their own profile", s == 200 and [r["id"] for r in b] == [tid], len(b) if isinstance(b, list) else b)
    s, b = req("GET", "/rest/v1/machine_internal_stops?select=id&limit=1", tok)
    check("U16: internal stops stay hidden from maintenance technicians", b == [], (s, b))

    # ---- files ----
    png = b"\x89PNG\r\n\x1a\n" + b"0" * 64
    s, b = req("POST", f"/storage/v1/object/work-order-attachments/{wo}/a.png", other["token"], raw=png, headers={"Content-Type": "image/png"})
    check("F1: no upload to another department's order", s >= 400, (s, b))
    s, b = req("POST", f"/storage/v1/object/work-order-attachments/{wo}/a.html", oper["token"], raw=b"<script>1</script>", headers={"Content-Type": "text/html"})
    check("F2: web pages and programs cannot be uploaded as photos", s >= 400, (s, b))
    # The server says no before the whole file has arrived; the gateway may then leave the sender hanging.
    try:
        s, b = req("POST", f"/storage/v1/object/work-order-attachments/{wo}/big.png", oper["token"], raw=b"0" * (11 * 1024 * 1024), headers={"Content-Type": "image/png"})
    except (TimeoutError, OSError):
        s, b = 413, "refused while sending"
    kept = sql(f"SELECT count(*) FROM storage.objects WHERE name = '{wo}/big.png'")
    check("F3: files over 10 MB are refused", s >= 400 and kept == "0", (s, b, kept))
    s, b = req("GET", f"/storage/v1/object/public/work-order-attachments/{wo}/a.png")
    check("F4: photos have no public link", s >= 400, (s, b))

    # ---- someone who was just dismissed, but whose phone is still signed in ----
    gone = user("MAINTENANCE_SUPERVISOR")
    s, b = req("POST", "/functions/v1/admin-users", admin, {"action": "set_active", "user_id": gone["id"], "is_active": False})
    check("D0: the admin can switch a user off", s == 200, (s, b))
    seen = []
    for t in ("work_orders", "machines", "work_order_events", "machine_internal_stops"):
        s, b = req("GET", f"/rest/v1/{t}?limit=1", gone["token"])
        if not refused(s, b):
            seen.append(t)
    check("D1: a switched-off user reads nothing, even with a live session", not seen, seen)
    s, b = req("POST", "/rest/v1/rpc/rpc_create_work_order", gone["token"], {"p_command_id": str(uuid.uuid4()), "p_wo_id": str(uuid.uuid4()), "p_title": "x", "p_description": "", "p_machine_id": draw, "p_type": "breakdown", "p_priority": "high", "p_failure_categories": ["mechanical"], "p_breakdown_type": "mechanical"})
    check("D2: a switched-off user cannot send a report", s >= 400, (s, b))
    s, b = req("POST", "/rest/v1/rpc/rpc_close_work_order", gone["token"], {"p_command_id": str(uuid.uuid4()), "p_wo_id": wo, "p_expected_version": version})
    check("D3: a switched-off user cannot close an order", s >= 400, (s, b))
    check("D4: a switched-off user cannot sign in again", h.login(gone["email"], gone["password"]) is None)

    # ---- guessing passwords ----
    codes = [req("POST", "/auth/v1/token?grant_type=password", body={"email": oper["email"], "password": f"wrong{i}"})[0] for i in range(40)]
    # A login-server setting, not something this repository controls: reported, not counted.
    print("PASS P1: repeated wrong passwords are slowed down" if 429 in codes else "OPEN P1: 40 wrong passwords in a row were not slowed down")
    s, b = req("PUT", "/auth/v1/user", oper["token"], {"password": "123"})
    check("P2: a three-letter password is refused", s >= 400, (s, b))
finally:
    ids = ",".join(f"'{u}'" for u in made)
    if ids:
        sql("BEGIN; SET LOCAL session_replication_role = replica; "
            f"CREATE TEMP TABLE w ON COMMIT DROP AS SELECT id FROM public.work_orders WHERE reported_by IN ({ids}); "
            + "".join(f"DELETE FROM public.{t} WHERE work_order_id IN (SELECT id FROM w); " for t in ("work_order_commands", "work_order_events", "work_order_specialty_tracks", "work_order_attachments"))
            + f"DELETE FROM public.work_orders WHERE id IN (SELECT id FROM w); DELETE FROM public.admin_audit_log WHERE target_user_id IN ({ids}); "
            f"DELETE FROM public.user_factory_access WHERE user_id IN ({ids}); DELETE FROM public.user_profiles WHERE id IN ({ids}); COMMIT; DELETE FROM auth.users WHERE id IN ({ids});")
        sql(f"UPDATE public.machines SET status='running' WHERE id='{draw}'")

print(f"{sum(results)}/{len(results)} passed")
raise SystemExit(0 if all(results) else 1)
