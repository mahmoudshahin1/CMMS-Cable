"""The store room book and the preventive plans.

Local stack only. Everything it makes is removed at the end.
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python3 factory/tests/e2e_store_and_plans.py
"""
import json
import uuid
from concurrent.futures import ThreadPoolExecutor

import lib_http as h
from lib_http import check, req, rpc, sql

admin = h.login(h.ADMIN_EMAIL, h.ADMIN_PASSWORD)
assert admin, "admin login failed"
made, orders = [], []
TAG = "E2E-" + uuid.uuid4().hex[:6].upper()
saved = sql("SELECT value FROM public.app_settings WHERE key='stock'")
machines = sql("SELECT string_agg(id, ',' ORDER BY code) FROM (SELECT id, code FROM public.machines WHERE department='drawing' ORDER BY code LIMIT 3) m").split(",")
machine = machines[0]


def user(role, dept=None, spec=None):
    uid, email, password = h.admin_create_user(admin, role, dept, spec)
    made.append(uid)
    sql(f"UPDATE public.user_profiles SET must_change_password=false WHERE id='{uid}'")
    return {"id": uid, "token": h.login(email, password)}


def stock(code):
    return float(sql(f"SELECT quantity_on_hand FROM public.spare_parts WHERE part_code='{code}'"))


def balanced(code):
    return sql(f"SELECT p.quantity_on_hand = coalesce(sum(m.quantity),0) FROM public.spare_parts p LEFT JOIN public.stock_movements m ON m.spare_part_id=p.id WHERE p.part_code='{code}' GROUP BY p.id") == "t"


def imp(rows, mode, dry=False, token=None):
    return rpc("rpc_stock_import", token or admin, p_rows=rows, p_quantity=mode, p_note="e2e", p_check=dry)


def order(kind="breakdown"):
    wid = str(uuid.uuid4())
    s, b = rpc("rpc_create_work_order", sup["token"], p_command_id=str(uuid.uuid4()), p_wo_id=wid, p_title="E2E store", p_description="", p_machine_id=machine,
               p_type=kind, p_priority="high", p_breakdown_type="mechanical", p_failure_categories=["mechanical"])
    assert s == 200, (s, b)
    orders.append(wid)
    act("rpc_assign_work_order", lead, wid, p_technician_id=tech["id"])
    act("rpc_start_work_order", tech, wid)
    return wid


def act(fn, who, wid, **p):
    v = int(sql(f"SELECT version FROM public.work_orders WHERE id='{wid}'"))
    return rpc(fn, who["token"], p_command_id=str(uuid.uuid4()), p_wo_id=wid, p_expected_version=v, **p)


def use(who, wid, part, n, cid=None, pid=None):
    return rpc("rpc_add_work_order_part", who["token"], p_command_id=cid or str(uuid.uuid4()), p_part_id=pid or str(uuid.uuid4()), p_wo_id=wid, p_part_code="", p_part_name="x", p_quantity=n, p_spare_part_id=part)


try:
    sup, lead, tech, other = user("PRODUCTION_SUPERVISOR", "drawing"), user("MAINTENANCE_SUPERVISOR"), user("MAINTENANCE_TECH", None, "mechanical"), user("MAINTENANCE_TECH", None, "mechanical")
    keeper = user("STOREKEEPER")
    A, B = TAG + "-A", TAG + "-B"

    # ---- the book ----
    rows = [{"code": A, "name": "Bearing", "quantity": 10, "reorder": 4, "cost": 100, "location": "A1"}, {"code": B, "name": "Belt", "quantity": 2, "reorder": 3}]
    s, b = imp(rows, "opening", dry=True)
    n = sql(f"SELECT count(*) FROM public.spare_parts WHERE part_code LIKE '{TAG}%'")
    check("S1: checking a file changes nothing and says what would happen", s == 200 and b["new"] == 2 and b["moved"] == 2 and b["bad"] == 0 and n == "0", (s, b, n))
    s, b = imp(rows, "opening", token=keeper["token"])
    check("S2: the store keeper loads the first stock", s == 200 and stock(A) == 10 and balanced(A) and balanced(B), (s, b))
    s, b = imp([{"code": A, "name": "Bearing 6205", "quantity": 99}], "opening")
    check("S3: loading the first stock again does not change a part that has a history", s == 200 and stock(A) == 10 and sql(f"SELECT name||location FROM public.spare_parts WHERE part_code='{A}'") == "Bearing 6205A1", (s, b))
    s, b = imp([{"code": A, "quantity": "abc"}, {"code": "", "name": "x"}, {"code": A.lower()}, {"code": TAG + "-NEW"}], "count", dry=True)
    errs = [r["errors"] for r in b["rows"]] if s == 200 else b
    check("S4: each bad row is named", s == 200 and errs == [["quantity"], ["code"], ["duplicate"], ["name"]], errs)
    s, b = imp([{"code": TAG + "-C", "name": "ok", "quantity": 1}, {"code": A, "quantity": "abc"}], "count")
    check("S5: one bad row and nothing goes in", s >= 400 and sql(f"SELECT count(*) FROM public.spare_parts WHERE part_code='{TAG}-C'") == "0", (s, b))
    pa, pb = (sql(f"SELECT id FROM public.spare_parts WHERE part_code='{c}'") for c in (A, B))
    s, b = req("PATCH", f"/rest/v1/spare_parts?id=eq.{pa}", admin, {"quantity_on_hand": 500})
    s2, b2 = req("PATCH", f"/rest/v1/stock_movements?spare_part_id=eq.{pa}", admin, {"quantity": 500})
    s3, b3 = req("DELETE", f"/rest/v1/spare_parts?id=eq.{pa}", admin)
    check("S6: nobody, not even the admin, types over a quantity, a line, or deletes a part", s >= 400 and s2 >= 400 and s3 >= 400 and stock(A) == 10, (s, b, s2, s3))
    s, b = rpc("rpc_stock_move", keeper["token"], p_part_id=pa, p_kind="receive", p_quantity=10, p_unit_cost=200, p_reference="INV-1")
    check("S7: a delivery adds up and the price becomes the average", s == 200 and stock(A) == 20 and sql(f"SELECT unit_cost FROM public.spare_parts WHERE id='{pa}'") == "150.00", (s, b))
    codes = [rpc("rpc_stock_move", tech["token"], p_part_id=pa, p_kind="receive", p_quantity=1)[0], imp(rows, "count", token=lead["token"])[0],
             rpc("rpc_stock_count", sup["token"], p_rows=[{"id": pa, "counted": 1}])[0], rpc("rpc_stock_overview", sup["token"])[0], rpc("rpc_stock_overview", None)[0]]
    check("S8: only the store keeper and the admin touch the stock", all(c >= 400 for c in codes), codes)
    s, b = rpc("rpc_stock_move", keeper["token"], p_part_id=pa, p_kind="scrap", p_quantity=1, p_reason="")
    s2, b2 = rpc("rpc_stock_move", keeper["token"], p_part_id=pa, p_kind="scrap", p_quantity=100, p_reason="broken")
    check("S9: scrapping needs a reason and cannot go under zero", s >= 400 and s2 >= 400 and "STOCK_NOT_ENOUGH: 20" in json.dumps(b2), (b, b2))

    # ---- parts on orders ----
    wid = order()
    cid, pid = str(uuid.uuid4()), str(uuid.uuid4())
    r = [use(tech, wid, pa, 3, cid, pid)[0], use(tech, wid, pa, 3, cid, pid)[0]]
    check("P1: a part used on an order leaves the shelf once, even when the phone sends it twice", r == [200, 200] and stock(A) == 17 and balanced(A), (r, stock(A)))
    line = sql(f"SELECT kind||quantity||(order_code IS NOT NULL) FROM public.stock_movements WHERE work_order_part_id='{pid}'")
    check("P2: the line says which order took it", line == "issue-3.00true", line)
    s0, _ = rpc("rpc_return_order_part", other["token"], p_order_part_id=pid, p_quantity=1)
    s, b = rpc("rpc_return_order_part", tech["token"], p_order_part_id=pid, p_quantity=1, p_note="not needed")
    s2, b2 = rpc("rpc_return_order_part", tech["token"], p_order_part_id=pid, p_quantity=3)
    check("P3: what was not used goes back, not more than was taken, and only by who took it", s0 >= 400 and s < 300 and s2 >= 400 and stock(A) == 18 and balanced(A), (s0, s, b, s2, b2))
    s, b = use(tech, wid, pb, 5)
    check("P4: using more than the book has is recorded and flagged", s == 200 and stock(B) == 0 and balanced(B) and float(b["stock_shortfall"]) == 3, (s, b))
    s, over = rpc("rpc_stock_overview", keeper["token"])
    row = next(x for x in over if x["code"] == B)
    check("P5: the page shows the shortage, that it ran low, and that the book is balanced", float(row["short"]) == 3 and row["low_since"] and all(x["balanced"] for x in over), row)
    s, b = rpc("rpc_stock_count", keeper["token"], p_rows=[{"id": pb, "counted": 4}, {"id": pa, "counted": 18}], p_note="shelf")
    s2, over = rpc("rpc_stock_overview", keeper["token"])
    row = next(x for x in over if x["code"] == B)
    check("P6: a count corrects the book and clears the flag", s == 200 and b == {"same": 1, "changed": 1} and stock(B) == 4 and balanced(B) and float(row["short"]) == 0 and row["low_since"] is None, (b, row))
    s, b = req("PATCH", "/rest/v1/app_settings?key=eq.stock", admin, {"value": '{"over_issue":"block"}'})
    s2, b2 = use(tech, wid, pb, 5)
    check("P7: with the strict rule the server refuses instead", s < 300 and s2 >= 400 and "STOCK_NOT_ENOUGH: 4" in json.dumps(b2) and stock(B) == 4, (s, s2, b2))
    with ThreadPoolExecutor(8) as pool:
        r = list(pool.map(lambda _: use(tech, wid, pb, 1)[0], range(8)))
    check("P8: eight people reaching for four parts get four", r.count(200) == 4 and stock(B) == 0 and balanced(B), r)
    s, b = rpc("rpc_admin_delete_order", admin, p_wo_id=wid, p_reason="e2e")
    check("P9: deleting an order puts its parts back", s < 300 and stock(A) == 20 and stock(B) == 6 and balanced(A) and balanced(B), (s, b, stock(A), stock(B)))

    # ---- the message when parts run low ----
    mail = lambda: sql("SELECT count(*) || ':' || coalesce(max(notice ->> 'lines'), '') FROM public.report_mails WHERE kind = 'notice' AND notice ->> 'heading' LIKE '%تخلص%'")
    old_host = sql("SELECT host FROM private.mail_server")
    old_told = sql("SELECT count(*) FROM public.spare_parts WHERE low_since IS NOT NULL AND (low_told_at IS NULL OR low_told_at < low_since) AND part_code NOT IN ('%s', '%s')" % (A, B))
    sql("UPDATE private.mail_server SET host = ''; DELETE FROM public.report_mails WHERE kind = 'notice' AND notice ->> 'heading' LIKE '%تخلص%'")
    sql(f"UPDATE public.spare_parts SET reorder_level = 1000, low_told_at = NULL WHERE part_code IN ('{A}', '{B}'); SELECT private.tell_low_stock()")
    quiet = mail()
    # Queued and rolled back at once, so nothing is really sent.
    first = sql("BEGIN; UPDATE private.mail_server SET host = 'mail.invalid'; INSERT INTO public.app_settings (key, value) VALUES ('admin_contact_email', 'a@b.example') ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value; "
                "SELECT private.tell_low_stock(); SELECT private.tell_low_stock(); "
                "SELECT count(*) || ':' || bool_and(notice ->> 'lines' LIKE '%" + A + "%' AND notice ->> 'lines' LIKE '%" + B + "%') FROM public.report_mails WHERE kind = 'notice' AND notice ->> 'heading' LIKE '%تخلص%'; ROLLBACK;").split()[-1]
    sql(f"UPDATE private.mail_server SET host = '{old_host}'; UPDATE public.spare_parts SET reorder_level = 2, low_told_at = NULL WHERE part_code IN ('{A}', '{B}')")
    check("P10: parts running low go to the admin in one message, once, and wait while no mail server is set", quiet == "0:" and first == "1:true", (quiet, first))

    # ---- plans ----
    today = sql("SELECT (now() AT TIME ZONE 'Africa/Cairo')::date")
    plan = {"name": TAG + " weekly", "department": "drawing", "machine_ids": machines[:2], "every_count": 1, "every_unit": "week", "starts_on": today, "lead_days": 2, "minutes": 30,
            "technician_id": tech["id"], "instructions": "Lock out first", "items": [{"label": "Motor temperature", "type": "numeric", "unit": "C", "min": 20, "max": 50}, {"label": "Belts", "type": "pass_fail"}],
            "parts": [{"id": pa, "quantity": 2}]}
    codes = [rpc("rpc_pm_save_plan", t["token"], p=plan)[0] for t in (tech, sup)] + [rpc("rpc_pm_board", None)[0], req("POST", "/rest/v1/pm_templates", admin, {"name_ar": "x", "name_en": "x", "department": "drawing", "frequency_days": 1})[0]]
    check("M1: only planners save plans, and only whole", all(c >= 400 for c in codes), codes)
    bad = [rpc("rpc_pm_save_plan", admin, p={**plan, **c})[0] for c in ({"name": ""}, {"every_count": None}, {"machine_ids": ["NOPE"]}, {"technician_id": sup["id"]}, {"items": [{"label": "t", "type": "numeric"}]})]
    check("M2: a plan with a hole in it is refused", all(c >= 400 for c in bad), bad)
    s, pid = rpc("rpc_pm_save_plan", lead["token"], p=plan)
    assert s == 200, (s, pid)
    sql("SELECT private.pm_run()")
    sql("SELECT private.pm_run()")
    got = sql(f"SELECT string_agg(machine_id||':'||status||':'||(assigned_to_technician_id='{tech['id']}'), ',' ORDER BY machine_id) FROM public.work_orders WHERE pm_template_id='{pid}'")
    check("M3: orders make themselves, one for each machine, already given to the technician", got == ",".join(f"{m}:assigned:true" for m in sorted(machines[:2])), got)
    s, board = rpc("rpc_pm_board", lead["token"])
    p = next(x for x in board["plans"] if x["id"] == pid)
    lines = [x for x in board["schedule"] if x["plan"] == pid]
    check("M4: the page has the plan, its parts with what is on the shelf, and the open orders", len(p["items"]) == 2 and float(p["parts"][0]["on_hand"]) == 20 and len(lines) == 2 and all(x["order_code"] for x in lines), (p["parts"], lines))
    wo = sql(f"SELECT id FROM public.work_orders WHERE pm_template_id='{pid}' AND machine_id='{machines[0]}'")
    s, b = act("rpc_start_work_order", tech, wo)
    for it, val in zip(p["items"], ({"p_numeric_value": 80, "p_comment": "hot"}, {"p_pass": True})):
        s, b = rpc("rpc_record_pm_reading", tech["token"], p_command_id=str(uuid.uuid4()), p_wo_id=wo, p_item_id=it["id"], **val)
        assert s == 200, (s, b)
    s, b = act("rpc_complete_work_order", tech, wo, p_root_cause="", p_actions_taken="checked")
    due = sql(f"SELECT next_due - '{today}'::date FROM public.pm_schedule WHERE template_id='{pid}' AND machine_id='{machines[0]}'")
    check("M5: when it is done the next date is a week from today", s == 200 and due == "7", (s, b, due))
    f = sql(f"SELECT count(*)||':'||max(w.status)||':'||max((position('80 C' IN w.description)>0)::int) FROM public.work_orders w JOIN public.work_order_events e ON e.work_order_id=w.id WHERE e.payload->>'source_order'='{wo}'")
    check("M6: a failed check opens one repair order that says what was found", f == "1:open:1", f)
    sql("SELECT private.pm_run()")
    n = sql(f"SELECT count(*) FROM public.work_orders WHERE pm_template_id='{pid}'")
    check("M7: nothing new until the next date is near", n == "2", n)
    sql(f"UPDATE public.pm_schedule SET next_due='{today}'::date + 2 WHERE template_id='{pid}'; SELECT private.pm_run()")
    n = sql(f"SELECT count(*) FROM public.work_orders WHERE pm_template_id='{pid}'")
    check("M8: the order comes two days early, and a machine whose last one is not done waits", n == "3", n)
    items = [{**p["items"][0], "max": 90}, {"label": "Oil level", "type": "pass_fail"}]
    s, b = rpc("rpc_pm_save_plan", lead["token"], p={**plan, "id": pid, "items": items})
    left = sql(f"SELECT count(*) FILTER (WHERE archived_at IS NULL)||':'||count(*) FROM public.pm_template_items WHERE template_id='{pid}'")
    reading = sql(f"SELECT max_value FROM public.pm_template_items i JOIN public.pm_readings r ON r.item_id=i.id WHERE r.work_order_id='{wo}' AND i.item_type='numeric'")
    check("M9: changing the checks leaves old readings as they were", s == 200 and left == "2:4" and reading == "50", (s, b, left, reading))
    s, b = rpc("rpc_pm_move", lead["token"], p_id=pid, p_machine_id=machines[1], p_date=sql(f"SELECT '{today}'::date + 5"), p_reason="")
    s2, b2 = rpc("rpc_pm_move", lead["token"], p_id=pid, p_machine_id=machines[1], p_date=sql(f"SELECT '{today}'::date + 5"), p_reason="line is busy")
    moved = sql(f"SELECT (due_at AT TIME ZONE 'Africa/Cairo')::date - '{today}'::date FROM public.work_orders WHERE pm_template_id='{pid}' AND machine_id='{machines[1]}'")
    check("M10: a date moves only with a reason, and the open order follows", s >= 400 and s2 < 300 and moved == "5", (s, s2, b2, moved))
    s, hid = rpc("rpc_pm_save_plan", lead["token"], p={**plan, "name": TAG + " hours", "machine_ids": [machines[2]], "every_count": None, "run_hours": 100, "items": [], "parts": [], "technician_id": None})
    sql("SELECT private.pm_run()")
    n0 = sql(f"SELECT count(*) FROM public.work_orders WHERE pm_template_id='{hid}'")
    sql(f"UPDATE public.pm_schedule SET hours_from = now() - interval '30 days' WHERE template_id='{hid}'; SELECT private.pm_run()")
    n1 = sql(f"SELECT count(*) FROM public.work_orders WHERE pm_template_id='{hid}'")
    check("M11: a plan by running hours waits for the hours", s == 200 and (n0, n1) == ("0", "1"), (s, hid, n0, n1))
    s, b = rpc("rpc_pm_set_plan", lead["token"], p_id=hid, p_active=False, p_archive=True)
    s2, board = rpc("rpc_pm_board", lead["token"])
    check("M12: a plan that is put away leaves the page, its orders stay", s < 300 and all(x["id"] != hid for x in board["plans"]) and sql(f"SELECT count(*) FROM public.work_orders WHERE pm_template_id='{hid}'") == "1", (s, b))
    s, one = rpc("rpc_pm_order_now", lead["token"], p_id=pid, p_machine_id=machines[1])
    check("M13: asking for it now gives the open order, not a second one", s == 200 and sql(f"SELECT count(*) FROM public.work_orders WHERE pm_template_id='{pid}' AND machine_id='{machines[1]}'") == "1", (s, one))
finally:
    sql("UPDATE public.app_settings SET value = $v$" + saved + "$v$ WHERE key='stock'")
    ids = ",".join(f"'{u}'" for u in made) or "NULL"
    sql(f"""BEGIN; SET LOCAL session_replication_role = replica;
      CREATE TEMP TABLE p ON COMMIT DROP AS SELECT id FROM public.pm_templates WHERE name_ar LIKE '{TAG}%';
      CREATE TEMP TABLE w ON COMMIT DROP AS SELECT id FROM public.work_orders WHERE reported_by IN ({ids}) OR pm_template_id IN (SELECT id FROM p) OR title LIKE '%{TAG}%';
      DELETE FROM public.pm_readings WHERE work_order_id IN (SELECT id FROM w);
      DELETE FROM public.work_order_parts WHERE work_order_id IN (SELECT id FROM w); DELETE FROM public.work_order_events WHERE work_order_id IN (SELECT id FROM w);
      DELETE FROM public.work_order_commands WHERE work_order_id IN (SELECT id FROM w); DELETE FROM public.work_order_specialty_tracks WHERE work_order_id IN (SELECT id FROM w);
      DELETE FROM public.work_orders WHERE id IN (SELECT id FROM w);
      DELETE FROM public.pm_schedule WHERE template_id IN (SELECT id FROM p); DELETE FROM public.pm_plan_parts WHERE template_id IN (SELECT id FROM p);
      DELETE FROM public.pm_template_items WHERE template_id IN (SELECT id FROM p); DELETE FROM public.pm_templates WHERE id IN (SELECT id FROM p);
      DELETE FROM public.stock_movements WHERE spare_part_id IN (SELECT id FROM public.spare_parts WHERE part_code LIKE '{TAG}%'); DELETE FROM public.spare_parts WHERE part_code LIKE '{TAG}%';
      DELETE FROM public.admin_audit_log WHERE actor_id IN ({ids}) OR target_user_id IN ({ids}) OR details->>'what' LIKE '{TAG}%';
      DELETE FROM public.user_factory_access WHERE user_id IN ({ids}); DELETE FROM public.user_profiles WHERE id IN ({ids}); COMMIT;
      DELETE FROM auth.users WHERE id IN ({ids}); UPDATE public.machines SET status='running' WHERE id IN ({",".join(repr(m) for m in machines)}) AND NOT EXISTS (SELECT 1 FROM public.work_orders o WHERE o.machine_id = machines.id AND o.type='breakdown' AND o.status NOT IN ('completed','verified','verifiedClosed'));""")
raise SystemExit(h.finish())
