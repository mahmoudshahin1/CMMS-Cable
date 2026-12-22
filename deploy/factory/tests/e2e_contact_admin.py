"""Writing to the admin from the sign-in page, and the copies by e-mail and WhatsApp.

Local stack only. Everything it makes is removed at the end. WhatsApp is a pretend server inside this script.
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python3 factory/tests/e2e_contact_admin.py
MAIL_SINK, MAIL_CA and MAIL_WORKER as in e2e_admin_control.py add a real e-mail.
"""
import json
import os
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, HTTPServer

import lib_http as h
from lib_http import check, req, rpc, sql

admin = h.login(h.ADMIN_EMAIL, h.ADMIN_PASSWORD)
assert admin, "admin login failed"
made, seen = [], []
KEYS = ("admin_whatsapp", "admin_notify")
saved = {k: sql(f"SELECT value FROM public.app_settings WHERE key='{k}'") for k in KEYS}
mail_was = sql("SELECT row_to_json(m) FROM private.mail_server m").replace("'", "''")
wa_was = sql("SELECT row_to_json(m) FROM private.whatsapp m").replace("'", "''")
TAG = uuid.uuid4().hex[:6]


class Meta(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        good = self.headers.get("Authorization") == "Bearer tok-" + TAG
        seen.append((self.path, good, body))
        self.send_response(200 if good else 401)
        self.end_headers()
        self.wfile.write(b'{"messages":[{"id":"x"}]}' if good else b'{"error":{"message":"bad token"}}')

    def log_message(self, *a):
        pass


def write(name, login, message, mid=None, phone="", topic="other", token=None):
    return rpc("rpc_contact_admin", token, p_id=mid or str(uuid.uuid4()), p_name=name, p_login=login, p_message=message, p_phone=phone, p_topic=topic)


def setting(key, value):
    return req("PATCH", f"/rest/v1/app_settings?key=eq.{key}", admin, {"value": value})[0]


def wait(test, seconds=12):
    for _ in range(seconds * 4):
        if test():
            return True
        time.sleep(.25)
    return False


server = HTTPServer(("0.0.0.0", 0), Meta)
threading.Thread(target=server.serve_forever, daemon=True).start()
try:
    setting("admin_notify", '{"email":false,"whatsapp":false}')
    uid, email, password = h.admin_create_user(admin, "OPERATOR", "drawing")
    made.append(uid)
    sql(f"UPDATE public.user_profiles SET must_change_password=false WHERE id='{uid}'")
    token = h.login(email, password)

    mid = str(uuid.uuid4())
    r = [write("محمد " + TAG, email, "حسابي مقفول", mid, "010 1234-5678", "locked")[0] for _ in range(2)]
    s, inbox = req("GET", f"/rest/v1/v_support_inbox?id=eq.{mid}", admin)
    check("C1: a message from the sign-in page lands once in the admin's inbox", r == [204, 204] and len(inbox) == 1 and inbox[0]["full_name"] == "محمد " + TAG and inbox[0]["guest_phone"] == "01012345678" and inbox[0]["subject"] == "حساب مقفول", (r, inbox))
    check("C2: it shows whose account it is about", inbox[0]["account_id"] == uid, inbox)
    a = [req("GET", "/rest/v1/support_tickets?select=id")[0], req("GET", "/rest/v1/v_support_inbox?select=id")[0], req("POST", "/rest/v1/support_tickets", None, {"kind": "message", "subject": "abc", "body": "x", "guest_name": "me"})[0]]
    s, mine = req("GET", f"/rest/v1/support_tickets?select=id&id=eq.{mid}", token)
    check("C3: nobody but the admin reads it, and there is no other way in", all(c >= 400 for c in a) and mine == [], (a, mine))
    bad = [write("x", "", "hello")[0], write("name", "", "")[0], write("name", "", "y" * 1001)[0], write("name", "", "hello", phone="12")[0]]
    check("C4: empty or oversized messages are refused", all(c >= 400 for c in bad), bad)
    r = [write("محمد " + TAG, email, f"تاني {i}")[0] for i in range(4)]
    check("C5: the same person cannot fill the inbox", r == [204, 204, 400, 400], r)
    s, b = rpc("rpc_admin_update_ticket", admin, p_id=mid, p_status="resolved", p_reply="تم")
    check("C6: the admin closes it like any other message", s == 200, (s, b))

    s = setting("admin_whatsapp", "010 1234 5678")
    pub = req("GET", "/rest/v1/app_settings?select=key,value")[1]
    check("W1: the admin's WhatsApp number is made ready for a chat link, and only contact details are public", s < 300 and {x["key"]: x["value"] for x in pub}.get("admin_whatsapp") == "201012345678" and {x["key"] for x in pub} == {"admin_contact_email", "admin_whatsapp"}, pub)
    check("W2: a wrong number is refused", setting("admin_whatsapp", "12") >= 400)
    base = {"phone_id": "106540352242922", "template": "cmms_new_message", "language": "ar", "to_number": "01012345678"}
    codes = [rpc("rpc_admin_save_whatsapp", token, p=base)[0], rpc("rpc_admin_whatsapp", token)[0], rpc("rpc_admin_test_whatsapp", token)[0]]
    check("W3: only the admin sets WhatsApp up", all(c >= 400 for c in codes), codes)
    s0, _ = rpc("rpc_admin_test_whatsapp", admin)
    s, b = rpc("rpc_admin_save_whatsapp", admin, p={**base, "token": "tok-" + TAG})
    sql(f"UPDATE private.whatsapp SET api_url='http://host.docker.internal:{server.server_port}'")
    s2, w = rpc("rpc_admin_whatsapp", admin)
    check("W4: without a token there is nothing to test, and the token never comes back out", s0 >= 400 and s < 300 and w["has_token"] and "tok-" not in json.dumps(w), (s0, s, b, w))
    setting("admin_notify", '{"email":false,"whatsapp":true}')
    write("علي " + TAG, "77" + TAG, "نسيت كلمة السر\nمحتاج واحدة جديدة", topic="password")
    ok = wait(lambda: len(seen) == 1)
    path, good, body = seen[0] if seen else ("", False, {})
    texts = [p["text"] for p in body.get("template", {}).get("components", [{"parameters": []}])[0]["parameters"]]
    check("W5: a new message goes to WhatsApp the way Meta wants it", ok and good and path == "/106540352242922/messages" and body["to"] == "201012345678" and body["type"] == "template" and len(texts) == 2 and "\n" not in "".join(texts) and "محتاج واحدة" in texts[1], seen)
    check("W6: the admin sees that it went out", wait(lambda: rpc("rpc_admin_whatsapp", admin)[1]["last_status"] == 200))
    rpc("rpc_admin_save_whatsapp", admin, p={**base, "token": "wrong"})
    rpc("rpc_admin_test_whatsapp", admin)
    check("W7: and why, when Meta refuses it", wait(lambda: "bad token" in (rpc("rpc_admin_whatsapp", admin)[1]["last_error"] or "")), rpc("rpc_admin_whatsapp", admin))
    sql("UPDATE private.whatsapp SET api_url='http://host.docker.internal:1'")
    s, b = write("سعيد " + TAG, "", "الواتساب واقع")
    check("W8: when WhatsApp is down the message still reaches the inbox", s == 204 and sql(f"SELECT count(*) FROM public.support_tickets WHERE guest_name='سعيد {TAG}'") == "1", (s, b))

    if os.environ.get("MAIL_SINK"):
        host, port, name, secret = os.environ["MAIL_SINK"].split(":")
        sql(f"UPDATE private.mail_server SET worker_url='http://{os.environ.get('MAIL_WORKER', 'functions')}:9000/daily-report'")
        s, b = rpc("rpc_admin_save_mail_server", admin, p={"host": host, "port": int(port), "security": "starttls", "username": name, "from_email": "cmms@example.com", "from_name": "CMMS",
                   "api_key": h.ANON, "ca_cert": open(os.environ["MAIL_CA"]).read(), "password": secret})
        setting("admin_notify", '{"email":true,"whatsapp":false}')
        write("منى " + TAG, "", "<b>مش قادرة أدخل</b>")
        q = "SELECT status||'|'||error FROM public.report_mails WHERE kind='notice' ORDER BY created_at DESC LIMIT 1"
        check("E1: the message also goes to the admin's e-mail", wait(lambda: sql(q).startswith(("sent", "failed")), 25) and sql(q) == "sent|", (s, b, sql(q)))
finally:
    server.shutdown()
    for k, v in saved.items():
        sql(f"UPDATE public.app_settings SET value = $v${v}$v$ WHERE key='{k}'")
    sql(f"DELETE FROM private.mail_server; INSERT INTO private.mail_server SELECT * FROM json_populate_record(NULL::private.mail_server, '{mail_was}')")
    sql(f"DELETE FROM vault.secrets WHERE id = (SELECT token_id FROM private.whatsapp); DELETE FROM private.whatsapp; INSERT INTO private.whatsapp SELECT * FROM json_populate_record(NULL::private.whatsapp, '{wa_was}')")
    ids = ",".join(f"'{u}'" for u in made) or "NULL"
    sql(f"DELETE FROM public.support_tickets WHERE guest_name LIKE '% {TAG}'; DELETE FROM public.report_mails WHERE notice::text LIKE '%{TAG}%'; BEGIN; SET LOCAL session_replication_role = replica; "
        f"DELETE FROM public.admin_audit_log WHERE target_user_id IN ({ids}); DELETE FROM public.user_factory_access WHERE user_id IN ({ids}); DELETE FROM public.user_profiles WHERE id IN ({ids}); COMMIT; DELETE FROM auth.users WHERE id IN ({ids})")
raise SystemExit(h.finish())
