"""End-to-end workflow tests against the local self-hosted Supabase stack.

Usage (from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python factory/tests/e2e_workflow.py
"""
import sys
import uuid

from lib_http import (
    ADMIN_EMAIL,
    ADMIN_PASSWORD,
    admin_create_user,
    check,
    finish,
    login,
    req,
    rpc,
    sql,
)


def test_full_lifecycle(admin_token):
    op_id, op_email, op_pw = admin_create_user(admin_token, "OPERATOR", "drawing")
    tech_id, tech_email, tech_pw = admin_create_user(admin_token, "MAINTENANCE_TECH", None, "mechanical")
    ms_id, ms_email, ms_pw = admin_create_user(admin_token, "MAINTENANCE_SUPERVISOR", None)
    ps_id, ps_email, ps_pw = admin_create_user(admin_token, "PRODUCTION_SUPERVISOR", "drawing")

    op_token = login(op_email, op_pw)
    tech_token = login(tech_email, tech_pw)
    ms_token = login(ms_email, ms_pw)
    ps_token = login(ps_email, ps_pw)
    check("lifecycle: test users signed in", all([op_token, tech_token, ms_token, ps_token]))
    if not all([op_token, tech_token, ms_token, ps_token]):
        return

    s, machines = req("GET", "/rest/v1/machines?department=eq.drawing&select=id&limit=1", op_token)
    check("lifecycle: found drawing machine", s == 200 and isinstance(machines, list) and len(machines) == 1, (s, machines))
    if not (s == 200 and machines):
        return
    machine_id = machines[0]["id"]

    wo_id = str(uuid.uuid4())
    s, wo = rpc(
        "rpc_create_work_order",
        op_token,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_title="E2E breakdown test",
        p_description="Bearing noise on drawing machine",
        p_machine_id=machine_id,
        p_type="breakdown",
        p_priority="high",
    )
    check("lifecycle: operator creates breakdown WO", s == 200 and wo.get("status") == "open", (s, wo))
    if s != 200:
        return

    s, wo = rpc(
        "rpc_assign_work_order",
        ms_token,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_technician_id=tech_id,
    )
    check("lifecycle: supervisor assigns WO", s == 200 and wo.get("status") == "assigned", (s, wo))
    if s != 200:
        return

    s, wo = rpc(
        "rpc_start_work_order",
        tech_token,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
    )
    check("lifecycle: tech starts WO", s == 200 and wo.get("status") == "inProgress", (s, wo))
    if s != 200:
        return

    s, wo = rpc(
        "rpc_complete_work_order",
        tech_token,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_root_cause="Worn bearing",
        p_actions_taken="Replaced bearing and aligned shaft",
        p_repair_steps=[{"description": "x"}],
        p_repair_voice_url=None,
        p_failure_code="MECH-BRG",
        p_downtime_minutes=30,
    )
    check("lifecycle: tech completes WO with repair_steps", s == 200 and wo.get("status") == "completed", (s, wo))
    if s != 200:
        return

    s, wo = rpc(
        "rpc_confirm_test_run",
        op_token,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_outcome="fixed",
        p_comments="Running smoothly",
    )
    check("lifecycle: operator confirms test run (fixed)", s == 200 and wo.get("status") == "verified", (s, wo))
    if s != 200:
        return

    s, wo = rpc(
        "rpc_close_work_order",
        ps_token,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_comments="Approved",
    )
    check(
        "lifecycle: supervisor closes WO (verifiedClosed, repair_steps=1, checks=1)",
        s == 200
        and wo.get("status") == "verifiedClosed"
        and isinstance(wo.get("repair_steps"), list)
        and len(wo["repair_steps"]) == 1
        and isinstance(wo.get("checks"), list)
        and len(wo["checks"]) == 1,
        (s, wo),
    )


def test_parts_stock_deduction(admin_token):
    op_id, op_email, op_pw = admin_create_user(admin_token, "OPERATOR", "drawing")
    tech1_id, tech1_email, tech1_pw = admin_create_user(admin_token, "MAINTENANCE_TECH", None, "mechanical")
    tech2_id, tech2_email, tech2_pw = admin_create_user(admin_token, "MAINTENANCE_TECH", None, "electrical")
    ms_id, ms_email, ms_pw = admin_create_user(admin_token, "MAINTENANCE_SUPERVISOR", None)

    op_token = login(op_email, op_pw)
    tech1_token = login(tech1_email, tech1_pw)
    tech2_token = login(tech2_email, tech2_pw)
    ms_token = login(ms_email, ms_pw)

    s, machines = req("GET", "/rest/v1/machines?department=eq.drawing&select=id&limit=1", op_token)
    machine_id = machines[0]["id"]

    # Create WO -> assign tech1 -> start
    wo_id = str(uuid.uuid4())
    s, wo = rpc(
        "rpc_create_work_order",
        op_token,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_title="Parts deduction test WO",
        p_description="Testing spare parts deduction",
        p_machine_id=machine_id,
        p_type="breakdown",
        p_priority="high",
    )
    s, wo = rpc(
        "rpc_assign_work_order",
        ms_token,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_technician_id=tech1_id,
    )
    s, wo = rpc(
        "rpc_start_work_order",
        tech1_token,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
    )

    # Seed two isolated test spare parts via sql()
    code_a = f"E2E-P-{uuid.uuid4().hex[:6].upper()}"
    code_b = f"E2E-P-{uuid.uuid4().hex[:6].upper()}"
    part_a_id = sql(
        f"INSERT INTO public.spare_parts(part_code, name, unit, quantity_on_hand, reorder_level) "
        f"VALUES ('{code_a}', 'Test Bearing A', 'piece', 10, 2) RETURNING id;"
    )
    part_b_id = sql(
        f"INSERT INTO public.spare_parts(part_code, name, unit, quantity_on_hand, reorder_level) "
        f"VALUES ('{code_b}', 'Test Belt B', 'piece', 2, 1) RETURNING id;"
    )

    # 1. part_add_deducts_stock (10 - 3 = 7)
    cmd_1 = str(uuid.uuid4())
    s, res = rpc(
        "rpc_add_work_order_part",
        tech1_token,
        p_command_id=cmd_1,
        p_part_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_part_code="IGNORED",
        p_part_name="IGNORED",
        p_quantity=3,
        p_unit_cost=999,
        p_spare_part_id=part_a_id,
    )
    rem_a = float(sql(f"SELECT quantity_on_hand FROM public.spare_parts WHERE id = '{part_a_id}';"))
    check(
        "part_add_deducts_stock",
        s == 200
        and abs(rem_a - 7.0) < 0.001
        and res.get("part_code") == code_a
        and res.get("part_name") == "Test Bearing A"
        and float(res.get("stock_shortfall", -1)) == 0.0,
        (s, res, rem_a),
    )

    # 2. part_add_retry_same_command_no_double_deduct
    s_retry, _ = rpc(
        "rpc_add_work_order_part",
        tech1_token,
        p_command_id=cmd_1,
        p_part_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_part_code="IGNORED",
        p_part_name="IGNORED",
        p_quantity=3,
        p_unit_cost=999,
        p_spare_part_id=part_a_id,
    )
    rem_a_after = float(sql(f"SELECT quantity_on_hand FROM public.spare_parts WHERE id = '{part_a_id}';"))
    check(
        "part_add_retry_same_command_no_double_deduct",
        s_retry == 200 and abs(rem_a_after - 7.0) < 0.001,
        (s_retry, rem_a_after),
    )

    # 3. part_add_non_assignee_rejected_stock_unchanged
    s_unauth, d_unauth = rpc(
        "rpc_add_work_order_part",
        tech2_token,
        p_command_id=str(uuid.uuid4()),
        p_part_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_part_code=code_a,
        p_part_name="Test Bearing A",
        p_quantity=1,
        p_spare_part_id=part_a_id,
    )
    rem_a_unauth = float(sql(f"SELECT quantity_on_hand FROM public.spare_parts WHERE id = '{part_a_id}';"))
    check(
        "part_add_non_assignee_rejected_stock_unchanged",
        s_unauth in (401, 403) and abs(rem_a_unauth - 7.0) < 0.001,
        (s_unauth, d_unauth, rem_a_unauth),
    )

    # 4. part_add_over_stock_flags_shortfall (stock 2, add 5 -> stock 0, shortfall 3)
    s_over, res_over = rpc(
        "rpc_add_work_order_part",
        tech1_token,
        p_command_id=str(uuid.uuid4()),
        p_part_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_part_code=code_b,
        p_part_name="Test Belt B",
        p_quantity=5,
        p_spare_part_id=part_b_id,
    )
    rem_b = float(sql(f"SELECT quantity_on_hand FROM public.spare_parts WHERE id = '{part_b_id}';"))
    check(
        "part_add_over_stock_flags_shortfall",
        s_over == 200
        and abs(rem_b - 0.0) < 0.001
        and abs(float(res_over.get("stock_shortfall", -1)) - 3.0) < 0.001,
        (s_over, res_over, rem_b),
    )

    # 5. part_add_fractional_piece_rejected
    s_frac, d_frac = rpc(
        "rpc_add_work_order_part",
        tech1_token,
        p_command_id=str(uuid.uuid4()),
        p_part_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_part_code=code_a,
        p_part_name="Test Bearing A",
        p_quantity=2.5,
        p_spare_part_id=part_a_id,
    )
    check(
        "part_add_fractional_piece_rejected",
        s_frac == 400 and "invalid_quantity" in str(d_frac).lower(),
        (s_frac, d_frac),
    )

    # 6. part_add_zero_rejected
    s_zero, d_zero = rpc(
        "rpc_add_work_order_part",
        tech1_token,
        p_command_id=str(uuid.uuid4()),
        p_part_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_part_code=code_a,
        p_part_name="Test Bearing A",
        p_quantity=0,
        p_spare_part_id=part_a_id,
    )
    check("part_add_zero_rejected", s_zero == 400, (s_zero, d_zero))


def test_failure_codes_and_review(admin_token):
    op_id, op_email, op_pw = admin_create_user(admin_token, "OPERATOR", "drawing")
    tech_id, tech_email, tech_pw = admin_create_user(admin_token, "MAINTENANCE_TECH", None, "mechanical")
    ms_id, ms_email, ms_pw = admin_create_user(admin_token, "MAINTENANCE_SUPERVISOR", None)
    ps_id, ps_email, ps_pw = admin_create_user(admin_token, "PRODUCTION_SUPERVISOR", "drawing")

    op_t = login(op_email, op_pw)
    tech_t = login(tech_email, tech_pw)
    ms_t = login(ms_email, ms_pw)
    ps_t = login(ps_email, ps_pw)

    s, machines = req("GET", "/rest/v1/machines?department=eq.drawing&select=id,code&limit=1", op_t)
    machine_id = machines[0]["id"]

    # Create breakdown WO -> assign -> start
    wo_id = str(uuid.uuid4())
    s, wo = rpc(
        "rpc_create_work_order",
        op_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_title="Breakdown failure code test",
        p_description="Testing failure code + downtime + review rules",
        p_machine_id=machine_id,
        p_type="breakdown",
        p_priority="critical",
    )
    # Check v_assets_in_downtime includes this breakdown machine
    s_down, d_down = req("GET", f"/rest/v1/v_assets_in_downtime?id=eq.{machine_id}", ms_t)
    check(
        "assets_in_downtime_counts_breakdown_machine",
        s_down == 200 and isinstance(d_down, list) and len(d_down) == 1,
        (s_down, d_down),
    )

    s, wo = rpc(
        "rpc_assign_work_order",
        ms_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_technician_id=tech_id,
    )
    s, wo = rpc(
        "rpc_start_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
    )

    # 1. pending_parts_roundtrip (inProgress -> pendingParts -> inProgress)
    s_pp, wo_pp = rpc(
        "rpc_set_pending_parts",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_note="Waiting for 6205 bearing from store",
    )
    pp_ok = s_pp == 200 and wo_pp.get("status") == "pendingParts"
    if pp_ok:
        wo = wo_pp
        s_res, wo_res = rpc(
            "rpc_resume_work_order",
            ms_t,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo_id,
            p_expected_version=wo["version"],
        )
        res_ok = s_res == 200 and wo_res.get("status") == "inProgress"
        if res_ok:
            wo = wo_res
    else:
        s_res, wo_res, res_ok = None, None, False
    check("pending_parts_roundtrip", pp_ok and res_ok, {"pp": (s_pp, wo_pp), "resume": (s_res, wo_res)})

    # 2. complete_breakdown_without_cause_rejected (when the admin has turned that rule on)
    rule = (
        "UPDATE public.flow_versions v SET rules = v.rules || '{{\"require_root_cause\": {}}}' FROM public.flow_runs r "
        f"WHERE r.flow_id=v.flow_id AND r.version=v.number AND r.main AND r.subject_id='{wo_id}'"
    )
    sql(rule.format("true"))
    s_nofc, d_nofc = rpc(
        "rpc_complete_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_root_cause=" ",
        p_actions_taken="Replaced bearing",
    )
    sql(rule.format("false"))
    check(
        "complete_breakdown_without_cause_rejected",
        s_nofc == 400 and "root_cause_required" in str(d_nofc).lower(),
        (s_nofc, d_nofc),
    )

    # 3. complete_breakdown_negative_downtime_rejected
    s_nodt, d_nodt = rpc(
        "rpc_complete_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_root_cause="Worn bearing",
        p_actions_taken="Replaced bearing",
        p_failure_code="MECH-BRG",
        p_downtime_minutes=-1,
    )
    check(
        "complete_breakdown_negative_downtime_rejected",
        s_nodt == 400 and "invalid_downtime" in str(d_nodt).lower(),
        (s_nodt, d_nodt),
    )

    # The cause alone is enough
    s_ok, wo_done = rpc(
        "rpc_complete_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_root_cause="Worn bearing",
        p_actions_taken="",
    )
    check(
        "complete_breakdown_with_cause_only",
        s_ok == 200 and wo_done.get("status") == "completed" and wo_done.get("actions_taken") is None and wo_done.get("failure_code") is None,
        (s_ok, wo_done),
    )
    if s_ok == 200:
        wo = wo_done

    # 4. reject_completion_returns_to_in_progress
    s_rej, wo_rej = rpc(
        "rpc_reject_completion",
        ms_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_reason="Vibration still high, re-check alignment",
    )
    check(
        "reject_completion_returns_to_in_progress",
        s_rej == 200
        and wo_rej.get("status") == "inProgress"
        and wo_rej.get("review_note") == "Vibration still high, re-check alignment",
        (s_rej, wo_rej),
    )
    if s_rej == 200:
        wo = wo_rej
        # Complete again for close_by_assignee_rejected test
        s_ok2, wo_done2 = rpc(
            "rpc_complete_work_order",
            tech_t,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo_id,
            p_expected_version=wo["version"],
            p_root_cause="Misaligned coupling",
            p_actions_taken="Laser aligned coupling",
            p_failure_code="MECH-ALIGN",
            p_downtime_minutes=50,
        )
        if s_ok2 == 200:
            wo = wo_done2

    # 5. close_by_assignee_rejected: set ms_id as assignee on completed WO via sql(), then call rpc_close_work_order as ms
    sql(f"UPDATE public.work_orders SET assigned_to_technician_id = '{ms_id}' WHERE id = '{wo_id}';")
    s_self, d_self = rpc(
        "rpc_close_work_order",
        ms_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_comments="Trying to self-close",
    )
    check(
        "close_by_assignee_rejected",
        s_self in (401, 403) and "reviewer_must_differ" in str(d_self).lower(),
        (s_self, d_self),
    )
    # Restore assignee and let ps close
    sql(f"UPDATE public.work_orders SET assigned_to_technician_id = '{tech_id}' WHERE id = '{wo_id}';")

    # 6. complete_preventive_without_failure_code_ok
    pm_id = str(uuid.uuid4())
    s_pm, pm = rpc(
        "rpc_create_work_order",
        ms_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=pm_id,
        p_title="Weekly preventive check",
        p_description="Routine PM",
        p_machine_id=machine_id,
        p_type="preventive",
        p_priority="low",
    )
    s_pm, pm = rpc(
        "rpc_assign_work_order",
        ms_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=pm_id,
        p_expected_version=pm["version"],
        p_technician_id=tech_id,
    )
    s_pm, pm = rpc(
        "rpc_start_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=pm_id,
        p_expected_version=pm["version"],
    )
    s_pm_blank, d_pm_blank = rpc(
        "rpc_complete_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=pm_id,
        p_expected_version=pm["version"],
        p_root_cause=None,
        p_actions_taken="",
    )
    check(
        "complete_preventive_says_what_was_done",
        s_pm_blank == 400 and "actions_taken_required" in str(d_pm_blank).lower(),
        (s_pm_blank, d_pm_blank),
    )
    s_pm_done, pm_done = rpc(
        "rpc_complete_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=pm_id,
        p_expected_version=pm["version"],
        p_root_cause="Routine lubrication",
        p_actions_taken="Greased bearings",
        p_failure_code=None,
        p_downtime_minutes=None,
    )
    check(
        "complete_preventive_without_failure_code_ok",
        s_pm_done == 200 and pm_done.get("status") == "completed",
        (s_pm_done, pm_done),
    )


def test_work_order_due_dates(admin_token):
    from datetime import datetime, timezone, timedelta

    op_id, op_e, op_p = admin_create_user(admin_token, "OPERATOR", "drawing")
    ms_id, ms_e, ms_p = admin_create_user(admin_token, "MAINTENANCE_SUPERVISOR", "drawing")
    tech_id, tech_e, tech_p = admin_create_user(admin_token, "MAINTENANCE_TECH", "drawing")
    op_t = login(op_e, op_p)
    ms_t = login(ms_e, ms_p)
    _, machines = req("GET", "/rest/v1/machines?department=eq.drawing&select=id&limit=1", token=admin_token)
    machine_id = machines[0]["id"]

    wo_id = str(uuid.uuid4())
    s, wo = rpc(
        "rpc_create_work_order",
        op_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_machine_id=machine_id,
        p_title="Critical due_at test",
        p_description="Testing default critical +4h due_at",
        p_priority="critical",
        p_type="breakdown",
    )
    due_ok = False
    if s == 200 and isinstance(wo, dict) and wo.get("created_at") and wo.get("due_at"):
        c = datetime.fromisoformat(wo["created_at"].replace("Z", "+00:00"))
        d = datetime.fromisoformat(wo["due_at"].replace("Z", "+00:00"))
        due_ok = abs((d - c).total_seconds() - 4 * 3600) < 5
    check("due_at_critical_plus_4h", due_ok, (s, wo))

    custom_due = (datetime.now(timezone.utc) + timedelta(hours=12)).replace(microsecond=0).isoformat()
    s2, wo2 = rpc(
        "rpc_assign_work_order",
        ms_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"] if isinstance(wo, dict) and "version" in wo else 1,
        p_technician_id=tech_id,
        p_due_at=custom_due,
    )
    override_ok = False
    if s2 == 200 and isinstance(wo2, dict) and wo2.get("due_at"):
        d2 = datetime.fromisoformat(wo2["due_at"].replace("Z", "+00:00"))
        exp = datetime.fromisoformat(custom_due)
        override_ok = abs((d2 - exp).total_seconds()) < 2
    check("assign_with_p_due_at_overrides", override_ok, (s2, wo2))


def test_dashboard_and_reliability_views(admin_token):
    """Phase 8 (Task 8.1): v_dashboard_kpis, v_reliability_machine_90d,
    v_reliability_department_90d, v_repeat_failures (re-runnable)."""
    suffix = uuid.uuid4().hex[:8]
    test_machine_id = f"rel-test-{suffix}"
    test_machine_code = f"RT{suffix[:4].upper()}"
    reporter_id = sql("SELECT id FROM auth.users ORDER BY created_at LIMIT 1;").strip()

    sql(
        f"INSERT INTO public.machines (id, code, name, department, status) "
        f"VALUES ('{test_machine_id}', '{test_machine_code}', 'Reliability Fixture {suffix}', 'drawing', 'running');"
    )
    try:
        # 1. v_dashboard_kpis returns one row with all 5 fields
        s_kpi, kpis = req("GET", "/rest/v1/v_dashboard_kpis?select=*", token=admin_token)
        kpi_ok = (
            s_kpi == 200
            and isinstance(kpis, list)
            and len(kpis) == 1
            and all(
                k in kpis[0]
                for k in ("open_count", "overdue_count", "pm_this_week", "completed_this_month", "assets_in_downtime")
            )
        )
        check("v_dashboard_kpis_shape", kpi_ok, (s_kpi, kpis))

        # Insert 2 breakdown WOs with 30 min downtime each (=60 total) and 30 min repair duration
        wo1, wo2, wo3 = str(uuid.uuid4()), str(uuid.uuid4()), str(uuid.uuid4())
        sql(
            f"INSERT INTO public.work_orders "
            f"(id, machine_id, title, description, priority, type, status, reported_by, failure_code, downtime_minutes, started_at, completed_at, created_at, updated_at) VALUES "
            f"('{wo1}', '{test_machine_id}', 'Rel WO 1 {suffix}', 'fixture', 'high', 'breakdown', 'verifiedClosed', '{reporter_id}', 'MECH-BRG', 30, NOW() - INTERVAL '10 days', NOW() - INTERVAL '10 days' + INTERVAL '30 minutes', NOW() - INTERVAL '10 days', NOW()), "
            f"('{wo2}', '{test_machine_id}', 'Rel WO 2 {suffix}', 'fixture', 'high', 'breakdown', 'verifiedClosed', '{reporter_id}', 'MECH-BRG', 30, NOW() - INTERVAL '5 days', NOW() - INTERVAL '5 days' + INTERVAL '30 minutes', NOW() - INTERVAL '5 days', NOW());"
        )

        # 2. MTBF for 2 failures with 60 downtime min = (2160 - 1) / 2 = 1079.5; MTTR = 30.0
        s_rel, rel_rows = req(
            "GET",
            f"/rest/v1/v_reliability_machine_90d?machine_id=eq.{test_machine_id}&select=*",
            token=admin_token,
        )
        rel_ok = (
            s_rel == 200
            and isinstance(rel_rows, list)
            and len(rel_rows) == 1
            and int(rel_rows[0]["failures"]) == 2
            and float(rel_rows[0]["downtime_minutes"]) == 60.0
            and abs(float(rel_rows[0]["mtbf_hours"]) - 1079.5) < 0.05
            and abs(float(rel_rows[0]["mttr_minutes"]) - 30.0) < 0.05
        )
        check("v_reliability_machine_90d_mtbf_1079_5", rel_ok, (s_rel, rel_rows))

        # 3. With 2 x MECH-BRG -> NOT in v_repeat_failures
        s_rep2, rep2 = req(
            "GET",
            f"/rest/v1/v_repeat_failures?machine_id=eq.{test_machine_id}&select=*",
            token=admin_token,
        )
        check("v_repeat_failures_excludes_2_occurrences", s_rep2 == 200 and rep2 == [], (s_rep2, rep2))

        # 4. Add 3rd MECH-BRG within last 30 days -> appears in v_repeat_failures with occurrences = 3
        sql(
            f"INSERT INTO public.work_orders "
            f"(id, machine_id, title, description, priority, type, status, reported_by, failure_code, downtime_minutes, started_at, completed_at, created_at, updated_at) VALUES "
            f"('{wo3}', '{test_machine_id}', 'Rel WO 3 {suffix}', 'fixture', 'high', 'breakdown', 'completed', '{reporter_id}', 'MECH-BRG', 15, NOW() - INTERVAL '2 days', NOW() - INTERVAL '2 days' + INTERVAL '20 minutes', NOW() - INTERVAL '2 days', NOW());"
        )
        s_rep3, rep3 = req(
            "GET",
            f"/rest/v1/v_repeat_failures?machine_id=eq.{test_machine_id}&select=*",
            token=admin_token,
        )
        rep3_ok = (
            s_rep3 == 200
            and isinstance(rep3, list)
            and len(rep3) == 1
            and rep3[0].get("failure_code") == "MECH-BRG"
            and int(rep3[0].get("occurrences", 0)) == 3
        )
        check("v_repeat_failures_includes_3_occurrences", rep3_ok, (s_rep3, rep3))

        # 5. v_reliability_department_90d returns drawing row
        s_dept, dept_rows = req(
            "GET",
            "/rest/v1/v_reliability_department_90d?department=eq.drawing&select=*",
            token=admin_token,
        )
        dept_ok = (
            s_dept == 200
            and isinstance(dept_rows, list)
            and len(dept_rows) == 1
            and int(dept_rows[0].get("failures", 0)) >= 3
            and dept_rows[0].get("mtbf_hours") is not None
        )
        check("v_reliability_department_90d_drawing", dept_ok, (s_dept, dept_rows))
    finally:
        sql(f"DELETE FROM public.work_orders WHERE machine_id = '{test_machine_id}';")
        sql(f"DELETE FROM public.machines WHERE id = '{test_machine_id}';")


def main():
    admin_token = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("admin sign in", bool(admin_token))
    if not admin_token:
        sys.exit(finish())

    test_full_lifecycle(admin_token)
    test_parts_stock_deduction(admin_token)
    test_failure_codes_and_review(admin_token)
    test_work_order_due_dates(admin_token)
    test_dashboard_and_reliability_views(admin_token)
    sys.exit(finish())


if __name__ == "__main__":
    main()
