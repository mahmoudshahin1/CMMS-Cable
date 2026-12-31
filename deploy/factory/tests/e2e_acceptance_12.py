"""Milestone J: 12 End-to-End Acceptance Scenarios (Web + Mobile shared API/RPC path).

Usage (from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python factory/tests/e2e_acceptance_12.py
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
    make_old_both,
    req,
    rpc,
    sql,
)


def main():
    admin_token = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("setup: admin signed in", bool(admin_token))
    if not admin_token:
        return finish()

    created_wo_ids = []
    created_user_ids = []
    try:
        ps_id, ps_email, ps_pw = admin_create_user(admin_token, "PRODUCTION_SUPERVISOR", "drawing")
        ps_other_id, ps_other_email, ps_other_pw = admin_create_user(admin_token, "PRODUCTION_SUPERVISOR", "stranding")
        ms_mech_id, ms_mech_email, ms_mech_pw = admin_create_user(admin_token, "MAINTENANCE_SUPERVISOR", None, "mechanical")
        ms_elec_id, ms_elec_email, ms_elec_pw = admin_create_user(admin_token, "MAINTENANCE_SUPERVISOR", None, "electrical")
        eng_id, eng_email, eng_pw = admin_create_user(admin_token, "MAINTENANCE_ENGINEER", None, "both")
        op_id, op_email, op_pw = admin_create_user(admin_token, "OPERATOR", "drawing")
        created_user_ids.extend([ps_id, ps_other_id, ms_mech_id, ms_elec_id, eng_id, op_id])

        ps_tok = login(ps_email, ps_pw)
        ps_other_tok = login(ps_other_email, ps_other_pw)
        ms_mech_tok = login(ms_mech_email, ms_mech_pw)
        ms_elec_tok = login(ms_elec_email, ms_elec_pw)
        eng_tok = login(eng_email, eng_pw)
        op_tok = login(op_email, op_pw)

        draw_m = sql("SELECT id FROM public.machines WHERE department = 'drawing' LIMIT 1;").strip()

        # 1. Web create -> appears on mobile REST data path
        wo_m = str(uuid.uuid4())
        created_wo_ids.append(wo_m)
        s_cr, _ = rpc("rpc_create_work_order", ps_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_m, p_title="Accept Mech", p_description="Mech", p_machine_id=draw_m, p_type="breakdown", p_priority="high", p_breakdown_type="mechanical")
        s_mob, mob_rows = req("GET", f"/rest/v1/work_orders?id=eq.{wo_m}&select=*,work_order_parts(*),work_order_events(*)", ms_mech_tok)
        check("S1: web create appears on mobile REST path", s_cr == 200 and s_mob == 200 and len(mob_rows) == 1, (s_cr, s_mob, mob_rows))

        # 2. Mechanical routing
        _, tr_m = req("GET", f"/rest/v1/work_order_specialty_tracks?work_order_id=eq.{wo_m}&select=specialty", ms_mech_tok)
        s_e_block, _ = rpc("rpc_assign_specialty_track", ms_elec_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_m, p_specialty="mechanical", p_assignee_id=ms_elec_id)
        check("S2: mechanical routing + elec supervisor blocked", len(tr_m) == 1 and tr_m[0]["specialty"] == "mechanical" and s_e_block == 403, (tr_m, s_e_block))

        # 3. Electrical routing
        wo_e = str(uuid.uuid4())
        created_wo_ids.append(wo_e)
        s_ce, _ = rpc("rpc_create_work_order", ps_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_e, p_title="Accept Elec", p_description="Elec", p_machine_id=draw_m, p_type="breakdown", p_priority="medium", p_breakdown_type="electrical")
        _, tr_e = req("GET", f"/rest/v1/work_order_specialty_tracks?work_order_id=eq.{wo_e}&select=specialty", ms_elec_tok)
        s_m_block, _ = rpc("rpc_assign_specialty_track", ms_mech_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_e, p_specialty="electrical", p_assignee_id=ms_mech_id)
        check("S3: electrical routing + mech supervisor blocked", s_ce == 200 and len(tr_e) == 1 and tr_e[0]["specialty"] == "electrical" and s_m_block == 403, (s_ce, tr_e, s_m_block))

        # 4. An older two-trade order: 1 WO with 2 independent tracks
        wo_b = str(uuid.uuid4())
        created_wo_ids.append(wo_b)
        s_cb, _ = rpc("rpc_create_work_order", ps_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_title="Accept Combined", p_description="Both", p_machine_id=draw_m, p_type="breakdown", p_priority="critical", p_breakdown_type="mechanical_electrical")
        make_old_both(wo_b)
        _, tr_b = req("GET", f"/rest/v1/work_order_specialty_tracks?work_order_id=eq.{wo_b}&select=specialty,status", eng_tok)
        specs = sorted(r["specialty"] for r in tr_b)
        check("S4: an older two-trade order has 2 tracks on 1 WO", s_cb == 200 and specs == ["electrical", "mechanical"], (s_cb, tr_b))

        # 5. Assign + start + complete mechanical track with duration
        s_a1, _ = rpc("rpc_assign_specialty_track", ms_mech_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_specialty="mechanical", p_assignee_id=ms_mech_id)
        s_st1, _ = rpc("rpc_start_specialty_track", ms_mech_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_specialty="mechanical")
        s_cm1, d_cm1 = rpc("rpc_complete_specialty_track", ms_mech_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_specialty="mechanical", p_root_cause="Shaft", p_actions_taken="Aligned", p_failure_code="MECH-BRG", p_duration_minutes=45, p_notes="Mech done")
        check("S5: mech track assign/start/complete + duration", all(s == 200 for s in (s_a1, s_st1, s_cm1)) and d_cm1.get("track", {}).get("duration_minutes") == 45, (s_a1, s_st1, s_cm1, d_cm1))

        # 6. Completing 1 track keeps WO inProgress (never auto-closes)
        check("S6: completing 1st track leaves WO inProgress", d_cm1.get("remaining_tracks") == 1 and d_cm1.get("work_order_status") == "inProgress", d_cm1)

        # 7. Close rejected while electrical track incomplete
        ver_b = int(sql(f"SELECT version FROM public.work_orders WHERE id = '{wo_b}';").strip())
        s_early_cl, _ = rpc("rpc_close_work_order", ps_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_expected_version=ver_b, p_comments="too early")
        check("S7: close rejected while electrical track incomplete", s_early_cl == 400, s_early_cl)

        # 8. Engineer works electrical track -> WO moves to completed
        s_a2, _ = rpc("rpc_assign_specialty_track", eng_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_specialty="electrical", p_assignee_id=eng_id)
        s_st2, _ = rpc("rpc_start_specialty_track", eng_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_specialty="electrical")
        s_cm2, d_cm2 = rpc("rpc_complete_specialty_track", eng_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_specialty="electrical", p_root_cause="Relay", p_actions_taken="Replaced", p_failure_code="ELEC-MOTOR", p_duration_minutes=25, p_notes="Elec done")
        check("S8: final track complete moves WO to completed", all(s == 200 for s in (s_a2, s_st2, s_cm2)) and d_cm2.get("work_order_status") == "completed", d_cm2)

        # 9. Production supervisor confirms test run -> verified
        ver_b2 = int(sql(f"SELECT version FROM public.work_orders WHERE id = '{wo_b}';").strip())
        s_tr, w_tr = rpc("rpc_confirm_test_run", ps_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_expected_version=ver_b2, p_outcome="fixed")
        check("S9: production supervisor confirms test run -> verified", s_tr == 200 and w_tr.get("status") == "verified", (s_tr, w_tr))

        # 10. Production supervisor final close -> verifiedClosed + full audit trail
        s_cl, w_cl = rpc("rpc_close_work_order", ps_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_expected_version=w_tr["version"], p_comments="All verified")
        ev_cnt = int(sql(f"SELECT count(*) FROM public.work_order_events WHERE work_order_id = '{wo_b}';").strip())
        check("S10: final close -> verifiedClosed with full audit trail", s_cl == 200 and w_cl.get("status") == "verifiedClosed" and ev_cnt >= 9, (s_cl, w_cl, ev_cnt))

        # 11. Unauthorized actions denied
        s_op_cl, _ = rpc("rpc_close_work_order", op_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_expected_version=w_cl["version"], p_comments="x")
        s_oth_cr, _ = rpc("rpc_create_work_order", ps_other_tok, p_command_id=str(uuid.uuid4()), p_wo_id=str(uuid.uuid4()), p_title="Bad", p_description="x", p_machine_id=draw_m, p_type="breakdown", p_priority="low", p_breakdown_type="mechanical")
        s_ms_cl, _ = rpc("rpc_close_work_order", ms_mech_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_b, p_expected_version=w_cl["version"], p_comments="x")
        s_bad_bt, _ = rpc("rpc_create_work_order", ps_tok, p_command_id=str(uuid.uuid4()), p_wo_id=str(uuid.uuid4()), p_title="BadBT", p_description="x", p_machine_id=draw_m, p_type="breakdown", p_priority="low", p_breakdown_type="hydraulic")
        check("S11: unauthorized actions & invalid breakdown_type denied", all(s in (400, 403) for s in (s_op_cl, s_oth_cr, s_ms_cl, s_bad_bt)), (s_op_cl, s_oth_cr, s_ms_cl, s_bad_bt))

        # 12. Forced password change blocks RPCs until cleared after GoTrue password update
        mcp_id, mcp_email, mcp_pw = admin_create_user(admin_token, "OPERATOR", "drawing")
        created_user_ids.append(mcp_id)
        sql(f"UPDATE public.user_profiles SET must_change_password = TRUE WHERE id = '{mcp_id}';")
        mcp_tok = login(mcp_email, mcp_pw)
        s_blk, _ = rpc("rpc_create_work_order", mcp_tok, p_command_id=str(uuid.uuid4()), p_wo_id=str(uuid.uuid4()), p_title="Blocked", p_description="x", p_machine_id=draw_m, p_type="breakdown", p_priority="low", p_breakdown_type="mechanical")
        upd_status, _ = req("PUT", "/auth/v1/user", mcp_tok, {"password": "NewStrong#2026pw"})
        s_clr, _ = rpc("rpc_clear_must_change_password", mcp_tok)
        wo_after = str(uuid.uuid4())
        created_wo_ids.append(wo_after)
        s_ok, _ = rpc("rpc_create_work_order", mcp_tok, p_command_id=str(uuid.uuid4()), p_wo_id=wo_after, p_title="AfterPW", p_description="ok", p_machine_id=draw_m, p_type="breakdown", p_priority="low", p_breakdown_type="mechanical")
        check("S12: must_change_password blocks until GoTrue update + clear RPC", s_blk == 403 and upd_status == 200 and s_clr == 200 and s_ok == 200, (s_blk, upd_status, s_clr, s_ok))
    finally:
        if created_wo_ids:
            wo_list = ",".join(f"'{wid}'" for wid in created_wo_ids)
            sql(
                f"BEGIN; "
                f"ALTER TABLE public.work_order_commands DISABLE TRIGGER trg_wo_commands_immutable; "
                f"ALTER TABLE public.work_order_events DISABLE TRIGGER trg_wo_events_immutable; "
                f"ALTER TABLE public.work_order_parts DISABLE TRIGGER trg_wo_parts_immutable; "
                f"DELETE FROM public.work_order_specialty_tracks WHERE work_order_id IN ({wo_list}); "
                f"DELETE FROM public.work_order_parts WHERE work_order_id IN ({wo_list}); "
                f"DELETE FROM public.work_order_commands WHERE work_order_id IN ({wo_list}); "
                f"DELETE FROM public.work_order_events WHERE work_order_id IN ({wo_list}); "
                f"DELETE FROM public.work_orders WHERE id IN ({wo_list}); "
                f"ALTER TABLE public.work_order_parts ENABLE TRIGGER trg_wo_parts_immutable; "
                f"ALTER TABLE public.work_order_commands ENABLE TRIGGER trg_wo_commands_immutable; "
                f"ALTER TABLE public.work_order_events ENABLE TRIGGER trg_wo_events_immutable; "
                f"COMMIT;"
            )
        if created_user_ids:
            u_list = ",".join(f"'{uid}'" for uid in created_user_ids)
            sql(
                f"BEGIN; "
                f"ALTER TABLE public.admin_audit_log DISABLE TRIGGER trg_admin_audit_immutable; "
                f"DELETE FROM public.admin_audit_log WHERE target_user_id IN ({u_list}); "
                f"DELETE FROM public.user_profiles WHERE id IN ({u_list}); "
                f"DELETE FROM auth.users WHERE id IN ({u_list}); "
                f"ALTER TABLE public.admin_audit_log ENABLE TRIGGER trg_admin_audit_immutable; "
                f"COMMIT;"
            )

    return finish()


if __name__ == "__main__":
    sys.exit(main())
