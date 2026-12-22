"""Dept-UX features: internal stops, monthly machine report, facility requests, multi-department users.

Usage (from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python factory/tests/e2e_dept_ux.py
"""
import uuid
from datetime import datetime, timedelta, timezone

from lib_http import ADMIN_EMAIL, ADMIN_PASSWORD, admin_create_user, check, finish, login, req, rpc, sql


def iso(dt):
    return dt.astimezone(timezone.utc).isoformat()


def main():
    admin = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("setup: admin signed in", bool(admin))
    if not admin:
        return finish()
    users, stops, requests_, units = [], [], [], []
    try:
        ps_id, ps_e, ps_p = admin_create_user(admin, "PRODUCTION_SUPERVISOR", "drawing")
        eng_id, eng_e, eng_p = admin_create_user(admin, "PRODUCTION_ENGINEER", "drawing")
        eng2_id, eng2_e, eng2_p = admin_create_user(admin, "PRODUCTION_ENGINEER", "screening")
        tech_id, tech_e, tech_p = admin_create_user(admin, "MAINTENANCE_TECH", None, "mechanical")
        users += [ps_id, eng_id, eng2_id, tech_id]
        # multi-department engineer: drawing + stranding
        sql(f"UPDATE public.user_profiles SET extra_departments = '{{stranding}}' WHERE id = '{eng_id}';")
        ps, eng, eng2, tech = login(ps_e, ps_p), login(eng_e, eng_p), login(eng2_e, eng2_p), login(tech_e, tech_p)

        draw_m = sql("SELECT id FROM public.machines WHERE department='drawing' ORDER BY code LIMIT 1;").strip()
        str_m = sql("SELECT id FROM public.machines WHERE department='stranding' ORDER BY code LIMIT 1;").strip()
        now = datetime.now(timezone.utc)
        start, end = now - timedelta(hours=3), now - timedelta(hours=1)

        # ---- internal stops ----
        cmd = str(uuid.uuid4())
        wo_before = sql(f"SELECT count(*) FROM public.work_orders WHERE machine_id='{draw_m}';")
        s1, id1 = rpc("rpc_log_internal_stop", ps, p_command_id=cmd, p_machine_id=draw_m, p_started_at=iso(start), p_ended_at=iso(end), p_category="internal", p_reason="wire break")
        check("IS1: supervisor logs internal stop on own department", s1 == 200 and id1, (s1, id1))
        s1b, id1b = rpc("rpc_log_internal_stop", ps, p_command_id=cmd, p_machine_id=draw_m, p_started_at=iso(start), p_ended_at=iso(end), p_category="internal", p_reason="wire break")
        check("IS2: same command_id is idempotent", s1b == 200 and id1b == id1, (s1b, id1b))
        stops.append(id1)
        s3, _ = rpc("rpc_log_internal_stop", ps, p_command_id=str(uuid.uuid4()), p_machine_id=str_m, p_started_at=iso(start), p_ended_at=iso(end), p_category="internal", p_reason="")
        check("IS3: supervisor blocked outside own department", s3 in (401, 403), s3)
        s4, _ = rpc("rpc_log_internal_stop", ps, p_command_id=str(uuid.uuid4()), p_machine_id=draw_m, p_started_at=iso(end), p_ended_at=iso(start), p_category="internal", p_reason="")
        check("IS4: end before start rejected", s4 >= 400, s4)
        s5, _ = rpc("rpc_log_internal_stop", ps, p_command_id=str(uuid.uuid4()), p_machine_id=draw_m, p_started_at=iso(start), p_ended_at=iso(now + timedelta(hours=2)), p_category="internal", p_reason="")
        check("IS5: future end rejected", s5 >= 400, s5)
        s6, _ = rpc("rpc_log_internal_stop", tech, p_command_id=str(uuid.uuid4()), p_machine_id=draw_m, p_started_at=iso(start), p_ended_at=iso(end), p_category="internal", p_reason="")
        check("IS6: maintenance technician cannot log", s6 in (401, 403), s6)
        s7, id7 = rpc("rpc_log_internal_stop", eng, p_command_id=str(uuid.uuid4()), p_machine_id=str_m, p_started_at=iso(start), p_ended_at=iso(end), p_category="mechanical", p_reason="x")
        check("IS7: multi-department engineer logs on extra department", s7 == 200, (s7, id7))
        if s7 == 200: stops.append(id7)

        _, rows_eng = req("GET", f"/rest/v1/machine_internal_stops?id=eq.{id1}&select=id", eng)
        _, rows_eng2 = req("GET", f"/rest/v1/machine_internal_stops?id=eq.{id1}&select=id", eng2)
        _, rows_tech = req("GET", f"/rest/v1/machine_internal_stops?id=eq.{id1}&select=id", tech)
        _, rows_ps = req("GET", f"/rest/v1/machine_internal_stops?id=eq.{id1}&select=id", ps)
        check("IS8: dept engineer + creator see it; other-dept engineer and technician do not",
              len(rows_eng) == 1 and len(rows_ps) == 1 and len(rows_eng2) == 0 and len(rows_tech) == 0,
              (rows_eng, rows_ps, rows_eng2, rows_tech))
        s9, _ = req("POST", "/rest/v1/machine_internal_stops", ps, body={"machine_id": draw_m, "started_at": iso(start), "ended_at": iso(end), "category": "internal"})
        check("IS9: no direct insert (RPC only)", s9 in (401, 403), s9)
        check("IS10: internal stop created no work order", wo_before == sql(f"SELECT count(*) FROM public.work_orders WHERE machine_id='{draw_m}';"))

        # ---- the engineer's report ----
        def events(token):
            code, rows = rpc("rpc_stop_events", token, p_from=iso(start - timedelta(hours=1)), p_to=iso(now + timedelta(hours=1)))
            return [r for r in rows if r["event_id"] == id1] if code == 200 else None
        mine = events(eng)
        check("SE1: engineer's report lists the internal stop, without a work order",
              mine and mine[0]["kind"] == "internal" and mine[0]["work_order_id"] is None and 1.9 <= float(mine[0]["hours"]) <= 2.1, mine)
        check("SE2: the report hides it from the technician and the other department", events(tech) == [] and events(eng2) == [], (events(tech), events(eng2)))

        # ---- monthly report ----
        s, rep = rpc("rpc_machine_month_report", eng)
        row = next((r for r in rep if r["machine_id"] == draw_m), None) if s == 200 else None
        # The machine may already have other internal stops this month (sample data).
        others = float(sql(f"SELECT COALESCE(SUM(EXTRACT(epoch FROM ended_at - GREATEST(started_at, date_trunc('month', now() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo')) / 3600), 0) FROM public.machine_internal_stops WHERE machine_id='{draw_m}' AND id <> '{id1}' AND ended_at > date_trunc('month', now() AT TIME ZONE 'Africa/Cairo') AT TIME ZONE 'Africa/Cairo'"))
        check("MR1: report returns machine with internal stop hours (~2h)", row is not None and 1.9 <= float(row["internal_stop_hours"]) - others <= 2.1 and row["internal_stop_count"] >= 1, (s, others, row))
        check("MR2: running hours = calendar - stops", row is not None and float(row["running_hours"]) <= float(row["calendar_hours"]) - 1.9, row)
        s, rep_d = rpc("rpc_machine_month_report", eng, p_department="stranding")
        check("MR3: department filter", s == 200 and rep_d and all(r["department"] == "stranding" for r in rep_d), (s, len(rep_d) if rep_d else rep_d))

        # Breakdown work orders count as stopped hours, and their overlap with an
        # internal stop (3h ago..1h ago) is subtracted only once.
        idle_m = sql(f"SELECT m.id FROM public.machines m WHERE m.department='drawing' AND m.id <> '{draw_m}'"
                     " AND NOT EXISTS (SELECT 1 FROM public.work_orders w WHERE w.machine_id = m.id AND w.type = 'breakdown')"
                     " AND NOT EXISTS (SELECT 1 FROM public.machine_internal_stops i WHERE i.machine_id = m.id) ORDER BY m.code LIMIT 1;").strip()
        old_status = sql(f"SELECT status FROM public.machines WHERE id='{idle_m}';").strip()
        wo_done, wo_open = str(uuid.uuid4()), str(uuid.uuid4())
        t4, t2 = iso(now - timedelta(hours=4)), iso(now - timedelta(hours=2))

        def add_breakdown(wo_id, status, created, completed):
            sql("INSERT INTO public.work_orders (id, title, machine_id, type, status, priority, breakdown_type, reported_by, created_at, completed_at) "
                f"VALUES ('{wo_id}', 'e2e month report', '{idle_m}', 'breakdown', '{status}', 'high', 'mechanical', '{ps_id}', '{created}', {completed});")

        def idle_row():
            _, rows = rpc("rpc_machine_month_report", eng)
            return next(r for r in rows if r["machine_id"] == idle_m)

        try:
            s_ov, id_ov = rpc("rpc_log_internal_stop", eng, p_command_id=str(uuid.uuid4()), p_machine_id=idle_m, p_started_at=iso(start), p_ended_at=iso(end), p_category="mechanical_electrical", p_reason="e2e overlap")
            if s_ov == 200: stops.append(id_ov)
            add_breakdown(wo_done, "completed", t4, f"'{t2}'")
            r = idle_row()
            check("MR4: finished breakdown counts until the repair ended (~2h)", 1.9 <= float(r["downtime_hours"]) <= 2.1 and r["breakdown_count"] == 1, r)
            check("MR5: overlapping stops are subtracted once (~3h in total)", 2.8 <= float(r["calendar_hours"]) - float(r["running_hours"]) <= 3.2, r)
            add_breakdown(wo_open, "open", t2, "NULL")
            r = idle_row()
            check("MR6: open breakdown counts until now (~4h)", 3.9 <= float(r["downtime_hours"]) <= 4.1 and r["breakdown_count"] == 2, r)
        finally:
            sql(f"DELETE FROM public.work_orders WHERE id IN ('{wo_done}', '{wo_open}');")
            sql(f"UPDATE public.machines SET status='{old_status}' WHERE id='{idle_m}';")

        # ---- facility requests ----
        s, u = req("POST", "/rest/v1/facility_units", admin, body={"kind": "forklift", "code": "E2E-" + uuid.uuid4().hex[:6], "name": "e2e"}, headers={"Prefer": "return=representation"})
        uid = u[0]["id"] if s == 201 else None
        check("FR1: admin creates unit", s == 201 and uid, (s, u))
        if uid: units.append(uid)
        s, _ = req("POST", "/rest/v1/facility_units", ps, body={"kind": "ac", "code": "X" + uuid.uuid4().hex[:5]})
        check("FR2: non-admin cannot create unit", s in (401, 403), s)
        c = str(uuid.uuid4())
        s, rid = rpc("rpc_create_facility_request", ps, p_command_id=c, p_kind="forklift", p_unit_id=uid, p_location_text="", p_description="brake", p_urgent=True)
        s2, rid2 = rpc("rpc_create_facility_request", ps, p_command_id=c, p_kind="forklift", p_unit_id=uid, p_location_text="", p_description="brake", p_urgent=True)
        check("FR3: create + idempotent", s == 200 and rid and rid == rid2, (s, rid, rid2))
        if rid: requests_.append(rid)
        s, _ = rpc("rpc_create_facility_request", ps, p_command_id=str(uuid.uuid4()), p_kind="crane", p_unit_id=None, p_location_text="", p_description="", p_urgent=False)
        check("FR4: bad kind rejected", s >= 400, s)
        s, _ = rpc("rpc_create_facility_request", ps, p_command_id=str(uuid.uuid4()), p_kind="ac", p_unit_id=uid, p_location_text="", p_description="", p_urgent=False)
        check("FR5: unit/kind mismatch rejected", s >= 400, s)
        _, own = req("GET", f"/rest/v1/facility_requests?id=eq.{rid}&select=id", ps)
        _, other = req("GET", f"/rest/v1/facility_requests?id=eq.{rid}&select=id", eng2)
        _, maint = req("GET", f"/rest/v1/facility_requests?id=eq.{rid}&select=id", tech)
        check("FR6: owner + maintenance see it, other production user does not", len(own) == 1 and len(maint) == 1 and len(other) == 0, (own, other, maint))
        s, _ = rpc("rpc_set_facility_request_status", ps, p_id=rid, p_status="done", p_note="")
        check("FR7: production user cannot change status", s in (401, 403), s)
        s, _ = rpc("rpc_set_facility_request_status", tech, p_id=rid, p_status="in_progress", p_note="")
        s2, _ = rpc("rpc_set_facility_request_status", tech, p_id=rid, p_status="done", p_note="fixed")
        st = sql(f"SELECT status || '/' || (closed_at IS NOT NULL) FROM public.facility_requests WHERE id='{rid}';")
        check("FR8: maintenance moves request to done", s in (200, 204) and s2 in (200, 204) and st == "done/true", (s, s2, st))
    finally:
        for i in requests_: sql(f"DELETE FROM public.facility_requests WHERE id='{i}';")
        for i in units: sql(f"DELETE FROM public.facility_units WHERE id='{i}';")
        for i in stops: sql(f"DELETE FROM public.machine_internal_stops WHERE id='{i}';")
        for i in users:
            sql(f"DELETE FROM auth.users WHERE id='{i}';")
    return finish()


if __name__ == "__main__":
    raise SystemExit(main())
