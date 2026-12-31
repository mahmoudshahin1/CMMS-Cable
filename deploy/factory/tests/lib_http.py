"""Shared HTTP + Postgres fixture helpers for local factory E2E tests.

Reads deploy/.env the same way e2e_admin_rbac.py does. Never targets cloud.
"""
import json
import os
import pathlib
import secrets
import subprocess
import urllib.error
import urllib.request

DEPLOY = pathlib.Path(__file__).resolve().parents[2]
ENV = {}
for _line in (DEPLOY / ".env").read_text(encoding="utf-8").splitlines():
    if "=" in _line and not _line.startswith("#"):
        _k, _v = _line.split("=", 1)
        ENV[_k.strip()] = _v.strip().strip('"')

API = os.environ.get("CMMS_API_BASE") or f"http://127.0.0.1:{ENV.get('API_GW_HTTP_PORT') or '8000'}"
ANON = ENV["ANON_KEY"]
ADMIN_EMAIL = os.environ.get("CMMS_ADMIN_EMAIL", "")
ADMIN_PASSWORD = os.environ.get("CMMS_ADMIN_PASSWORD", "")

_results = []


def req(method, path, token=None, body=None, headers=None, raw=None):
    h = {"apikey": ANON}
    if raw is None:
        h["Content-Type"] = "application/json"
    if token:
        h["Authorization"] = f"Bearer {token}"
    if headers:
        h.update(headers)
    data = raw if raw is not None else (json.dumps(body).encode("utf-8") if body is not None else None)
    r = urllib.request.Request(API + path, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(r, timeout=30) as resp:
            txt = resp.read()
            ct = resp.headers.get_content_type()
            return resp.status, (json.loads(txt) if txt and ct == "application/json" else txt)
    except urllib.error.HTTPError as e:
        txt = e.read()
        try:
            return e.code, json.loads(txt)
        except Exception:
            return e.code, txt


def login(email, password):
    s, d = req("POST", "/auth/v1/token?grant_type=password", body={"email": email, "password": password})
    return d.get("access_token") if s == 200 and isinstance(d, dict) else None


def admin_create_user(admin_token, role, department=None, specialty=None):
    tag = secrets.token_hex(4)
    email = f"e2e-{role.lower()}-{tag}@test.local"
    password = "E2e#" + secrets.token_hex(6)
    payload = {
        "action": "create",
        "email": email,
        "password": password,
        "full_name": f"E2E {role} {tag}",
        "role": role,
    }
    if department is not None:
        payload["department"] = department
    if specialty is not None:
        payload["specialty"] = specialty
    s, d = req("POST", "/functions/v1/admin-users", token=admin_token, body=payload)
    if s != 201 or not isinstance(d, dict) or "user" not in d:
        raise RuntimeError(f"admin_create_user failed ({s}): {d}")
    # A password the admin sets must be changed first; the tests work as somebody who did.
    sql(f"UPDATE public.user_profiles SET must_change_password=false WHERE id='{d['user']['id']}'")
    return d["user"]["id"], email, password


def rpc(name, token, **params):
    return req("POST", f"/rest/v1/rpc/{name}", token=token, body=params)


def check(name, cond, detail=""):
    ok = bool(cond)
    _results.append((name, ok))
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else f"  -> {detail}"))
    return ok


def finish():
    passed = sum(1 for _, ok in _results if ok)
    total = len(_results)
    print(f"\n{passed}/{total} passed")
    return 0 if passed == total and total > 0 else 1


def throwaway_only():
    """For suites that leave their data behind: only on a copy that is thrown away afterwards."""
    if os.environ.get("CMMS_THROWAWAY") != "1":
        raise SystemExit("This suite needs a throwaway system (CMMS_THROWAWAY=1).")


def sql(query):
    # The logs are append-only. On a throwaway copy nothing needs cleaning, so their rows stay.
    if os.environ.get("CMMS_THROWAWAY") == "1" and any(f"DELETE FROM public.{t}" in query for t in ("admin_audit_log", "work_order_events")):
        return ""
    proc = subprocess.run(
        ["docker", "compose", "exec", "-T", "db", "psql", "-U", "postgres", "-d", "postgres", "-qAt", "-c", query],
        cwd=str(DEPLOY),
        capture_output=True,
        text=True,
        check=True,
    )
    return proc.stdout.strip()


def make_old_both(wo_id):
    """An order from before "one trade per report": two trades on one order."""
    sql(
        "ALTER TABLE public.work_orders DISABLE TRIGGER trg_one_trade; "
        "UPDATE public.work_orders SET breakdown_type='mechanical_electrical', "
        f"failure_categories=ARRAY['mechanical','electrical'] WHERE id='{wo_id}'; "
        "ALTER TABLE public.work_orders ENABLE TRIGGER trg_one_trade; "
        "INSERT INTO public.work_order_specialty_tracks (work_order_id, specialty, status) "
        f"VALUES ('{wo_id}','mechanical','open'), ('{wo_id}','electrical','open') "
        "ON CONFLICT (work_order_id, specialty) DO NOTHING;"
    )
