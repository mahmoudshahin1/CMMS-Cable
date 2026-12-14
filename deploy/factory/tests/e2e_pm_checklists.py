"""End-to-end tests for PM checklists with numeric limits (Phase 7, Task 7.1)
and optional root_cause on preventive/inspection WOs (Phase 3 carry-over).

Usage (from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python factory/tests/e2e_pm_checklists.py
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

SEED_TEMPLATE_ID = "b7000000-0000-4000-8000-000000000001"


def main():
    admin_token = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("admin sign in", bool(admin_token))
    if not admin_token:
        sys.exit(finish())

    ms_id, ms_e, ms_p = admin_create_user(admin_token, "MAINTENANCE_SUPERVISOR", "drawing")
    tech_id, tech_e, tech_p = admin_create_user(admin_token, "MAINTENANCE_TECH", "drawing")
    ms_t = login(ms_e, ms_p)
    tech_t = login(tech_e, tech_p)
    check("supervisor & tech signed in", bool(ms_t and tech_t))
    if not (ms_t and tech_t):
        sys.exit(finish())

    # 1. Seed template & 9 items exist
    s, tpl = req("GET", f"/rest/v1/pm_templates?id=eq.{SEED_TEMPLATE_ID}&select=*", token=ms_t)
    s_it, items = req(
        "GET",
        f"/rest/v1/pm_template_items?template_id=eq.{SEED_TEMPLATE_ID}&select=*&order=position.asc",
        token=ms_t,
    )
    check(
        "seeded 9-item drawing PM template exists",
        s == 200 and isinstance(tpl, list) and len(tpl) == 1 and s_it == 200 and isinstance(items, list) and len(items) == 9,
        (s, tpl, s_it, len(items) if isinstance(items, list) else items),
    )

    # 2. complete_preventive_without_root_cause_ok (no pm_template_id, blank root_cause)
    _, machines = req("GET", "/rest/v1/machines?department=eq.drawing&select=id&limit=1", token=admin_token)
    machine_id = machines[0]["id"]
    pm_no_rc_id = str(uuid.uuid4())
    _, pm_wo = rpc(
        "rpc_create_work_order",
        ms_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=pm_no_rc_id,
        p_machine_id=machine_id,
        p_title="Preventive without root cause",
        p_description="Routine check",
        p_priority="low",
        p_type="preventive",
    )
    _, pm_wo = rpc(
        "rpc_assign_work_order",
        ms_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=pm_no_rc_id,
        p_expected_version=pm_wo["version"],
        p_technician_id=tech_id,
    )
    _, pm_wo = rpc(
        "rpc_start_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=pm_no_rc_id,
        p_expected_version=pm_wo["version"],
    )
    s_done, pm_done = rpc(
        "rpc_complete_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=pm_no_rc_id,
        p_expected_version=pm_wo["version"],
        p_root_cause="",
        p_actions_taken="Completed routine preventive inspection",
        p_failure_code=None,
        p_downtime_minutes=None,
    )
    check(
        "complete_preventive_without_root_cause_ok",
        s_done == 200 and isinstance(pm_done, dict) and pm_done.get("status") == "completed",
        (s_done, pm_done),
    )

    if not (isinstance(items, list) and len(items) == 9):
        sys.exit(finish())

    # 3. Create a PM WO linked to the seeded 9-item template, assign & start
    wo_id = str(uuid.uuid4())
    _, wo = rpc(
        "rpc_create_work_order",
        ms_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_machine_id=machine_id,
        p_title="فحص أسبوعي — ماكينات السحب",
        p_description="Scheduled weekly PM",
        p_priority="medium",
        p_type="preventive",
    )
    sql(f"UPDATE public.work_orders SET pm_template_id = '{SEED_TEMPLATE_ID}' WHERE id = '{wo_id}';")
    _, wo = rpc(
        "rpc_assign_work_order",
        ms_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_technician_id=tech_id,
    )
    _, wo = rpc(
        "rpc_start_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
    )

    temp_item = next(i for i in items if i.get("max_value") == 50)  # 20-50 °C

    # 4. Reading 55 for 20-50 without comment -> comment_required_for_exception
    s_no_cmt, d_no_cmt = rpc(
        "rpc_record_pm_reading",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_item_id=temp_item["id"],
        p_numeric_value=55,
        p_comment=None,
    )
    check(
        "reading_55_without_comment_rejected",
        s_no_cmt == 400 and "comment_required_for_exception" in str(d_no_cmt).lower(),
        (s_no_cmt, d_no_cmt),
    )

    # 5. Reading 55 with comment -> is_exception = true
    s_exc, d_exc = rpc(
        "rpc_record_pm_reading",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_item_id=temp_item["id"],
        p_numeric_value=55,
        p_comment="ارتفاع حرارة طفيف — تم تنظيف المروحة",
    )
    check(
        "reading_55_with_comment_is_exception",
        s_exc == 200 and isinstance(d_exc, dict) and d_exc.get("is_exception") is True,
        (s_exc, d_exc),
    )

    # 6. Reading 50 (upper bound inclusive) -> is_exception = false
    s_bnd, d_bnd = rpc(
        "rpc_record_pm_reading",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_item_id=temp_item["id"],
        p_numeric_value=50,
        p_comment=None,
    )
    check(
        "reading_50_inclusive_bound_not_exception",
        s_bnd == 200 and isinstance(d_bnd, dict) and d_bnd.get("is_exception") is False,
        (s_bnd, d_bnd),
    )

    # 7. Record 7 other items (total 8 of 9), attempt complete -> pm_checklist_incomplete
    other_items = [it for it in items if it["id"] != temp_item["id"]]
    for it in other_items[:7]:
        if it["item_type"] == "numeric":
            mid = (float(it["min_value"]) + float(it["max_value"])) / 2.0
            rpc(
                "rpc_record_pm_reading",
                tech_t,
                p_command_id=str(uuid.uuid4()),
                p_wo_id=wo_id,
                p_item_id=it["id"],
                p_numeric_value=mid,
            )
        else:
            rpc(
                "rpc_record_pm_reading",
                tech_t,
                p_command_id=str(uuid.uuid4()),
                p_wo_id=wo_id,
                p_item_id=it["id"],
                p_pass=True,
            )

    s_inc, d_inc = rpc(
        "rpc_complete_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_root_cause=None,
        p_actions_taken="Completed 8 of 9",
    )
    check(
        "complete_with_8_of_9_rejected",
        s_inc == 400 and "pm_checklist_incomplete" in str(d_inc).lower(),
        (s_inc, d_inc),
    )

    # 8. Record 9th item and complete without root_cause -> OK
    last_it = other_items[7]
    rpc(
        "rpc_record_pm_reading",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_item_id=last_it["id"],
        p_pass=True,
    )
    s_all, d_all = rpc(
        "rpc_complete_work_order",
        tech_t,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_expected_version=wo["version"],
        p_root_cause=None,
        p_actions_taken="All 9 PM items checked",
    )
    check(
        "complete_with_9_of_9_ok",
        s_all == 200 and isinstance(d_all, dict) and d_all.get("status") == "completed",
        (s_all, d_all),
    )

    # 9. rpc_generate_due_pm twice on a fresh template fixture -> first >= 1, second == 0, exactly 1 WO
    fresh_tpl_id = str(uuid.uuid4())
    fresh_name = f"E2E Fresh PM {fresh_tpl_id[:8]}"
    s_ct, _ = req(
        "POST",
        "/rest/v1/pm_templates",
        token=admin_token,
        body={
            "id": fresh_tpl_id,
            "name_ar": f"فحص اختبار {fresh_tpl_id[:8]}",
            "name_en": fresh_name,
            "department": None,
            "machine_id": machine_id,
            "frequency_days": 7,
            "is_active": True,
            "last_generated_at": None,
        },
    )
    s_g1, g1 = rpc("rpc_generate_due_pm", ms_t)
    s_g2, g2 = rpc("rpc_generate_due_pm", ms_t)
    s_wos, gen_wos = req(
        "GET",
        f"/rest/v1/work_orders?pm_template_id=eq.{fresh_tpl_id}&select=id",
        token=admin_token,
    )
    check(
        "generate_due_pm_twice_second_returns_0",
        s_ct in (200, 201)
        and s_g1 == 200
        and isinstance(g1, int)
        and g1 >= 1
        and s_g2 == 200
        and g2 == 0
        and s_wos == 200
        and isinstance(gen_wos, list)
        and len(gen_wos) == 1,
        ((s_ct,), (s_g1, g1), (s_g2, g2), (s_wos, gen_wos)),
    )

    sys.exit(finish())


if __name__ == "__main__":
    main()
