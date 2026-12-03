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


def main():
    admin_token = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("admin sign in", bool(admin_token))
    if not admin_token:
        sys.exit(finish())

    test_full_lifecycle(admin_token)
    test_parts_stock_deduction(admin_token)
    sys.exit(finish())


if __name__ == "__main__":
    main()
