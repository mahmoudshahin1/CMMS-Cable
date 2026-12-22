"""Wrong passwords lock an account for a while, on a sign-in service that has the lock switched on.

Local stack only. Everything it changes is put back at the end.
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... [CMMS_API_BASE=http://127.0.0.1:PORT] python3 factory/tests/e2e_login_lock.py
"""
import json
from concurrent.futures import ThreadPoolExecutor

import lib_http as h
from lib_http import check, req, rpc, sql

admin = h.login(h.ADMIN_EMAIL, h.ADMIN_PASSWORD)
assert admin, "admin login failed"
made = []
saved = sql("SELECT value FROM public.app_settings WHERE key='login_lock'")


def person():
    uid, email, password = h.admin_create_user(admin, "OPERATOR", "drawing")
    made.append(uid)
    return uid, email, password


def attempt(email, password):
    """'in', 'wrong', or the first word of the lock message."""
    s, b = req("POST", "/auth/v1/token?grant_type=password", body={"email": email, "password": password})
    if s == 200:
        return "in"
    text = b.get("msg", "") if isinstance(b, dict) else str(b)
    return text.split(" ")[0] if text.startswith("LOGIN_LOCKED") else ("wrong" if s == 400 else f"{s} {text}")


def rule(**change):
    return req("PATCH", "/rest/v1/app_settings?key=eq.login_lock", admin, {"value": json.dumps({"enabled": True, "tries": 5, "minutes": 15, **change})})[0]


try:
    rule()
    uid, email, password = person()
    other_id, other, other_password = person()
    s, session = req("POST", "/auth/v1/token?grant_type=password", body={"email": email, "password": password})

    r = [attempt(email, f"wrong{i}") for i in range(4)] + [attempt(email, password)]
    check("L1: four wrong tries do not lock, and signing in starts a new count", r == ["wrong"] * 4 + ["in"], r)
    r = [attempt(email, f"wrong{i}") for i in range(5)]
    check("L2: the fifth wrong try in a row locks the account for 15 minutes", r == ["wrong"] * 4 + ["LOGIN_LOCKED:15:5"], r)
    r = attempt(email, password)
    check("L3: while locked even the right password is refused", r.startswith("LOGIN_LOCKED:"), r)
    check("L4: nobody else is affected", attempt(other, other_password) == "in")
    s, b = req("POST", "/auth/v1/token?grant_type=refresh_token", body={"refresh_token": session["refresh_token"]})
    check("L5: whoever was already signed in stays in", s == 200, (s, b))

    s, rows = rpc("rpc_admin_login_locks", admin)
    check("A1: the admin sees the locked account", s == 200 and [x["user_id"] for x in rows].count(uid) == 1, (s, rows))
    token = h.login(other, other_password)
    codes = [rpc("rpc_admin_login_locks", token)[0], rpc("rpc_admin_unlock_login", token, p_user_id=uid)[0],
             rpc("password_verification_attempt", token, event={"user_id": other_id, "valid": True})[0],
             rpc("password_verification_attempt", None, event={"user_id": other_id, "valid": False})[0]]
    check("A2: nobody but the admin can see or open locks, or fake a try", all(c >= 400 for c in codes), codes)
    s, b = rpc("rpc_admin_unlock_login", admin, p_user_id=uid)
    r = attempt(email, password)
    check("A3: the admin opens it and the person signs in", s < 300 and r == "in", (s, b, r))
    log = sql(f"SELECT string_agg(action, ',' ORDER BY id) FROM public.admin_audit_log WHERE target_user_id='{uid}' AND action LIKE 'user.login%'")
    check("A4: locking and opening are in the change log", log == "user.login_locked,user.login_unlocked", log)

    for i in range(5):
        attempt(email, f"wrong{i}")
    s, b = req("POST", "/functions/v1/admin-users", admin, {"action": "reset_password", "user_id": uid, "password": password + "2"})
    r = attempt(email, password + "2")
    check("A5: a new password from the admin opens it too", s == 200 and r == "in", (s, b, r))
    password += "2"

    with ThreadPoolExecutor(20) as pool:
        r = list(pool.map(lambda i: attempt(email, f"burst{i}"), range(40)))
    check("B1: forty tries at the same moment get four answers, not forty", r.count("wrong") == 4 and sum(x.startswith("LOGIN_LOCKED") for x in r) == 36, r)
    sql(f"UPDATE private.login_guard SET locked_until = now() - interval '1 second' WHERE user_id='{uid}'")
    r = [attempt(email, "wrong"), attempt(email, password)]
    check("B2: when the time is over it opens by itself with a new count", r == ["wrong", "in"], r)
    for i in range(4):
        attempt(email, f"wrong{i}")
    sql(f"UPDATE private.login_guard SET last_failed_at = now() - interval '1 day' WHERE user_id='{uid}'")
    r = [attempt(email, "wrong"), attempt(email, password)]
    check("B3: yesterday's wrong tries are not counted today", r == ["wrong", "in"], r)

    bad = [rule(tries=1), rule(tries=100), rule(minutes=0), rule(tries="x"), rule(enabled="yes")]
    check("S1: numbers that make no sense are refused", all(c >= 400 for c in bad), bad)
    ok = rule(tries=3, minutes=2)
    r = [attempt(email, f"wrong{i}") for i in range(3)]
    check("S2: the admin's own numbers are used", ok < 300 and r == ["wrong", "wrong", "LOGIN_LOCKED:2:3"], (ok, r))
    rpc("rpc_admin_unlock_login", admin, p_user_id=uid)
    rule(enabled=False)
    r = [attempt(email, f"wrong{i}") for i in range(7)]
    check("S3: switched off, nothing locks", r == ["wrong"] * 7, r)
finally:
    sql("UPDATE public.app_settings SET value = $v$" + saved + "$v$ WHERE key='login_lock'")
    ids = ",".join(f"'{u}'" for u in made)
    if ids:
        sql(f"BEGIN; SET LOCAL session_replication_role = replica; DELETE FROM public.admin_audit_log WHERE target_user_id IN ({ids}); "
            f"DELETE FROM private.login_guard WHERE user_id IN ({ids}); DELETE FROM public.user_factory_access WHERE user_id IN ({ids}); "
            f"DELETE FROM public.user_profiles WHERE id IN ({ids}); COMMIT; DELETE FROM auth.users WHERE id IN ({ids});")
raise SystemExit(h.finish())
