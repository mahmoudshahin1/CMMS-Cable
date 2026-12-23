"""Accounts by a 4-digit employee code, sign-in by code, several departments for one person, and who may see a phone.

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
P = "E2e#" + secrets.token_hex(6)
drawing, stranding, other = (sql(f"SELECT min(id) FROM public.machines WHERE department='{d}'") for d in ("drawing", "stranding", "screening"))


def fn(name, body, token=ANON):
    return req("POST", f"/functions/v1/{name}", token, body)


def new_code(start=""):
    """A 4-digit code nobody has, beginning with [start]."""
    while True:
        code = start + "".join(secrets.choice("0123456789") for _ in range(4 - len(start)))
        taken = f"SELECT 1 FROM public.user_profiles WHERE employee_code='{code}' UNION ALL SELECT 1 FROM auth.users WHERE email='{code}@energya.local'"
        if code.strip("0") and not sql(taken):
            return code


def arabic(text):
    return text.translate(str.maketrans("0123456789", "٠١٢٣٤٥٦٧٨٩"))


def create(role, **extra):
    s, b = fn("admin-users", {"action": "create", "full_name": "E2E " + role, "password": P, "role": role, **extra}, admin)
    if s == 201:
        sql(f"UPDATE public.user_profiles SET must_change_password=false WHERE id='{b['user']['id']}'")
    return s, b


def person(role, **extra):
    s, b = create(role, **extra)
    check(f"an account is made for a {role}", s == 201, (s, b))
    return (b["user"]["id"], b["user"]) if s == 201 else (None, {})


def sign_in(code, password=P):
    s, b = fn("code-login", {"code": code, "password": password})
    return b.get("access_token") if s == 200 else None


def report(token, machine):
    return rpc("rpc_create_work_order", token, p_command_id=str(uuid.uuid4()), p_wo_id=str(uuid.uuid4()), p_title="E2E people", p_description="", p_machine_id=machine,
               p_type="breakdown", p_priority="high", p_breakdown_type="mechanical")


# --- the code ---
code = new_code()
one, u = person("PRODUCTION_SUPERVISOR", department="drawing", extra_departments=["stranding"], employee_code=code, shift=2)
check("an account is made from the code alone, without an e-mail", u.get("email") == f"{code}@energya.local", u)
check("the shift is kept", u.get("shift") == 2, u)

twin = f"e2e-twin-{code}@test.local"
s, b = create("MAINTENANCE_TECH", email=twin, employee_code=code)
check("a code belongs to one person", s == 409 and b.get("code") == "CODE_EXISTS" and not sql(f"SELECT 1 FROM auth.users WHERE email='{twin}'"), (s, b))
for bad in ("123", "12345", "ab12"):
    s, b = create("MAINTENANCE_TECH", email=f"e2e-bad-{secrets.token_hex(4)}@test.local", employee_code=bad)
    check(f"a new code is exactly 4 digits ({bad} is refused)", s == 400 and b.get("code") == "VALIDATION", (s, b))
s, b = create("MAINTENANCE_TECH")
made = (b.get("user") or {}).get("employee_code") if s == 201 else None
check("a blank code is filled in by the server", bool(made) and len(made) == 4 and made.isdigit() and int(made) >= 1001, (s, b))
check("and that code signs the person in", bool(made) and sign_in(made), made)

zero = new_code("0")
person("MAINTENANCE_TECH", employee_code=zero)
check("a code with a zero in front signs in", sign_in(zero), zero)
check("Arabic digits are the same code", sign_in(arabic(zero)), zero)
check("the zeros in front may be left out", sign_in(zero.lstrip("0")), zero)

s, b = fn("code-login", {"code": code, "password": P})
token = b.get("access_token")
check("signs in with code and password", s == 200 and token and b.get("refresh_token"), (s, b))
s, b = fn("code-login", {"code": code, "password": "wrong"})
s0, b0 = fn("code-login", {"code": "nobody-here", "password": "wrong"})
same = (b.get("error_code"), b.get("msg")) == (b0.get("error_code"), b0.get("msg"))
check("a wrong password and an unknown code get the same answer, without an e-mail", s == s0 == 400 and same and "@" not in json.dumps([b, b0]), (s, b, s0, b0))

a1, a2 = report(token, drawing)[0], report(token, stranding)[0]
a3, b3 = report(token, other)
check("a supervisor acts in every one of their departments and in no other", (a1, a2) == (200, 200) and a3 == 403, (a1, a2, a3, b3))

# --- the general supervisor ---
s, b = create("GENERAL_SUPERVISOR", employee_code=new_code())
check("a general supervisor needs a department", s in (400, 422) and b.get("code") == "VALIDATION", (s, b))
gcode = new_code()
person("GENERAL_SUPERVISOR", department="drawing", extra_departments=["stranding"], employee_code=gcode)
boss = sign_in(gcode)
a1, a2 = report(boss, drawing)[0], report(boss, stranding)[0]
a3, b3 = report(boss, other)
check("a general supervisor reports in all their departments and in no other", (a1, a2) == (200, 200) and a3 == 403, (a1, a2, a3, b3))

s, b = create("PRODUCTION_SUPERVISOR", department="drawing", employee_code=new_code(), shift=4)
check("there are three shifts only", s in (400, 422) and b.get("code") == "VALIDATION", (s, b))

# --- phone and report e-mail ---
pcode = new_code()
pid, p = person("PRODUCTION_SUPERVISOR", department="drawing", employee_code=pcode, phone=arabic("01001234567"), contact_email=" Eng.One@Example.com ")
check("the phone is kept in English digits and the report e-mail in small letters", (p.get("phone"), p.get("contact_email")) == ("01001234567", "eng.one@example.com"), p)
s, rows = req("GET", "/rest/v1/user_contacts?select=user_id,phone", sign_in(pcode))
check("people see their own phone", s == 200 and rows == [{"user_id": pid, "phone": "01001234567"}], (s, rows))
s, rows = req("GET", f"/rest/v1/user_contacts?select=phone&user_id=eq.{pid}", boss)
check("and nobody else's, not even in the same department", s == 200 and rows == [], (s, rows))
s, rows = req("GET", "/rest/v1/user_contacts?select=phone")
check("a stranger sees no phones", s in (401, 403) or rows == [], (s, rows))
s, rows = req("GET", "/rest/v1/user_profiles?select=*", boss)
check("account rows carry no phone", s == 200 and rows and all("phone" not in r and "contact_email" not in r for r in rows), (s, str(rows)[:200]))
s, b = fn("admin-users", {"action": "update", "user_id": pid, "phone": None, "shift": 3}, admin)
kept = b.get("user") or {}
check("the admin changes the shift and takes the phone away, the e-mail stays", s == 200 and kept.get("phone") is None and kept.get("shift") == 3 and kept.get("contact_email") == "eng.one@example.com", (s, b))
s, b = fn("admin-users", {"action": "update", "user_id": pid, "phone": "call me"}, admin)
check("a phone is digits", s in (400, 422) and b.get("code") == "VALIDATION", (s, b))

# --- changing codes ---
next_code = new_code()
s, b = fn("admin-users", {"action": "update", "user_id": one, "employee_code": next_code}, admin)
s1, _ = fn("code-login", {"code": next_code, "password": P})
s2, _ = fn("code-login", {"code": code, "password": P})
check("when the code changes the sign-in follows it", s == 200 and s1 == 200 and s2 == 400, (s, b, s1, s2))
short = "7" + secrets.choice("123456789")
sql(f"UPDATE public.user_profiles SET employee_code='{short}' WHERE id='{one}'")
s, b = fn("admin-users", {"action": "update", "user_id": one, "full_name": "E2E Renamed", "employee_code": short}, admin)
check("an old short code does not stop the account being edited", s == 200, (s, b))
s, b = fn("admin-users", {"action": "update", "user_id": one, "employee_code": short + "1"}, admin)
check("but a new code is 4 digits", s == 400 and b.get("code") == "VALIDATION", (s, b))

# --- an account with an e-mail ---
mail = f"e2e-{secrets.token_hex(4)}@test.local"
mcode = new_code()
two, _ = person("OPERATOR", email=mail, department="drawing", extra_departments=["stranding"], employee_code=mcode)
op = sign_in(mcode)
check("an account with an e-mail signs in with either", op and h.login(mail, P), mcode)
s, rows = req("GET", "/rest/v1/machines?select=department", op)
check("an operator sees the machines of all their departments only", s == 200 and {r["department"] for r in rows} == {"drawing", "stranding"}, s)
a1, b1 = report(op, stranding)
a3, _ = report(op, other)
check("an operator reports in all their departments only", a1 == 200 and a3 == 403, (a1, b1, a3))

dup = new_code()
sql(f"UPDATE public.user_profiles SET employee_code='{dup}' WHERE id IN ('{one}','{two}')")
s, b = fn("code-login", {"code": dup, "password": P})
check("two old accounts with one code: nobody gets the other's account", s == 400, (s, b))
s, _ = fn("admin-users", {"action": "list"}, token)
check("accounts stay the admin's", s == 403, s)
raise SystemExit(h.finish())
