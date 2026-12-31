"""End-to-end tests for Phase 1 department roles, categories, self-assign, and breakdown report.

Usage (from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python factory/tests/e2e_dept_roles.py
"""
import datetime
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
        # 1.2 Department catalog validation on admin-users
        s, d = req(
            "POST",
            "/functions/v1/admin-users",
            token=admin_token,
            body={
                "action": "create",
                "email": f"e2e-baddept-{uuid.uuid4().hex[:6]}@test.local",
                "password": "E2e#BadDept123",
                "full_name": "Bad Dept",
                "role": "PRODUCTION_ENGINEER",
                "department": "nonexistent_dept",
            },
        )
        check("dept_integrity: unknown department rejected", s in (400, 422), (s, d))

        s, d = req(
            "POST",
            "/functions/v1/admin-users",
            token=admin_token,
            body={
                "action": "create",
                "email": f"e2e-nodept-{uuid.uuid4().hex[:6]}@test.local",
                "password": "E2e#NoDept123",
                "full_name": "No Dept",
                "role": "PRODUCTION_ENGINEER",
            },
        )
        check("dept_integrity: missing department for PRODUCTION_ENGINEER rejected", s in (400, 422), (s, d))

        # Create test users for both new roles + maintenance supervisor
        pe_id, pe_email, pe_pw = admin_create_user(admin_token, "PRODUCTION_ENGINEER", "drawing")
        me_id, me_email, me_pw = admin_create_user(admin_token, "MAINTENANCE_ENGINEER", None)
        ms_id, ms_email, ms_pw = admin_create_user(admin_token, "MAINTENANCE_SUPERVISOR", None)
        created_user_ids.extend([pe_id, me_id, ms_id])

        pe_token = login(pe_email, pe_pw)
        me_token = login(me_email, me_pw)
        ms_token = login(ms_email, ms_pw)
        check("setup: new-role users signed in", all([pe_token, me_token, ms_token]))
        if not all([pe_token, me_token, ms_token]):
            return finish()

        # Lookup machines in drawing and another department (e.g. ccv or extrusion)
        s, draw_m = req("GET", "/rest/v1/machines?department=eq.drawing&select=id,department&limit=1", pe_token)
        s2, other_m = req("GET", "/rest/v1/machines?department=neq.drawing&select=id,department&limit=1", pe_token)
        check(
            "rls: PRODUCTION_ENGINEER can SELECT machines of all departments",
            s == 200 and len(draw_m) == 1 and s2 == 200 and len(other_m) == 1,
            (s, draw_m, s2, other_m),
        )
        if not (draw_m and other_m):
            return finish()

        draw_machine_id = draw_m[0]["id"]
        other_machine_id = other_m[0]["id"]

        # 1.4 + 1.5 Production Engineer create rules
        s, d = rpc(
            "rpc_create_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=str(uuid.uuid4()),
            p_title="PE no categories",
            p_description="Should fail",
            p_machine_id=draw_machine_id,
            p_type="breakdown",
            p_priority="high",
        )
        check("create: PE breakdown without categories rejected", s == 400 and "failure_categories_required" in str(d), (s, d))

        s, d = rpc(
            "rpc_create_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=str(uuid.uuid4()),
            p_title="PE other dept",
            p_description="Should fail",
            p_machine_id=other_machine_id,
            p_type="breakdown",
            p_priority="high",
            p_failure_categories=["electrical"],
        )
        check("create: PE in other department rejected (403)", s == 403, (s, d))

        wo1_id = str(uuid.uuid4())
        created_wo_ids.append(wo1_id)
        t_start = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=2)).isoformat()
        s, wo1 = rpc(
            "rpc_create_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo1_id,
            p_title="E2E Dept Roles Drawing Breakdown",
            p_description="Motor + bearing check",
            p_machine_id=draw_machine_id,
            p_type="breakdown",
            p_priority="high",
            p_failure_categories=["electrical", "mechanical"],
        )
        check(
            "create: PE creates breakdown in own dept; a two-trade report is recorded as mechanical",
            s == 200 and wo1.get("failure_categories") == ["mechanical"],
            (s, wo1),
        )
        if s != 200:
            return finish()
        # The rest of this script follows an order from before that rule, with both trades.
        make_old_both(wo1_id)

        # 1.3 Production Engineer can SELECT work orders of all departments; Maintenance Engineer too
        wo2_id = str(uuid.uuid4())
        created_wo_ids.append(wo2_id)
        s, wo2 = rpc(
            "rpc_create_work_order",
            me_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo2_id,
            p_title="E2E Dept Roles Other Dept Breakdown",
            p_description="Created by Maintenance Engineer",
            p_machine_id=other_machine_id,
            p_type="breakdown",
            p_priority="medium",
            p_failure_categories=["electrical"],
        )
        check("create: MAINTENANCE_ENGINEER creates breakdown in any dept", s == 200 and wo2.get("status") == "open", (s, wo2))
        if s != 200:
            return finish()

        s, pe_sees_wo2 = req("GET", f"/rest/v1/work_orders?id=eq.{wo2_id}&select=id", pe_token)
        check("rls: PE can SELECT WO from other department", s == 200 and len(pe_sees_wo2) == 1, (s, pe_sees_wo2))

        # 1.6 Production side cannot assign
        s, d = rpc(
            "rpc_assign_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo1_id,
            p_expected_version=wo1["version"],
            p_technician_id=ms_id,
        )
        check("assign: production side cannot assign (403)", s == 403, (s, d))

        # 1.6 + 1.7 Maintenance Supervisor self-assigns, starts, adds part, completes with NULL downtime
        s, wo1 = rpc(
            "rpc_assign_work_order",
            ms_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo1_id,
            p_expected_version=wo1["version"],
            p_technician_id=ms_id,
        )
        check("assign: MAINTENANCE_SUPERVISOR self-assigns", s == 200 and wo1.get("assigned_to_technician_id") == ms_id, (s, wo1))
        if s != 200:
            return finish()

        s, wo1 = rpc(
            "rpc_start_work_order",
            ms_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo1_id,
            p_expected_version=wo1["version"],
        )
        check("start: self-assigned MAINTENANCE_SUPERVISOR starts", s == 200 and wo1.get("status") == "inProgress", (s, wo1))
        if s != 200:
            return finish()

        part_id = str(uuid.uuid4())
        s, part_res = rpc(
            "rpc_add_work_order_part",
            ms_token,
            p_command_id=str(uuid.uuid4()),
            p_part_id=part_id,
            p_wo_id=wo1_id,
            p_part_code="E2E-SEAL-01",
            p_part_name="E2E Test Seal",
            p_quantity=3,
            p_unit_cost=25.0,
        )
        check("parts: self-assigned MAINTENANCE_SUPERVISOR adds part", s == 200 and part_res.get("part_name") == "E2E Test Seal", (s, part_res))

        # 1.8 Failure code outside WO's categories rejected (override categories to ['electrical'] and pass MECH-BRG)
        s, d = rpc(
            "rpc_complete_work_order",
            ms_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo1_id,
            p_expected_version=wo1["version"],
            p_root_cause="Mismatch test",
            p_actions_taken="Testing mismatch",
            p_failure_code="MECH-BRG",
            p_failure_categories=["electrical"],
        )
        check("complete: failure_code outside categories rejected", s == 400 and "failure_code_category_mismatch" in str(d), (s, d))

        # Complete wo1 with NULL downtime (server-computed) and matching failure code ELEC-MOTOR
        s, wo1 = rpc(
            "rpc_complete_work_order",
            ms_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo1_id,
            p_expected_version=wo1["version"],
            p_root_cause="Motor winding fault",
            p_actions_taken="Replaced motor drive",
            p_failure_code="ELEC-MOTOR",
            p_downtime_minutes=None,
        )
        check(
            "complete: self-assigned MS completes with server-computed downtime",
            s == 200 and wo1.get("status") == "completed" and isinstance(wo1.get("downtime_minutes"), int) and wo1["downtime_minutes"] >= 0,
            (s, wo1),
        )
        if s != 200:
            return finish()

        # 1.9 Assignee cannot close own WO
        s, d = rpc(
            "rpc_close_work_order",
            ms_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo1_id,
            p_expected_version=wo1["version"],
            p_comments="Self close attempt",
        )
        check("close: assignee closing own WO rejected (403)", s == 403 and "reviewer_must_differ" in str(d), (s, d))

        # 1.9 Production Engineer closes wo1 straight from completed (own dept)
        s, wo1 = rpc(
            "rpc_close_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo1_id,
            p_expected_version=wo1["version"],
            p_comments="Closed by PE directly from completed",
        )
        check("close: PE closes own dept WO straight from completed", s == 200 and wo1.get("status") == "verifiedClosed", (s, wo1))

        # Complete wo2 (in other dept) via MAINTENANCE_ENGINEER self-assign + start + complete
        s, wo2 = rpc(
            "rpc_assign_work_order",
            me_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo2_id,
            p_expected_version=wo2["version"],
            p_technician_id=me_id,
        )
        check("assign: MAINTENANCE_ENGINEER self-assigns", s == 200, (s, wo2))
        s, wo2 = rpc(
            "rpc_start_work_order",
            me_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo2_id,
            p_expected_version=wo2["version"],
        )
        s, wo2 = rpc(
            "rpc_complete_work_order",
            me_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo2_id,
            p_expected_version=wo2["version"],
            p_root_cause="Sensor fault",
            p_actions_taken="Replaced sensor",
            p_failure_code="ELEC-SENSOR",
            p_downtime_minutes=15,
        )
        check("complete: MAINTENANCE_ENGINEER completes own assigned WO", s == 200 and wo2.get("status") == "completed", (s, wo2))

        # 1.9 Production Engineer of drawing cannot close WO of other dept
        s, d = rpc(
            "rpc_close_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo2_id,
            p_expected_version=wo2["version"],
            p_comments="Cross-dept close attempt",
        )
        check("close: PE closing other dept WO rejected (403)", s == 403 and "department_mismatch" in str(d), (s, d))

        # 1.10 Breakdown Report RPC
        t_end = (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(minutes=5)).isoformat()
        s, d = rpc("rpc_breakdown_report", pe_token, p_from=t_start, p_to=t_end)
        check("report: non-admin rejected (403)", s == 403, (s, d))

        s, rep = rpc("rpc_breakdown_report", admin_token, p_from=t_start, p_to=t_end)
        check(
            "report: admin gets breakdown report with created counts",
            s == 200
            and rep.get("total_breakdowns", 0) >= 2
            and any(c["category"] == "electrical" and c["count"] >= 2 for c in rep.get("by_category", []))
            and any(c["category"] == "mechanical" and c["count"] >= 1 for c in rep.get("by_category", []))
            and any(p["part_name"] == "E2E Test Seal" and float(p["quantity"]) == 3.0 and float(p["cost"]) == 75.0 for p in rep.get("top_spare_parts", []))
            and any(f["code"] == "ELEC-MOTOR" for f in rep.get("top_failure_codes", []))
            and rep.get("mttr_minutes") is not None,
            (s, rep),
        )

        # Part added inside [p_from, p_to) to a breakdown WO created BEFORE p_from is counted
        wo_old_id = str(uuid.uuid4())
        created_wo_ids.append(wo_old_id)
        old_created = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=10)).isoformat()
        s, wo_old = rpc(
            "rpc_create_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo_old_id,
            p_title="E2E Old WO Part In Range",
            p_description="WO created before range",
            p_machine_id=draw_machine_id,
            p_type="breakdown",
            p_priority="medium",
            p_failure_categories=["mechanical"],
        )
        if s == 200:
            sql(f"UPDATE public.work_orders SET created_at = '{old_created}' WHERE id = '{wo_old_id}';")
            _, wo_old = rpc(
                "rpc_assign_work_order",
                ms_token,
                p_command_id=str(uuid.uuid4()),
                p_wo_id=wo_old_id,
                p_expected_version=wo_old["version"],
                p_technician_id=ms_id,
            )
            _, wo_old = rpc(
                "rpc_start_work_order",
                ms_token,
                p_command_id=str(uuid.uuid4()),
                p_wo_id=wo_old_id,
                p_expected_version=wo_old["version"],
            )
            rpc(
                "rpc_add_work_order_part",
                ms_token,
                p_command_id=str(uuid.uuid4()),
                p_part_id=str(uuid.uuid4()),
                p_wo_id=wo_old_id,
                p_part_code="E2E-BELT-OLD",
                p_part_name="E2E In-Range Belt",
                p_quantity=2,
                p_unit_cost=50.0,
            )
        t_end2 = (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(minutes=5)).isoformat()
        s, rep2 = rpc("rpc_breakdown_report", admin_token, p_from=t_start, p_to=t_end2)
        check(
            "report: part added inside range to older WO is counted",
            s == 200
            and any(p["part_name"] == "E2E In-Range Belt" and float(p["quantity"]) == 2.0 and float(p["cost"]) == 100.0 for p in rep2.get("top_spare_parts", [])),
            (s, rep2),
        )

        # Breakdown with empty failure_categories + failure_code falls back to failure_codes.category
        wo_fc_only_id = str(uuid.uuid4())
        created_wo_ids.append(wo_fc_only_id)
        s_fc, _ = rpc(
            "rpc_create_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo_fc_only_id,
            p_title="E2E Failure Code Fallback",
            p_description="No failure_categories, only failure_code",
            p_machine_id=draw_machine_id,
            p_type="breakdown",
            p_priority="medium",
            p_failure_categories=["mechanical"],
        )
        if s_fc == 200:
            sql(f"UPDATE public.work_orders SET failure_categories = '{{}}'::text[], failure_code = 'HYD-LEAK' WHERE id = '{wo_fc_only_id}';")

        # Breakdown with empty failure_categories and no failure_code falls back to 'uncategorized'
        wo_uncat_id = str(uuid.uuid4())
        created_wo_ids.append(wo_uncat_id)
        s_un, _ = rpc(
            "rpc_create_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo_uncat_id,
            p_title="E2E Uncategorized Breakdown",
            p_description="Neither failure_categories nor failure_code",
            p_machine_id=draw_machine_id,
            p_type="breakdown",
            p_priority="low",
            p_failure_categories=["mechanical"],
        )
        if s_un == 200:
            sql(f"UPDATE public.work_orders SET failure_categories = '{{}}'::text[], failure_code = NULL WHERE id = '{wo_uncat_id}';")

        t_end3 = (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(minutes=5)).isoformat()
        s3, rep3 = rpc("rpc_breakdown_report", admin_token, p_from=t_start, p_to=t_end3)
        check(
            "report: empty failure_categories with failure_code counts under failure_codes.category",
            s3 == 200
            and any(c["category"] == "hydraulic" and c["count"] >= 1 for c in rep3.get("by_category", []))
            and any(dc["department"] == "drawing" and dc["category"] == "hydraulic" and dc["count"] >= 1 for dc in rep3.get("by_department_category", [])),
            (s3, rep3),
        )
        check(
            "report: empty failure_categories without failure_code counts under uncategorized",
            s3 == 200
            and any(c["category"] == "uncategorized" and c["count"] >= 1 for c in rep3.get("by_category", []))
            and any(dc["department"] == "drawing" and dc["category"] == "uncategorized" and dc["count"] >= 1 for dc in rep3.get("by_department_category", [])),
            (s3, rep3),
        )

        # Phase 1 additions: multi-dept single account, delegation + is_cover, shift, reopen, machine period report
        strand_machine_id = sql("SELECT id FROM public.machines WHERE department = 'stranding' LIMIT 1;").strip()
        ccv_machine_id = sql("SELECT id FROM public.machines WHERE department = 'ccv' LIMIT 1;").strip()

        # Grant extra_departments=['stranding'] to pe_id via private.admin_apply_profile
        admin_id = sql("SELECT id FROM public.user_profiles WHERE upper(role) = 'ADMIN' AND is_active LIMIT 1;").strip()
        extra_res = sql(
            f"SELECT array_to_string((private.admin_apply_profile("
            f"'{admin_id}'::uuid, '{pe_id}'::uuid, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 'user.update', ARRAY['stranding']::text[]"
            f")).extra_departments, ',');"
        ).strip()
        check("multi_dept: admin_apply_profile sets extra_departments=['stranding']", extra_res == "stranding", extra_res)

        wo_strand_id = str(uuid.uuid4())
        created_wo_ids.append(wo_strand_id)
        s_st, wo_st = rpc(
            "rpc_create_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo_strand_id,
            p_title="E2E Multi-Dept Stranding",
            p_description="PE covers stranding via same email",
            p_machine_id=strand_machine_id,
            p_type="breakdown",
            p_priority="medium",
            p_failure_categories=["mechanical"],
        )
        check("multi_dept: PE creates WO in extra_departments ('stranding')", s_st == 200 and wo_st.get("status") == "open", (s_st, wo_st))

        # Temporary delegation for CCV
        del_start = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=5)).isoformat()
        del_end = (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=1)).isoformat()
        s_del, del_row = rpc(
            "rpc_grant_department_delegation",
            admin_token,
            p_delegate_user_id=pe_id,
            p_department="ccv",
            p_starts_at=del_start,
            p_ends_at=del_end,
            p_reason="E2E cover shift",
        )
        check("delegation: admin grants temporary delegation for ccv", s_del == 200 and del_row.get("department") == "ccv", (s_del, del_row))

        wo_cov_id = str(uuid.uuid4())
        created_wo_ids.append(wo_cov_id)
        s_cov, _ = rpc(
            "rpc_create_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo_cov_id,
            p_title="E2E Cover Delegation",
            p_description="Created under temporary delegation",
            p_machine_id=ccv_machine_id,
            p_type="breakdown",
            p_priority="high",
            p_failure_categories=["electrical"],
        )
        cov_evt = sql(f"SELECT shift || '|' || is_cover::text FROM public.work_order_events WHERE work_order_id = '{wo_cov_id}' AND event_type = 'REPORTED' LIMIT 1;").strip()
        check("delegation+shift: WO created under cover records is_cover=true and shift", s_cov == 200 and cov_evt.endswith("|true") and cov_evt.startswith("shift"), (s_cov, cov_evt))

        if s_del == 200 and del_row.get("id"):
            s_rev, _ = rpc("rpc_revoke_department_delegation", admin_token, p_delegation_id=del_row["id"])
            check("delegation: admin revokes delegation", s_rev == 200, s_rev)

        # Reopen closed WO (wo1_id was closed earlier) preserves original CLOSED event & appends REOPENED
        wo1_ver = int(sql(f"SELECT version FROM public.work_orders WHERE id = '{wo1_id}';").strip())
        s_reopen, wo1_reopened = rpc(
            "rpc_reopen_work_order",
            pe_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo1_id,
            p_expected_version=wo1_ver,
            p_reason="Issue recurred during test run",
        )
        closed_cnt = int(sql(f"SELECT count(*) FROM public.work_order_events WHERE work_order_id = '{wo1_id}' AND event_type = 'CLOSED';").strip())
        reopen_cnt = int(sql(f"SELECT count(*) FROM public.work_order_events WHERE work_order_id = '{wo1_id}' AND event_type = 'REOPENED';").strip())
        check("reopen: verifiedClosed WO reopened with REOPENED event and preserved CLOSED history", s_reopen == 200 and wo1_reopened.get("status") == "open" and wo1_reopened.get("closed_at") is None and closed_cnt == 1 and reopen_cnt == 1, (s_reopen, wo1_reopened, closed_cnt, reopen_cnt))

        # Per-machine period report RPC
        s_mrep, mrep = rpc(
            "rpc_machine_period_report",
            pe_token,
            p_machine_id=draw_machine_id,
            p_from=t_start,
            p_to=t_end3,
        )
        check(
            "machine_report: returns period MTBF, MTTR, breakdown_count, and WO events",
            s_mrep == 200
            and mrep.get("breakdown_count", 0) >= 1
            and "mtbf_hours" in mrep
            and "mttr_minutes" in mrep
            and any(len(w.get("events", [])) >= 1 for w in mrep.get("work_orders", [])),
            (s_mrep, mrep),
        )

        # Milestone 0: rpc_confirm_test_run for OPERATOR, PRODUCTION_SUPERVISOR, PRODUCTION_ENGINEER + cover delegation
        op_id, op_email, op_pw = admin_create_user(admin_token, "OPERATOR", "drawing")
        ps_draw_id, ps_draw_email, ps_draw_pw = admin_create_user(admin_token, "PRODUCTION_SUPERVISOR", "drawing")
        ps_ccv_id, ps_ccv_email, ps_ccv_pw = admin_create_user(admin_token, "PRODUCTION_SUPERVISOR", "ccv")
        created_user_ids.extend([op_id, ps_draw_id, ps_ccv_id])
        op_token = login(op_email, op_pw)
        ps_draw_token = login(ps_draw_email, ps_draw_pw)
        ps_ccv_token = login(ps_ccv_email, ps_ccv_pw)
        check("confirm_test_run setup: operator and prod supervisors signed in", all([op_token, ps_draw_token, ps_ccv_token]))

        # Advance wo1_id (reopened, on drawing) to completed via ms_token
        v = int(sql(f"SELECT version FROM public.work_orders WHERE id = '{wo1_id}';").strip())
        _, w_asg = rpc("rpc_assign_work_order", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo1_id, p_expected_version=v, p_technician_id=ms_id)
        _, w_st = rpc("rpc_start_work_order", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo1_id, p_expected_version=w_asg["version"])
        _, w_cmp = rpc("rpc_complete_work_order", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo1_id, p_expected_version=w_st["version"], p_root_cause="Retest", p_actions_taken="Adjusted", p_failure_code="MECH-BRG", p_failure_categories=["mechanical"])
        v_cmp = w_cmp["version"]

        s_me_tr, _ = rpc("rpc_confirm_test_run", me_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo1_id, p_expected_version=v_cmp, p_outcome="fixed")
        s_ms_tr, _ = rpc("rpc_confirm_test_run", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo1_id, p_expected_version=v_cmp, p_outcome="fixed")
        check("confirm_test_run: maintenance engineer & supervisor rejected (403)", s_me_tr == 403 and s_ms_tr == 403, (s_me_tr, s_ms_tr))

        s_other_tr, _ = rpc("rpc_confirm_test_run", ps_ccv_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo1_id, p_expected_version=v_cmp, p_outcome="fixed")
        check("confirm_test_run: other-dept production supervisor rejected (403)", s_other_tr == 403, s_other_tr)

        s_nocomm, _ = rpc("rpc_confirm_test_run", op_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo1_id, p_expected_version=v_cmp, p_outcome="needs_followup", p_comments="   ")
        check("confirm_test_run: needs_followup without comments rejected (400)", s_nocomm == 400, s_nocomm)

        s_bounce, w_bounce = rpc("rpc_confirm_test_run", op_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo1_id, p_expected_version=v_cmp, p_outcome="needs_followup", p_comments="Vibration remains")
        check("confirm_test_run: needs_followup with comments returns to inProgress", s_bounce == 200 and w_bounce.get("status") == "inProgress", (s_bounce, w_bounce))

        _, w_cmp2 = rpc("rpc_complete_work_order", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo1_id, p_expected_version=w_bounce["version"], p_root_cause="Balanced", p_actions_taken="Rebalanced", p_failure_code="MECH-BRG", p_failure_categories=["mechanical"])
        s_op_ok, w_op_ok = rpc("rpc_confirm_test_run", op_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo1_id, p_expected_version=w_cmp2["version"], p_outcome="fixed")
        check("confirm_test_run: OPERATOR confirms own-dept completed WO -> verified", s_op_ok == 200 and w_op_ok.get("status") == "verified", (s_op_ok, w_op_ok))

        # Test PRODUCTION_SUPERVISOR & PRODUCTION_ENGINEER (own dept) + cover delegation
        wo_ps_id = str(uuid.uuid4())
        created_wo_ids.append(wo_ps_id)
        _, w1 = rpc("rpc_create_work_order", ps_draw_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_ps_id, p_title="PS test run", p_description="Check", p_machine_id=draw_machine_id, p_type="breakdown", p_priority="high", p_failure_categories=["mechanical"])
        _, w1 = rpc("rpc_assign_work_order", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_ps_id, p_expected_version=w1["version"], p_technician_id=ms_id)
        _, w1 = rpc("rpc_start_work_order", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_ps_id, p_expected_version=w1["version"])
        _, w1 = rpc("rpc_complete_work_order", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_ps_id, p_expected_version=w1["version"], p_root_cause="Fixed", p_actions_taken="Fixed", p_failure_code="MECH-BRG", p_failure_categories=["mechanical"])
        s_ps_ok, w_ps_ok = rpc("rpc_confirm_test_run", ps_draw_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_ps_id, p_expected_version=w1["version"], p_outcome="fixed")
        check("confirm_test_run: PRODUCTION_SUPERVISOR confirms own-dept completed WO -> verified", s_ps_ok == 200 and w_ps_ok.get("status") == "verified", (s_ps_ok, w_ps_ok))

        # PRODUCTION_ENGINEER on delegated CCV WO (wo_cov_id): re-grant delegation, complete wo_cov_id, confirm as pe_token
        s_del2, del_row2 = rpc("rpc_grant_department_delegation", admin_token, p_delegate_user_id=pe_id, p_department="ccv", p_starts_at=del_start, p_ends_at=del_end, p_reason="E2E test run cover")
        vc = int(sql(f"SELECT version FROM public.work_orders WHERE id = '{wo_cov_id}';").strip())
        _, wc = rpc("rpc_assign_work_order", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_cov_id, p_expected_version=vc, p_technician_id=ms_id)
        _, wc = rpc("rpc_start_work_order", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_cov_id, p_expected_version=wc["version"])
        _, wc = rpc("rpc_complete_work_order", ms_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_cov_id, p_expected_version=wc["version"], p_root_cause="Wiring", p_actions_taken="Replaced", p_failure_code="ELEC-MOTOR", p_failure_categories=["electrical"])
        s_pe_cov, w_pe_cov = rpc("rpc_confirm_test_run", pe_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_cov_id, p_expected_version=wc["version"], p_outcome="fixed")
        check("confirm_test_run: PRODUCTION_ENGINEER confirms delegated dept WO -> verified", s_del2 == 200 and s_pe_cov == 200 and w_pe_cov.get("status") == "verified", (s_del2, s_pe_cov, w_pe_cov))
        if s_del2 == 200 and del_row2.get("id"):
            rpc("rpc_revoke_department_delegation", admin_token, p_delegation_id=del_row2["id"])

        # Milestone D: breakdown_type check; one trade per report
        s_bad_bt, _ = rpc("rpc_create_work_order", ps_draw_token, p_command_id=str(uuid.uuid4()), p_wo_id=str(uuid.uuid4()), p_title="Bad breakdown type", p_description="Fail", p_machine_id=draw_machine_id, p_type="breakdown", p_priority="high", p_breakdown_type="invalid_bt")
        check("breakdown_type: invalid option rejected (400)", s_bad_bt == 400, s_bad_bt)

        wo_bt_id = str(uuid.uuid4())
        created_wo_ids.append(wo_bt_id)
        s_bt, w_bt = rpc("rpc_create_work_order", ps_draw_token, p_command_id=str(uuid.uuid4()), p_wo_id=wo_bt_id, p_title="Combined breakdown", p_description="Both", p_machine_id=draw_machine_id, p_type="breakdown", p_priority="high", p_breakdown_type="mechanical_electrical")
        check("breakdown_type: a two-trade report is recorded as mechanical", s_bt == 200 and w_bt.get("breakdown_type") == "mechanical" and w_bt.get("failure_categories") == ["mechanical"], (s_bt, w_bt))
    finally:
        if created_wo_ids:
            wo_list = ",".join(f"'{wid}'" for wid in created_wo_ids)
            sql(
                f"BEGIN; "
                f"ALTER TABLE public.work_order_commands DISABLE TRIGGER trg_wo_commands_immutable; "
                f"ALTER TABLE public.work_order_events DISABLE TRIGGER trg_wo_events_immutable; "
                f"ALTER TABLE public.work_order_parts DISABLE TRIGGER trg_wo_parts_immutable; "
                f"DELETE FROM public.work_order_commands WHERE work_order_id IN ({wo_list}); "
                f"DELETE FROM public.work_order_events WHERE work_order_id IN ({wo_list}); "
                f"DELETE FROM public.work_order_parts WHERE work_order_id IN ({wo_list}); "
                f"DELETE FROM public.work_orders WHERE id IN ({wo_list}); "
                f"ALTER TABLE public.work_order_commands ENABLE TRIGGER trg_wo_commands_immutable; "
                f"ALTER TABLE public.work_order_events ENABLE TRIGGER trg_wo_events_immutable; "
                f"ALTER TABLE public.work_order_parts ENABLE TRIGGER trg_wo_parts_immutable; "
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
