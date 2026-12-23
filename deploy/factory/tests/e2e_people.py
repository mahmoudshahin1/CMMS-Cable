"""Accounts by employee code, sign-in by code, and several departments for one person.

Needs a throwaway system: it leaves its accounts and orders behind, because the logs may not be cleaned.
  CMMS_THROWAWAY=1 CMMS_API_BASE=... CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python3 factory/tests/e2e_people.py
"""
import json
import secrets
import uuid

import lib_http as h
from lib_http import ANON, check, req, rpc, sql

h.throwaway_only()
admin = h.login(h.ADMIN_EMAIL, h.ADMIN_PASSWORD)
assert admin, "admin login failed"


def fn(name, body, token=ANON):
    return req("POST", f"/functions/v1/{name}", token, body)


P = "E2e#" + secrets.token_hex(6)
code = "e2e" + secrets.token_hex(3)
drawing, stranding, other = (sql(f"SELECT min(id) FROM public.machines WHERE department='{d}'") for d in ("drawing", "stranding", "screening"))


def report(token, machine):
    return rpc("rpc_create_work_order", token, p_command_id=str(uuid.uuid4()), p_wo_id=str(uuid.uuid4()), p_title="E2E people", p_description="", p_machine_id=machine,
               p_type="breakdown", p_priority="high", p_breakdown_type="mechanical")


def ready(uid):
    sql(f"UPDATE public.user_profiles SET must_change_password=false WHERE id='{uid}'")


s, b = fn("admin-users", {"action": "create", "full_name": "E2E Code", "password": P, "role": "PRODUCTION_SUPERVISOR", "department": "drawing",
                          "extra_departments": ["stranding"], "employee_code": code}, admin)
check("account is made from the code alone, without an e-mail", s == 201 and b["user"]["email"] == f"{code}@energya.local", (s, b))
one = b["user"]["id"]
twin = f"e2e-twin-{code}@test.local"
s, b = fn("admin-users", {"action": "create", "full_name": "E2E Twin", "email": twin, "password": P, "role": "MAINTENANCE_TECH", "employee_code": code.upper()}, admin)
check("a code belongs to one person", s == 409 and b.get("code") == "CODE_EXISTS" and not sql(f"SELECT 1 FROM auth.users WHERE email='{twin}'"), (s, b))
s, b = fn("admin-users", {"action": "create", "full_name": "E2E None", "password": P, "role": "MAINTENANCE_TECH"}, admin)
check("neither code nor e-mail is refused", s == 400 and b.get("code") == "VALIDATION", (s, b))
ready(one)

s, b = fn("code-login", {"code": code.upper(), "password": P})
token = b.get("access_token")
check("signs in with code and password", s == 200 and token and b.get("refresh_token"), (s, b))
s, b = fn("code-login", {"code": code, "password": "wrong"})
s0, b0 = fn("code-login", {"code": "nobody-here", "password": "wrong"})
same = (b.get("error_code"), b.get("msg")) == (b0.get("error_code"), b0.get("msg"))
check("a wrong password and an unknown code get the same answer, without an e-mail", s == s0 == 400 and same and "@" not in json.dumps([b, b0]), (s, b, s0, b0))

a1, a2 = report(token, drawing)[0], report(token, stranding)[0]
a3, b3 = report(token, other)
check("a supervisor acts in every one of their departments and in no other", (a1, a2) == (200, 200) and a3 == 403, (a1, a2, a3, b3))

s, b = fn("admin-users", {"action": "update", "user_id": one, "employee_code": code + "x"}, admin)
s1, _ = fn("code-login", {"code": code + "x", "password": P})
s2, _ = fn("code-login", {"code": code, "password": P})
check("when the code changes the sign-in follows it", s == 200 and s1 == 200 and s2 == 400, (s, b, s1, s2))

mail = f"e2e-{secrets.token_hex(4)}@test.local"
s, b = fn("admin-users", {"action": "create", "full_name": "E2E Mail", "email": mail, "password": P, "role": "OPERATOR", "department": "drawing",
                          "extra_departments": ["stranding"], "employee_code": code + "m"}, admin)
two = b["user"]["id"]
ready(two)
s1, b1 = fn("code-login", {"code": code + "m", "password": P})
check("an account with an e-mail signs in with either", s == 201 and s1 == 200 and h.login(mail, P), (s, s1))
op = b1["access_token"]
s, rows = req("GET", "/rest/v1/machines?select=department", op)
check("an operator sees the machines of all their departments only", s == 200 and {r["department"] for r in rows} == {"drawing", "stranding"}, s)
a1, b1 = report(op, stranding)
a3, _ = report(op, other)
check("an operator reports in all their departments only", a1 == 200 and a3 == 403, (a1, b1, a3))

sql(f"UPDATE public.user_profiles SET employee_code='{code}dup' WHERE id IN ('{one}','{two}')")
s, b = fn("code-login", {"code": code + "dup", "password": P})
check("two old accounts with one code: nobody gets the other's account", s == 400, (s, b))
s, _ = fn("admin-users", {"action": "list"}, token)
check("accounts stay the admin's", s == 403, s)
raise SystemExit(h.finish())
