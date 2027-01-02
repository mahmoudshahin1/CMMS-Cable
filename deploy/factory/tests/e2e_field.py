"""Waiting reasons, a machine running in part, helpers, busy technicians, and the shift.

Needs a throwaway system: it leaves its accounts and orders behind, because the logs may not be cleaned.
  CMMS_THROWAWAY=1 CMMS_API_BASE=... CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python3 factory/tests/e2e_field.py
"""
import uuid

import lib_http as h
from lib_http import check, req, rpc, sql

h.throwaway_only()
admin = h.login(h.ADMIN_EMAIL, h.ADMIN_PASSWORD)
assert admin, "admin login failed"
ACTIVE = "('open','assigned','inProgress','pendingParts')"
machine = sql(f"SELECT id FROM public.machines m WHERE department='drawing' AND status='running' AND NOT is_trial AND NOT EXISTS (SELECT 1 FROM public.work_orders w WHERE w.machine_id=m.id AND w.status IN {ACTIVE}) ORDER BY id DESC LIMIT 1")


def user(role, dept=None, spec=None):
    uid, email, password = h.admin_create_user(admin, role, dept, spec)
    sql(f"UPDATE public.user_profiles SET must_change_password=false WHERE id='{uid}'")
    sql(f"INSERT INTO public.user_factory_access(user_id,factory_code) VALUES ('{uid}','power') ON CONFLICT DO NOTHING")
    return {"id": uid, "email": email, "token": h.login(email, password)}


def cmd(name, who, wid, **p):
    v = sql(f"SELECT version FROM public.work_orders WHERE id='{wid}'")
    return rpc(name, who["token"], p_command_id=str(uuid.uuid4()), p_wo_id=wid, p_expected_version=int(v), **p)


def run(who, wid, percent, note=None):
    return rpc("rpc_set_running", who["token"], p_command_id=str(uuid.uuid4()), p_wo_id=wid, p_percent=percent, p_note=note)


def order(kind="mechanical"):
    wid = str(uuid.uuid4())
    s, b = rpc("rpc_create_work_order", ps["token"], p_command_id=str(uuid.uuid4()), p_wo_id=wid, p_title="E2E field", p_description="", p_machine_id=machine,
               p_type="breakdown", p_priority="high", p_breakdown_type=kind)
    assert s == 200, b
    return wid


def back(wid, minutes):
    """As if everything so far had happened this much earlier."""
    m = f"-interval '{minutes} minutes'"
    sql(f"UPDATE public.work_orders SET created_at=created_at{m}, down_since=down_since{m}, partial_since=partial_since{m}, hold_since=hold_since{m} WHERE id='{wid}'; "
        f"UPDATE public.work_order_past_stops SET started_at=started_at{m}, ended_at=ended_at{m} WHERE work_order_id='{wid}'; "
        f"UPDATE public.work_order_holds SET started_at=started_at{m} WHERE work_order_id='{wid}';")


def hours(wid):
    _, rows = rpc("rpc_stop_events", admin, p_from="2020-01-01T00:00:00Z", p_to="2099-01-01T00:00:00Z")
    return round(sum(float(r["hours"]) for r in rows if r["work_order_id"] == wid), 1)


def state():
    return sql(f"SELECT status FROM public.machines WHERE id='{machine}'")


def field(wid, c):
    return sql(f"SELECT {c} FROM public.work_orders WHERE id='{wid}'")


ps, lead = user("PRODUCTION_SUPERVISOR", "drawing"), user("MAINTENANCE_SUPERVISOR")
tech, welder, stranger = user("MAINTENANCE_TECH", None, "mechanical"), user("MAINTENANCE_TECH", None, "welding"), user("MAINTENANCE_TECH", None, "electrical")
foreign = user("PRODUCTION_SUPERVISOR", "stranding")

w = order()
cmd("rpc_assign_work_order", lead, w, p_technician_id=tech["id"])
cmd("rpc_start_work_order", tech, w)
# ---- waiting
due = field(w, "due_at")
s, b = cmd("rpc_set_pending_parts", tech, w, p_note="", p_reason="nonsense")
check("an unknown waiting reason is refused", s == 400, (s, b))
s, b = cmd("rpc_set_pending_parts", tech, w, p_note="")
check("an old phone without a reason must still write a note", s == 400 and "note_required" in str(b), (s, b))
s, b = cmd("rpc_set_pending_parts", lead, w, p_note="الخامة ناقصة عند الورشة", p_reason="material")
check("a lead can say why the order waits", s == 200 and b["hold_reason"] == "material" and b["status"] == "pendingParts", (s, b))
back(w, 120)
s, b = cmd("rpc_resume_work_order", tech, w)
gained = float(sql(f"SELECT round(extract(epoch FROM due_at-'{due}'::timestamptz)/60) FROM public.work_orders WHERE id='{w}'"))
left = sql(f"SELECT count(*) FROM public.work_order_holds WHERE work_order_id='{w}' AND ended_at IS NULL")
check("waiting outside maintenance moves the due date and ends", s == 200 and b["hold_reason"] is None and 119 <= gained <= 122 and left == "0", (s, gained, left))
cmd("rpc_set_pending_parts", tech, w, p_note="الفني على شغلانة تانية", p_reason="technician_busy")
due = field(w, "due_at")
back(w, 60)
cmd("rpc_resume_work_order", tech, w)
check("waiting for a busy technician does not", field(w, "due_at") == due, None)

# ---- running in part. So far the machine was stopped for 3 hours.
s, b = run(foreign, w, 50)
check("another department cannot say how the machine runs", s == 403 and field(w, "running_percent") == "", (s, b))
check("a full or empty percentage is refused", run(tech, w, 100)[0] == 400 and run(tech, w, 0)[0] == 400, None)
s, b = run(ps, w, 50, "شغالة على نص السرعة")
check("it runs at half: the order stays open and the machine shows it", s == 200 and b["status"] == "inProgress" and state() == "partial" and hours(w) == 3.0, (s, b, state(), hours(w)))
back(w, 60)
check("the hours of running in part are not a stop", hours(w) == 3.0, hours(w))
w2 = order("electrical")
check("a second full breakdown stops the machine", state() == "downtimeMaintenance", state())
run(tech, w, 70)
check("and a new percentage on the first does not hide it", state() == "downtimeMaintenance", state())
cmd("rpc_assign_work_order", lead, w2, p_technician_id=stranger["id"])
cmd("rpc_start_work_order", stranger, w2)
s, b = cmd("rpc_complete_work_order", stranger, w2, p_root_cause="كونتاكتور", p_actions_taken="")
check("when the second is finished the machine is back in part, not running", s == 200 and state() == "partial", (s, b, state()))
s, b = run(tech, w, None)
back(w, 60)
check("it stopped again: a new stop starts", s == 200 and state() == "underRepair" and hours(w) == 4.0, (s, state(), hours(w)))
run(tech, w, 80)
back(w, 60)
s, b = cmd("rpc_complete_work_order", tech, w, p_root_cause="رولمان بلي", p_actions_taken="")
check("finished from a partial run: only the real stop counts", s == 200 and 238 <= b["downtime_minutes"] <= 242 and hours(w) == 4.0 and state() == "running", (s, b, hours(w), state()))
s, b = cmd("rpc_reject_completion", lead, w, p_reason="رجع تاني")
check("sent back: stopped, and nothing is counted twice", s == 200 and field(w, "running_percent") == "" and hours(w) == 4.0, (s, b, hours(w)))

# ---- helpers and who is busy
w3 = order()
cmd("rpc_assign_work_order", lead, w3, p_technician_id=tech["id"])
cmd("rpc_start_work_order", tech, w3)
sees = lambda who: len(req("GET", f"/rest/v1/work_orders?id=eq.{w3}&select=id", who["token"])[1])
before = sees(welder)
s, b = rpc("rpc_set_order_helpers", tech["token"], p_wo_id=w3, p_users=[welder["id"]])
check("only a lead adds a second technician", s == 403, (s, b))
s, b = rpc("rpc_set_order_helpers", lead["token"], p_wo_id=w3, p_users=[welder["id"], tech["id"]])
n = sql(f"SELECT count(*) FROM public.work_order_helpers WHERE work_order_id='{w3}'")
check("a helper sees the order, others do not", s in (200, 204) and before == 0 and sees(welder) == 1 and sees(stranger) == 0 and n == "1", (s, b, before, sees(welder), n))
s, b = rpc("rpc_set_order_helpers", lead["token"], p_wo_id=w3, p_users=[ps["id"]])
check("someone who does not repair cannot be added", s == 400, (s, b))
s, rows = rpc("rpc_technicians_load", lead["token"])
by = {r["id"]: r for r in rows}
check("who is busy, on what", s == 200 and by[welder["id"]]["working_on"] == field(w3, "code") and by[stranger["id"]]["orders"] == 0 and by[welder["id"]]["specialty"] == "welding", (by.get(welder["id"]), by.get(stranger["id"])))
check("a technician does not get the list", rpc("rpc_technicians_load", tech["token"])[1] == [], None)
s, _ = rpc("rpc_set_order_kind", lead["token"], p_wo_id=w3, p_kind="welding")
s2, _ = rpc("rpc_set_order_kind", ps["token"], p_wo_id=w3, p_kind="other")
check("the kind of work is maintenance's word", s in (200, 204) and s2 == 403 and field(w3, "work_kind") == "welding", (s, s2))

# ---- the shift
s, b = cmd("rpc_set_pending_parts", tech, w3, p_note="", p_reason="purchase")
s, day = rpc("rpc_shift_summary", lead["token"], p_factory="power")
crew = {"day": day["day"], "shift": day["shift"], "factory_code": "power", "technicians": 3, "saved_by": lead["id"]}
up = {"Prefer": "resolution=merge-duplicates,return=minimal"}
s1, b1 = req("POST", "/rest/v1/shift_crew", lead["token"], crew, up)
s2, _ = req("POST", "/rest/v1/shift_crew", tech["token"], {**crew, "technicians": 9, "saved_by": tech["id"]}, up)
s3, b3 = req("POST", "/rest/v1/shift_notes", tech["token"], {"factory_code": "power", "body": "ملاحظة E2E", "work_order_id": w3, "day": "2020-01-01", "shift": "x"})
s4, _ = req("POST", "/rest/v1/shift_notes", ps["token"], {"factory_code": "telecom", "body": "E2E", "day": "2020-01-01", "shift": "x"})
s, day = rpc("rpc_shift_summary", lead["token"], p_factory="power")
check("the lead writes the crew; nobody else", s1 in (200, 201) and s2 in (401, 403) and day["crew"] == 3, (s1, b1, s2, day["crew"]))
note = sql(f"SELECT day||' '||shift FROM public.shift_notes WHERE work_order_id='{w3}'")
check("a shift note is stamped by the server and stays in its factory", s3 == 201 and s4 in (401, 403) and note == f"{day['day']} {day['shift']}", (s3, b3, s4, note))
mine = [x for x in day["waiting"] if x["id"] == w3]
check("the summary shows what waits, why, and that it is not maintenance", len(mine) == 1 and mine[0]["reason"] == "purchase" and mine[0]["outside"] is True and day["opened"] >= 1 and day["back_in_part"] >= 1, (mine, day["opened"], day["back_in_part"]))
s, b = rpc("rpc_shift_summary", user("OPERATOR", "drawing")["token"])
check("an operator does not get it", s == 403, (s, b))
t = sql("SELECT to_char(lower(s) AT TIME ZONE 'Africa/Cairo','DD HH24:MI')||' '||to_char(upper(s) AT TIME ZONE 'Africa/Cairo','DD HH24:MI') FROM private.shift_span('2026-12-20','shift3') s")
check("the night shift ends the next morning and keeps its day", t == "20 23:00 21 07:30" and sql("SELECT private.shift_day('2026-12-21 03:00+02')") == "2026-12-20", t)
raise SystemExit(h.finish())
