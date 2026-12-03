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


def main():
    admin_token = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("admin sign in", bool(admin_token))
    if not admin_token:
        sys.exit(finish())

    test_full_lifecycle(admin_token)
    sys.exit(finish())


if __name__ == "__main__":
    main()
