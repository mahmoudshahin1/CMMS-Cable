"""E2E tests for Milestone E & F: per-specialty tracks, routing, permissions, and combined close guard.

Usage (from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python factory/tests/e2e_specialty_tracks.py
"""
import sys
import uuid

from lib_http import ADMIN_EMAIL, ADMIN_PASSWORD, admin_create_user, check, finish, login, req, rpc, sql


def main():
    admin_token = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("setup: admin signed in", bool(admin_token))
    if not admin_token:
        return finish()

    created_wo_ids = []
    created_user_ids = []
    try:
        ps_id, ps_email, ps_pw = admin_create_user(admin_token, "PRODUCTION_SUPERVISOR", "drawing")
        mech_id, mech_email, mech_pw = admin_create_user(admin_token, "MAINTENANCE_SUPERVISOR", None, "mechanical")
        elec_id, elec_email, elec_pw = admin_create_user(admin_token, "MAINTENANCE_SUPERVISOR", None, "electrical")
        eng_id, eng_email, eng_pw = admin_create_user(admin_token, "MAINTENANCE_ENGINEER", None, "both")
        tech_id, tech_email, tech_pw = admin_create_user(admin_token, "MAINTENANCE_TECH", None, "mechanical")
        created_user_ids.extend([ps_id, mech_id, elec_id, eng_id, tech_id])

        ps_token = login(ps_email, ps_pw)
        mech_token = login(mech_email, mech_pw)
        elec_token = login(elec_email, elec_pw)
        eng_token = login(eng_email, eng_pw)
        tech_token = login(tech_email, tech_pw)
        check("setup: all 5 role users signed in", all([ps_token, mech_token, elec_token, eng_token, tech_token]))

        draw_m = sql("SELECT id FROM public.machines WHERE department = 'drawing' LIMIT 1;").strip()

        # 1. Mechanical breakdown creates 1 mechanical track
        wo_mech = str(uuid.uuid4())
        created_wo_ids.append(wo_mech)
        s1, _ = rpc("rpc_create_work_order", ps_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_mech, p_title="Mech only", p_description="Bearing", p_machine_id=draw_m, p_type="breakdown", p_priority="high", p_breakdown_type="mechanical")
        _, tr1 = req("GET", f"/rest/v1/work_order_specialty_tracks?work_order_id=eq.{wo_mech}&select=specialty,status", mech_token)
        check("routing: mechanical creates 1 mechanical track", s1 == 200 and len(tr1) == 1 and tr1[0]["specialty"] == "mechanical", (s1, tr1))

        # 2. Electrical breakdown creates 1 electrical track
        wo_elec = str(uuid.uuid4())
        created_wo_ids.append(wo_elec)
        s2, _ = rpc("rpc_create_work_order", ps_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_elec, p_title="Elec only", p_description="Relay", p_machine_id=draw_m, p_type="breakdown", p_priority="high", p_breakdown_type="electrical")
        _, tr2 = req("GET", f"/rest/v1/work_order_specialty_tracks?work_order_id=eq.{wo_elec}&select=specialty,status", elec_token)
        check("routing: electrical creates 1 electrical track", s2 == 200 and len(tr2) == 1 and tr2[0]["specialty"] == "electrical", (s2, tr2))

        # 3. Combined breakdown creates 2 tracks on ONE work order
        wo_both = str(uuid.uuid4())
        created_wo_ids.append(wo_both)
        s3, _ = rpc("rpc_create_work_order", ps_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_title="Combined fault", p_description="Motor + Gearbox", p_machine_id=draw_m, p_type="breakdown", p_priority="critical", p_breakdown_type="mechanical_electrical")
        _, tr3 = req("GET", f"/rest/v1/work_order_specialty_tracks?work_order_id=eq.{wo_both}&select=specialty,status&order=specialty", eng_token)
        check("routing: mechanical_electrical creates 2 tracks on 1 WO", s3 == 200 and [t["specialty"] for t in tr3] == ["electrical", "mechanical"], (s3, tr3))

        # 4. Negative specialty permission tests
        s_bad_a, _ = rpc("rpc_assign_specialty_track", elec_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_specialty="mechanical", p_assignee_id=tech_id)
        s_bad_b, _ = rpc("rpc_start_specialty_track", mech_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_specialty="electrical")
        s_bad_ps, _ = rpc("rpc_start_specialty_track", ps_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_specialty="mechanical")
        s_bad_tech, _ = rpc("rpc_assign_specialty_track", tech_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_specialty="mechanical", p_assignee_id=tech_id)
        check("permissions: cross-specialty supervisor, prod supervisor, and tech assign rejected (403)", all(x == 403 for x in [s_bad_a, s_bad_b, s_bad_ps, s_bad_tech]), (s_bad_a, s_bad_b, s_bad_ps, s_bad_tech))

        # 5. Mechanical supervisor assigns tech -> starts -> completes mechanical track
        s_asg, _ = rpc("rpc_assign_specialty_track", mech_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_specialty="mechanical", p_assignee_id=tech_id)
        s_st, _ = rpc("rpc_start_specialty_track", tech_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_specialty="mechanical")
        s_cm, d_cm = rpc("rpc_complete_specialty_track", mech_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_specialty="mechanical", p_root_cause="Worn coupling", p_actions_taken="Replaced coupling", p_failure_code="MECH-BRG", p_duration_minutes=35, p_notes="Mech OK")
        check("combined: mechanical complete leaves electrical pending and WO inProgress", s_asg == 200 and s_st == 200 and s_cm == 200 and d_cm.get("remaining_tracks") == 1 and d_cm.get("work_order_status") == "inProgress", (s_asg, s_st, s_cm, d_cm))

        # 6. Production supervisor CANNOT close while electrical track is still open
        wo_ver = int(sql(f"SELECT version FROM public.work_orders WHERE id = '{wo_both}';").strip())
        s_early_close, d_early_close = rpc("rpc_close_work_order", ps_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_expected_version=wo_ver, p_comments="Premature")
        check("guard: cannot close while electrical track incomplete (400)", s_early_close == 400 and "incomplete_specialty_tracks" in str(d_early_close), (s_early_close, d_early_close))

        # 7. Maintenance Engineer (both specialties) works electrical track -> completes -> parent WO becomes 'completed' (NOT closed)
        s_eng_st, _ = rpc("rpc_start_specialty_track", eng_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_specialty="electrical")
        s_eng_cm, d_eng_cm = rpc("rpc_complete_specialty_track", eng_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_specialty="electrical", p_root_cause="Tripped contactor", p_actions_taken="Replaced contactor", p_failure_code="ELEC-MOTOR", p_duration_minutes=20, p_notes="Elec OK")
        check("combined: completing final track moves WO to completed (never auto-closes)", s_eng_st == 200 and s_eng_cm == 200 and d_eng_cm.get("remaining_tracks") == 0 and d_eng_cm.get("work_order_status") == "completed", (s_eng_st, s_eng_cm, d_eng_cm))

        # 8. Production supervisor confirms test run -> verified -> closes -> verifiedClosed
        wo_ver2 = int(sql(f"SELECT version FROM public.work_orders WHERE id = '{wo_both}';").strip())
        s_tr, w_tr = rpc("rpc_confirm_test_run", ps_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_expected_version=wo_ver2, p_outcome="fixed")
        s_cl, w_cl = rpc("rpc_close_work_order", ps_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_both, p_expected_version=w_tr["version"], p_comments="Both tracks verified")
        evt_cnt = int(sql(f"SELECT count(*) FROM public.work_order_events WHERE work_order_id = '{wo_both}' AND event_type IN ('REPORTED','TRACK_ASSIGNED','TRACK_STARTED','TRACK_COMPLETED','TEST_RUN_PASSED','CLOSED');").strip())
        check("combined: production test-run + final close succeeds with full audit trail", s_tr == 200 and s_cl == 200 and w_cl.get("status") == "verifiedClosed" and evt_cnt == 8, (s_tr, s_cl, w_cl, evt_cnt))
    finally:
        if created_wo_ids:
            wo_list = ",".join(f"'{wid}'" for wid in created_wo_ids)
            sql(
                f"BEGIN; "
                f"ALTER TABLE public.work_order_commands DISABLE TRIGGER trg_wo_commands_immutable; "
                f"ALTER TABLE public.work_order_events DISABLE TRIGGER trg_wo_events_immutable; "
                f"DELETE FROM public.work_order_specialty_tracks WHERE work_order_id IN ({wo_list}); "
                f"DELETE FROM public.work_order_commands WHERE work_order_id IN ({wo_list}); "
                f"DELETE FROM public.work_order_events WHERE work_order_id IN ({wo_list}); "
                f"DELETE FROM public.work_orders WHERE id IN ({wo_list}); "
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
