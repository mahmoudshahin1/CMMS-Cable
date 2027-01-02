"""The admin's controls: permissions, added roles, the order's path, approvals, corrections,
request paths, attendance and the morning e-mail.

Local stack only. Everything it changes is put back at the end.
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python3 factory/tests/e2e_admin_control.py
MAIL_SINK=host:port:user:password (a mail server that keeps what it gets) adds a real send
(MAIL_CA = its certificate authority file, MAIL_WORKER = the container running the function).
"""
import json
import os
import time
import uuid

import lib_http as h
from lib_http import check, req, rpc, sql

admin = h.login(h.ADMIN_EMAIL, h.ADMIN_PASSWORD)
assert admin, "admin login failed"
made = []
KEYS = ("order_flow", "due_hours", "shifts", "attendance", "daily_report")
saved = {k: sql(f"SELECT value FROM public.app_settings WHERE key='{k}'") for k in KEYS}
machine = sql("SELECT id FROM public.machines WHERE department='drawing' AND status='running' ORDER BY code LIMIT 1")
flow_id = sql("SELECT id FROM public.request_flows WHERE code='WR'")
making = sql("SELECT id FROM public.workshops WHERE kind='making' LIMIT 1")
section = sql("SELECT workshop_id FROM public.workshop_departments WHERE department='drawing'")


def user(role, dept=None, spec=None):
    uid, email, password = h.admin_create_user(admin, role, dept, spec)
    made.append(uid)
    sql(f"UPDATE public.user_profiles SET must_change_password=false WHERE id='{uid}'")
    return {"id": uid, "email": email, "token": h.login(email, password)}


def setting(key, value):
    return req("PATCH", f"/rest/v1/app_settings?key=eq.{key}", admin, {"value": json.dumps(value)}, {"Prefer": "return=representation"})


maintenance = sql("SELECT id FROM public.flows WHERE key='maintenance'")
first_version = int(sql("SELECT live_version FROM public.flows WHERE key='maintenance'"))
first_graph = sql("SELECT v.graph FROM public.flows l JOIN public.flow_versions v ON v.flow_id=l.id AND v.number=l.live_version WHERE l.key='maintenance'")


def publish(graph):
    """Saves a drawing of the fault report's flow, puts it on trial and confirms it, the way the admin does."""
    s, f = rpc("rpc_flow", admin, p_id=maintenance)
    s, b = rpc("rpc_flow_save", admin, p_id=maintenance, p_name_ar=f["name_ar"], p_name_en=f["name_en"], p_graph=graph, p_seen=f["draft_at"])
    assert s == 200, (s, b)
    if not b["changed"]:
        return
    s, b = rpc("rpc_flow_trial", admin, p_id=maintenance)
    assert s == 200, (s, b)
    s, b = rpc("rpc_flow_confirm", admin, p_id=maintenance, p_version=b["trial_version"])
    assert s == 200, (s, b)


def flow(due=None, accept=None, **rules):
    """The path as it was before this test, with these rules on its stages."""
    graph = json.loads(first_graph)
    nodes = {n["id"]: n for n in graph["nodes"]}
    stage = {n["stage"]: n for n in graph["nodes"] if n["kind"] == "stage"}
    for name, at in (("require_photo", "completed"), ("require_root_cause", "completed"), ("require_failure_code", "completed")):
        if name in rules:
            stage[at]["rules"] = {**stage[at].get("rules", {}), name: rules[name]}
    test = rules.get("test_run")
    if test == "off" and "verified" in stage:
        gone = stage["verified"]
        for n in nodes.values():
            n["next"] = {k: gone["next"]["done"] if v == gone["id"] else v for k, v in n["next"].items()}
        graph["nodes"] = [n for n in graph["nodes"] if n is not gone]
    elif test and "verified" in stage:
        stage["verified"]["rules"] = {"required": test == "required"}
    if due:
        graph["start"]["due"] = due
    if accept:
        close = stage["verifiedClosed"]["id"]
        for n in graph["nodes"]:
            n["next"] = {k: accept["id"] if v == close else v for k, v in n["next"].items()}
        graph["nodes"].append({**accept, "next": {"yes": close, "no": None}})
    publish(graph)


def order(reporter, kind="mechanical"):
    wid = str(uuid.uuid4())
    s, b = rpc("rpc_create_work_order", reporter["token"], p_command_id=str(uuid.uuid4()), p_wo_id=wid, p_title="E2E control", p_description="", p_machine_id=machine,
               p_type="breakdown", p_priority="high", p_breakdown_type=kind, p_failure_categories=[kind])
    assert s == 200, (s, b)
    return wid


def act(fn, who, wid, **p):
    v = int(sql(f"SELECT version FROM public.work_orders WHERE id='{wid}'"))
    return rpc(fn, who["token"], p_command_id=str(uuid.uuid4()), p_wo_id=wid, p_expected_version=v, **p)


def repaired(rep, lead, tech):
    wid = order(rep)
    act("rpc_assign_work_order", lead, wid, p_technician_id=tech["id"])
    act("rpc_start_work_order", tech, wid)
    return wid


def finish(tech, wid, **p):
    return act("rpc_complete_work_order", tech, wid, **{"p_root_cause": "x", "p_actions_taken": "y", "p_failure_code": code, **p})


def status(wid):
    return sql(f"SELECT status FROM public.work_orders WHERE id='{wid}'")


A = {"token": admin}
code = sql("SELECT code FROM public.failure_codes WHERE category='mechanical' AND is_active LIMIT 1")
try:
    sup, sup2 = user("PRODUCTION_SUPERVISOR", "drawing"), user("PRODUCTION_SUPERVISOR", "extrusion")
    lead, tech, eng = user("MAINTENANCE_SUPERVISOR"), user("MAINTENANCE_TECH", None, "mechanical"), user("PRODUCTION_ENGINEER", "drawing")

    # ---- permissions ----
    s, cfg = rpc("rpc_app_config", sup["token"])
    check("P1: the app is told what this person may do", s == 200 and "order_create" in cfg["permissions"] and "order_assign" not in cfg["permissions"] and "shifts" in cfg["settings"] and "daily_report" not in cfg["settings"], (s, cfg))
    s, b = req("POST", "/rest/v1/role_permissions", sup["token"], {"role_code": "PRODUCTION_SUPERVISOR", "action": "order_assign"})
    check("P2: only the admin changes permissions", s >= 400, (s, b))
    wid = order(sup)
    s, b = act("rpc_assign_work_order", sup, wid, p_technician_id=tech["id"])
    check("P3: production cannot assign, as before", s >= 400, (s, b))
    req("POST", "/rest/v1/role_permissions", admin, {"role_code": "PRODUCTION_SUPERVISOR", "action": "order_assign"})
    s, b = act("rpc_assign_work_order", sup, wid, p_technician_id=tech["id"])
    check("P4: once the admin allows it, they can", s == 200, (s, b))
    req("DELETE", "/rest/v1/role_permissions?role_code=eq.PRODUCTION_SUPERVISOR&action=eq.order_assign", admin)
    req("DELETE", "/rest/v1/role_permissions?role_code=eq.PRODUCTION_SUPERVISOR&action=eq.order_create", admin)
    s, b = rpc("rpc_create_work_order", sup["token"], p_command_id=str(uuid.uuid4()), p_wo_id=str(uuid.uuid4()), p_title="x", p_description="", p_machine_id=machine, p_type="breakdown", p_priority="low", p_breakdown_type="mechanical")
    check("P5: a permission taken away stops working at once", s >= 400 and "FORBIDDEN" in str(b), (s, b))
    req("POST", "/rest/v1/role_permissions", admin, {"role_code": "PRODUCTION_SUPERVISOR", "action": "order_create"})
    s, b = req("POST", "/rest/v1/factory_roles", admin, {"code": "E2E_SHIFT_LEAD", "name_en": "E2E", "name_ar": "اختبار", "web_access": True, "acts_as": "MAINTENANCE_SUPERVISOR"})
    lead2 = user("E2E_SHIFT_LEAD")
    s, cfg = rpc("rpc_app_config", lead2["token"])
    s2, rows = req("GET", f"/rest/v1/work_orders?id=eq.{wid}&select=id", lead2["token"])
    check("P6: an added role works like the role it copies", cfg["acts_as"] == "MAINTENANCE_SUPERVISOR" and "order_assign" in cfg["permissions"] and len(rows) == 1, (cfg, rows))
    s, b = req("POST", "/rest/v1/factory_roles", admin, {"code": "E2E_FAKE_ADMIN", "name_en": "E2E", "name_ar": "اختبار", "acts_as": "ADMIN"})
    check("P7: an added role cannot work like the admin", s >= 400, (s, b))
    s, b = req("DELETE", "/rest/v1/factory_roles?code=eq.E2E_SHIFT_LEAD", admin)
    s2, b2 = req("DELETE", "/rest/v1/factory_roles?code=eq.OPERATOR", admin)
    check("P8: a role in use, or a built-in one, cannot be deleted", s >= 400 and s2 >= 400, (s, b, s2, b2))

    # ---- the order's path ----
    s, b = setting("order_flow", {"test_run": "required"})
    s2, b2 = setting("shifts", {"shift1": "25:00", "shift2": "15:30", "shift3": "23:00"})
    check("O1: a wrong setting is refused, and the path is set by its flow only", s >= 400 and s2 >= 400, (s, b, s2, b2))
    rpc("rpc_flow_trial_setup", admin, p_department="drawing", p_testers=[])
    flow(due={"critical": 4, "high": 10, "medium": 72, "low": 168})
    wid = order(sup)
    check("O2: the due time follows the setting", sql(f"SELECT round(extract(epoch FROM due_at-created_at)/3600) FROM public.work_orders WHERE id='{wid}'") == "10")
    flow(test_run="required", require_photo=True, require_root_cause=False, require_failure_code=False)
    wid = repaired(sup, lead, tech)
    s, b = finish(tech, wid)
    check("O3: no photo, no completion, when the admin asks for one", s >= 400 and "photo_required" in str(b) and status(wid) == "inProgress", (s, b))
    flow(test_run="required", require_root_cause=False, require_failure_code=False)
    wid = repaired(sup, lead, tech)  # the one before keeps the path it began on
    s, b = finish(tech, wid, p_root_cause="", p_failure_code=None)
    check("O4: cause and code can be made optional", s == 200, (s, b))
    s, b = act("rpc_close_work_order", lead, wid)
    check("O5: closing waits for the production test when it is required", s >= 400 and "test_run_required" in str(b), (s, b))
    s, b = act("rpc_confirm_test_run", sup, wid, p_outcome="fixed")
    s2, b2 = act("rpc_close_work_order", lead, wid)
    check("O6: after the test it closes", s == 200 and s2 == 200 and status(wid) == "verifiedClosed", (s, b, s2, b2))
    flow(test_run="off")
    wid = repaired(sup, lead, tech)
    finish(tech, wid)
    s, b = act("rpc_confirm_test_run", sup, wid, p_outcome="fixed")
    check("O7: with the test off, there is no test", s >= 400, (s, b))
    flow(accept={"id": "accept", "kind": "approval", "x": 0, "y": 0, "title": {"ar": "موافقة المهندس (اختبار)", "en": ""}, "who": [{"who": "roles", "roles": ["PRODUCTION_ENGINEER"]}], "need": "any",
                 "text": {"ar": "", "en": ""}, "note_required": True, "hours": None, "late": "remind", "late_to": []}, require_root_cause=False, require_failure_code=False)
    wid = repaired(sup, lead, tech)
    finish(tech, wid)
    step = rpc("rpc_order_approvals", eng["token"], p_wo_id=wid)[1][0]["step_id"]
    s, b = act("rpc_close_work_order", lead, wid)
    check("O8: an added approval step holds the order", s >= 400 and "FLOW_APPROVAL_REQUIRED" in str(b), (s, b))
    s1, b1 = rpc("rpc_approve_order_step", lead["token"], p_wo_id=wid, p_step_id=step, p_note="ok")
    s2, b2 = rpc("rpc_approve_order_step", eng["token"], p_wo_id=wid, p_step_id=step, p_note="")
    s3, b3 = rpc("rpc_approve_order_step", eng["token"], p_wo_id=wid, p_step_id=step, p_note="تمام")
    check("O9: only the chosen role approves, with a note if asked", s1 >= 400 and s2 >= 400 and s3 in (200, 204), (s1, s2, s3, b3))
    s, rows = rpc("rpc_order_approvals", lead["token"], p_wo_id=wid)
    s2, b2 = act("rpc_close_work_order", lead, wid)
    check("O10: then it closes", s2 == 200 and rows[0]["approved_at"], (s2, b2, rows))
    act("rpc_reopen_work_order", lead, wid, p_reason="again")
    check("O11: reopening asks for the approval again", all(not r["approved_at"] for r in rpc("rpc_order_approvals", lead["token"], p_wo_id=wid)[1]))
    s, b = rpc("rpc_flow_restore", admin, p_id=maintenance, p_version=first_version)
    check("O11b: going back to an earlier version", s == 200 and b["live_version"] == first_version, (s, b))

    s, b = rpc("rpc_admin_update_order", lead["token"], p_wo_id=wid, p_patch={"title": "x"}, p_reason="x")
    s2, b2 = rpc("rpc_admin_update_order", admin, p_wo_id=wid, p_patch={"title": "معدل", "breakdown_type": "electrical", "status": "verifiedClosed"}, p_reason="تصحيح")
    row = sql(f"SELECT title||'|'||status||'|'||breakdown_type||'|'||(SELECT string_agg(specialty||status,',') FROM public.work_order_specialty_tracks WHERE work_order_id='{wid}') FROM public.work_orders WHERE id='{wid}'")
    check("O12: the admin corrects an order, nobody else", s >= 400 and s2 in (200, 204) and row == "معدل|verifiedClosed|electrical|electricalcompleted", (s, s2, b2, row))
    s, b = rpc("rpc_admin_update_order", admin, p_wo_id=wid, p_patch={"code": "X-1"}, p_reason="x")
    check("O13: the code stays as it is", s >= 400, (s, b))
    wid = order(sup)
    s, b = rpc("rpc_admin_delete_order", sup["token"], p_wo_id=wid, p_reason="x")
    s2, b2 = rpc("rpc_admin_delete_order", admin, p_wo_id=wid, p_reason="اختبار")
    s3, log = req("GET", "/rest/v1/admin_audit_log?action=eq.order.delete&order=id.desc&limit=1", admin)
    check("O14: the admin deletes an order, and it is written down", s >= 400 and s2 in (200, 204) and status(wid) == "" and log[0]["details"]["before"]["id"] == wid, (s, s2, b2, log))
    s, b = req("DELETE", "/rest/v1/work_order_events?id=not.is.null", admin)
    check("O15: history still cannot be erased directly", s >= 400, (s, b))

    # ---- workshop requests ----
    plain = user("MAINTENANCE_TECH")
    maker = user("MAINTENANCE_TECH")
    s, b = req("GET", "/rest/v1/requests?select=id", tech["token"])
    rid = str(uuid.uuid4())
    make = dict(p_flow_id=flow_id, p_title="بكرة كابستان", p_machine_id=machine, p_data={"job": "تصنيع جديد", "quantity": "2"})
    s, b = rpc("rpc_request_create", tech["token"], p_id=rid, **make)
    check("R1: while on trial, only the admin can send one", s >= 400, (s, b))
    s, b = rpc("rpc_request_create", admin, p_id=rid, **{**make, "p_data": {"job": "تصنيع جديد"}})
    check("R2: a required question must be answered", s >= 400 and "FIELD_REQUIRED" in str(b), (s, b))
    sql(f"INSERT INTO public.workshop_members VALUES ('{section}','{tech['id']}'),('{making}','{maker['id']}'); INSERT INTO public.department_engineers VALUES ('drawing','{eng['id']}'); UPDATE public.request_flows SET status='active' WHERE id='{flow_id}'")
    s, b = rpc("rpc_request_create", plain["token"], p_id=str(uuid.uuid4()), **make)
    s2, code1 = rpc("rpc_request_create", tech["token"], p_id=rid, **make)
    s3, code2 = rpc("rpc_request_create", tech["token"], p_id=rid, **make)
    check("R3: the workshop technician sends it, once, and gets a number", s >= 400 and s2 == 200 and str(code1).startswith("WR-") and code1 == code2, (s, b, s2, code1, code2))
    seen = [len(req("GET", f"/rest/v1/requests?id=eq.{rid}&select=id", u["token"])[1]) for u in (tech, eng, maker, plain, sup2)]
    check("R4: seen by the people on its path only", seen == [1, 1, 1, 0, 0], seen)
    s, b = rpc("rpc_request_act", maker["token"], p_id=rid, p_action="next")
    s2, b2 = rpc("rpc_request_act", eng["token"], p_id=rid, p_action="next", p_note="موافق")
    check("R5: the department's engineer approves first", s >= 400 and s2 in (200, 204), (s, b, s2, b2))
    s, b = rpc("rpc_request_act", maker["token"], p_id=rid, p_action="next")
    s2, b2 = rpc("rpc_request_act", maker["token"], p_id=rid, p_action="next", p_route="outside")
    now = sql(f"SELECT s.code FROM public.requests r JOIN public.request_flow_steps s ON s.id=r.step_id WHERE r.id='{rid}'")
    check("R6: the making workshop chooses inside or outside", s >= 400 and s2 in (200, 204) and now == "order", (s, b, s2, b2, now))
    rpc("rpc_request_act", maker["token"], p_id=rid, p_action="next", p_data={"supplier": "مورد", "cost": "1500"})
    rpc("rpc_request_act", maker["token"], p_id=rid, p_action="next")
    s, b = rpc("rpc_request_act", maker["token"], p_id=rid, p_action="next")
    s2, b2 = rpc("rpc_request_act", tech["token"], p_id=rid, p_action="next")
    row = sql(f"SELECT status||'|'||route||'|'||(data->>'supplier') FROM public.requests WHERE id='{rid}'")
    check("R7: the technician receives it and it is done", s >= 400 and s2 in (200, 204) and row == "done|outside|مورد", (s, s2, b2, row))
    rid2 = str(uuid.uuid4())
    rpc("rpc_request_create", tech["token"], p_id=rid2, **make)
    rpc("rpc_request_act", eng["token"], p_id=rid2, p_action="next")
    rpc("rpc_request_act", maker["token"], p_id=rid2, p_action="next", p_route="inside")
    now = sql(f"SELECT s.code FROM public.requests r JOIN public.request_flow_steps s ON s.id=r.step_id WHERE r.id='{rid2}'")
    s, b = rpc("rpc_request_act", maker["token"], p_id=rid2, p_action="back", p_note="راجعوا المقاس")
    now2 = sql(f"SELECT s.code||coalesce(r.route,'-') FROM public.requests r JOIN public.request_flow_steps s ON s.id=r.step_id WHERE r.id='{rid2}'")
    check("R8: inside goes to making; sending back asks again", now == "make" and now2 == "decide-", (now, now2, b))
    s, f = req("GET", f"/rest/v1/request_flows?id=eq.{flow_id}&select=*,steps:request_flow_steps(*)", admin)
    f = f[0]
    f["steps"].sort(key=lambda x: x["position"])
    s, b = rpc("rpc_admin_save_flow", sup["token"], p_flow=f)
    s2, b2 = rpc("rpc_admin_save_flow", admin, p_flow={**f, "steps": [x for x in f["steps"] if x["code"] != "decide"]})
    s3, b3 = rpc("rpc_admin_save_flow", admin, p_flow={**f, "steps": f["steps"][:1] + [{"name_ar": "مراجعة الجودة", "actor": "roles", "roles": ["PLANT_MANAGER"]}] + f["steps"][1:]})
    n = sql(f"SELECT string_agg(name_ar, '>' ORDER BY position) FROM public.request_flow_steps WHERE flow_id='{flow_id}'")
    check("R9: the admin adds a step; a step in use cannot vanish", s >= 400 and s2 >= 400 and s3 == 200 and "مراجعة الجودة" in n, (s, s2, b2, s3, b3, n))
    s, b = rpc("rpc_admin_save_flow", admin, p_flow=f)
    check("R10: and takes it out again", s == 200 and "مراجعة" not in sql(f"SELECT string_agg(name_ar, '>') FROM public.request_flow_steps WHERE flow_id='{flow_id}'"), (s, b))
    s, b = req("POST", f"/storage/v1/object/request-files/{rid2}/a.png", tech["token"], raw=b"\x89PNG\r\n\x1a\n" + b"0" * 64, headers={"Content-Type": "image/png"})
    s1, b1 = rpc("rpc_request_add_file", tech["token"], p_id=rid2, p_path=f"{rid2}/a.png", p_name="رسمة")
    s2, b2 = req("GET", f"/storage/v1/object/request-files/{rid2}/a.png", plain["token"])
    check("R11: a drawing is attached, and outsiders cannot open it", s == 200 and s1 in (200, 204) and s2 >= 400, (s, b, s1, b1, s2))

    # ---- attendance ----
    s, e = req("POST", "/rest/v1/employees", admin, [{"code": "E2E-1", "name": "عامل اختبار", "department": "drawing"}, {"code": "E2E-2", "name": "عامل اختبار", "department": "extrusion"}], {"Prefer": "return=representation"})
    assert s == 201, (s, e)
    e1, e2 = e[0]["id"], e[1]["id"]
    day = sql("SELECT (now() AT TIME ZONE 'Africa/Cairo')::date - 1")
    s, b = rpc("rpc_attendance_save", sup["token"], p_rows=[{"employee_id": e1, "day": day, "kind": "present"}])
    s2, rows = req("GET", "/rest/v1/employees?select=id", sup["token"])
    check("H1: while on trial, only the admin sees attendance", s >= 400 and rows == [], (s, b, rows))
    setting("attendance", {**json.loads(saved["attendance"]), "status": "on"})
    req("POST", "/rest/v1/role_permissions", admin, {"role_code": "PRODUCTION_SUPERVISOR", "action": "attendance_manage"})
    s, b = rpc("rpc_attendance_save", sup["token"], p_rows=[{"employee_id": e1, "day": day, "kind": "annual", "overtime_hours": 0}])
    s2, b2 = rpc("rpc_attendance_save", sup["token"], p_rows=[{"employee_id": e2, "day": day, "kind": "present"}])
    s3, rows = req("GET", "/rest/v1/employees?select=id", sup["token"])
    check("H2: a supervisor records their own department only", s == 200 and s2 >= 400 and e1 in [r["id"] for r in rows] and e2 not in [r["id"] for r in rows], (s, b, s2, len(rows)))
    s, b = rpc("rpc_attendance_save", sup["token"], p_rows=[{"employee_id": e1, "day": day, "kind": "party"}])
    s2, b2 = rpc("rpc_attendance_save", sup["token"], p_rows=[{"employee_id": e1, "day": day, "kind": "present", "overtime_hours": 30}])
    check("H3: unknown kinds and 30-hour days are refused", s >= 400 and s2 >= 400, (s, s2))
    rpc("rpc_attendance_save", sup["token"], p_rows=[{"employee_id": e1, "day": day, "kind": ""}])
    check("H4: an emptied cell is removed", sql(f"SELECT count(*) FROM public.attendance_days WHERE employee_id='{e1}'") == "0")

    # ---- morning e-mail ----
    s, b = rpc("rpc_admin_mail_server", sup["token"])
    s2, b2 = req("GET", "/rest/v1/report_mails?select=id", sup["token"])
    s3, b3 = rpc("mail_take", admin, p_key="x")
    check("M1: mail settings and messages are the admin's only", s >= 400 and b2 == [] and s3 >= 400, (s, b, s2, b2, s3, b3))
    s, d = rpc("rpc_admin_report_preview", admin, p_user_id=eng["id"])
    check("M2: an engineer's report covers their department's machines", s == 200 and len(d["machines"]) == int(sql("SELECT count(*) FROM public.machines WHERE department='drawing' AND NOT is_trial")) and d["internal"], (s, str(d)[:200]))
    s, d2 = rpc("rpc_admin_report_preview", admin, p_user_id=lead["id"])
    check("M3: a maintenance supervisor's leaves internal stops out", s == 200 and not d2["internal"] and len(d2["machines"]) > len(d["machines"]), (s, str(d2)[:200]))
    if os.environ.get("MAIL_SINK"):
        host, port, name, secret = os.environ["MAIL_SINK"].split(":")
        keep = sql("SELECT row_to_json(m) FROM private.mail_server m").replace("'", "''")
        try:
            sql(f"UPDATE private.mail_server SET worker_url='http://{os.environ.get('MAIL_WORKER', 'functions')}:9000/daily-report'")
            base = {"host": host, "port": int(port), "security": "starttls", "username": name, "from_email": "cmms@example.com", "from_name": "صيانة إنيرجيا", "api_key": h.ANON, "ca_cert": open(os.environ["MAIL_CA"]).read() if os.environ.get("MAIL_CA") else ""}
            s, b = rpc("rpc_admin_save_mail_server", admin, p={**base, "password": secret})
            s2, m = rpc("rpc_admin_mail_server", admin)
            check("M4: the password goes in and never comes out", s in (200, 204) and m["has_password"] and secret not in json.dumps(m) and secret not in sql("SELECT coalesce(string_agg(details::text,''),'') FROM public.admin_audit_log WHERE action='mail_server.update'"), (s, b, m))

            def sent(mid):
                for _ in range(40):
                    r = sql(f"SELECT status||'|'||error FROM public.report_mails WHERE id='{mid}'")
                    if r.split("|")[0] in ("sent", "failed"):
                        return r
                    time.sleep(0.5)
                return r
            s, mid = rpc("rpc_admin_send_report", admin, p_user_id=eng["id"], p_to="engineer@example.com")
            r = sent(mid)
            check("M5: a test report is sent over a secure, signed-in connection", r == "sent|", (s, mid, r))
            s, mid = rpc("rpc_admin_send_report", admin, p_user_id=eng["id"], p_to="nobody@example.com")
            r = sent(mid)
            check("M6: a refused address says why", r.startswith("failed|") and "550" in r, r)
            req("POST", "/rest/v1/report_recipients", admin, [{"user_id": eng["id"], "email": "engineer@example.com"}, {"user_id": lead["id"], "email": ""}])
            setting("daily_report", {"enabled": True, "time": "00:00", "days": [0, 1, 2, 3, 4, 5, 6]})
            sql("SELECT private.queue_daily_reports(); SELECT private.queue_daily_reports();")
            rows = sql(f"SELECT count(*) FROM public.report_mails WHERE kind='daily' AND user_id IN ('{eng['id']}','{lead['id']}')")
            m1 = sent(sql(f"SELECT id FROM public.report_mails WHERE kind='daily' AND user_id='{eng['id']}'"))
            m2 = sent(sql(f"SELECT id FROM public.report_mails WHERE kind='daily' AND user_id='{lead['id']}'"))
            check("M7: the morning run writes one message each, and reports an address that is not real", rows == "2" and m1 == "sent|" and m2.startswith("failed|"), (rows, m1, m2))
            s, b = rpc("rpc_admin_save_mail_server", admin, p={**base, "host": "other.example.com"})
            check("M8: a new server does not get the old password", not rpc("rpc_admin_mail_server", admin)[1]["has_password"])
        finally:
            sql(f"DELETE FROM private.mail_server; INSERT INTO private.mail_server SELECT * FROM json_populate_record(NULL::private.mail_server, '{keep}')")
finally:
    rpc("rpc_flow_restore", admin, p_id=maintenance, p_version=first_version)
    for k, v in saved.items():
        sql(f"UPDATE public.app_settings SET value='{v.replace(chr(39), chr(39) * 2)}' WHERE key='{k}'")
    ids = ",".join(f"'{u}'" for u in made) or "NULL"
    sql("INSERT INTO public.role_permissions VALUES ('PRODUCTION_SUPERVISOR','order_create') ON CONFLICT DO NOTHING; "
        "DELETE FROM public.role_permissions WHERE (role_code='PRODUCTION_SUPERVISOR' AND action IN ('order_assign','attendance_manage')); "
        "DELETE FROM public.employees WHERE code LIKE 'E2E-%'; "
        f"UPDATE public.request_flows SET status='trial' WHERE id='{flow_id}'; DELETE FROM public.report_mails WHERE user_id IN ({ids});")
    sql("BEGIN; SET LOCAL session_replication_role = replica; "
        f"CREATE TEMP TABLE w ON COMMIT DROP AS SELECT id FROM public.work_orders WHERE reported_by IN ({ids}); "
        f"CREATE TEMP TABLE q ON COMMIT DROP AS SELECT id FROM public.requests WHERE created_by IN ({ids}); "
        + "".join(f"DELETE FROM public.{t} WHERE work_order_id IN (SELECT id FROM w); " for t in ("work_order_commands", "work_order_events", "work_order_specialty_tracks", "work_order_attachments"))
        + "DELETE FROM public.flow_log WHERE run_id IN (SELECT id FROM public.flow_runs WHERE subject_id IN (SELECT id FROM w)); DELETE FROM public.flow_tasks WHERE run_id IN (SELECT id FROM public.flow_runs WHERE subject_id IN (SELECT id FROM w)); DELETE FROM public.flow_runs WHERE subject_id IN (SELECT id FROM w); "
        + "DELETE FROM public.work_orders WHERE id IN (SELECT id FROM w); DELETE FROM public.request_events WHERE request_id IN (SELECT id FROM q); DELETE FROM public.request_files WHERE request_id IN (SELECT id FROM q); DELETE FROM public.requests WHERE id IN (SELECT id FROM q); "
        + "".join(f"DELETE FROM public.{t} WHERE user_id IN ({ids}); " for t in ("workshop_members", "department_engineers", "report_recipients", "user_factory_access"))
        + f"DELETE FROM public.admin_audit_log WHERE target_user_id IN ({ids}); DELETE FROM public.user_profiles WHERE id IN ({ids}); COMMIT; DELETE FROM auth.users WHERE id IN ({ids}); "
        "DELETE FROM public.factory_roles WHERE code LIKE 'E2E\\_SHIFT%';")
    sql(f"UPDATE public.machines SET status='running' WHERE id='{machine}'")
raise SystemExit(h.finish())
