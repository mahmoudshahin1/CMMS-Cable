"""E2E tests for Milestone C: backend enforcement of must_change_password.

Usage (from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python factory/tests/e2e_must_change_password.py
"""
import os
import sys
import uuid

from lib_http import ADMIN_EMAIL, ADMIN_PASSWORD, admin_create_user, check, finish, login, req, rpc, sql


def main():
    admin_token = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("setup: admin signed in", bool(admin_token))
    if not admin_token:
        return finish()

    uid, email, pw = admin_create_user(admin_token, "PRODUCTION_SUPERVISOR", "drawing")
    wo_id = str(uuid.uuid4())
    try:
        sql(f"UPDATE public.user_profiles SET must_change_password = true WHERE id = '{uid}'::uuid;")
        user_token = login(email, pw)
        check("setup: seeded user signed in with temp password", bool(user_token))

        # 1. User can read own user_profiles row to detect must_change_password = true
        s_prof, d_prof = req("GET", f"/rest/v1/user_profiles?id=eq.{uid}&select=must_change_password", user_token)
        check("own profile readable with must_change_password=true", s_prof == 200 and d_prof and d_prof[0]["must_change_password"] is True, (s_prof, d_prof))

        # 2. Direct REST table SELECTs are blocked by RESTRICTIVE RLS (empty result)
        s_m, d_m = req("GET", "/rest/v1/machines?select=id&limit=1", user_token)
        s_w, d_w = req("GET", "/rest/v1/work_orders?select=id&limit=1", user_token)
        check("business tables blocked by RLS while must_change_password=true", s_m == 200 and d_m == [] and s_w == 200 and d_w == [], (s_m, d_m, s_w, d_w))

        # 3. Direct RPC call (rpc_create_work_order) rejected with 403 password_change_required
        draw_m = sql("SELECT id FROM public.machines WHERE department = 'drawing' LIMIT 1;").strip()
        s_rpc, d_rpc = rpc(
            "rpc_create_work_order",
            user_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo_id,
            p_title="Bypass attempt",
            p_description="Should fail",
            p_machine_id=draw_m,
            p_type="breakdown",
            p_priority="high",
            p_failure_categories=["mechanical"],
        )
        check("business RPC rejected while must_change_password=true (403)", s_rpc == 403 and "password_change_required" in str(d_rpc), (s_rpc, d_rpc))

        # 4. Calling rpc_clear_must_change_password WITHOUT changing password rejected (403)
        s_clr_early, d_clr_early = rpc("rpc_clear_must_change_password", user_token)
        check("rpc_clear_must_change_password rejected before actual GoTrue password change", s_clr_early == 403, (s_clr_early, d_clr_early))

        # 5. Update password in GoTrue, then clear flag -> access unlocked
        new_pw = "NewStrongPass#2026"
        s_upd, d_upd = req("PUT", "/auth/v1/user", user_token, body={"password": new_pw})
        check("GoTrue password update succeeds", s_upd == 200, (s_upd, d_upd))

        s_clr, d_clr = rpc("rpc_clear_must_change_password", user_token)
        check("rpc_clear_must_change_password succeeds after GoTrue update", s_clr == 200 and d_clr is True, (s_clr, d_clr))
        s_two, d_two = rpc("rpc_clear_must_change_password", user_token)
        check("asked again because the answer was lost, it still says yes", s_two == 200 and d_two is True, (s_two, d_two))

        s_m2, d_m2 = req("GET", "/rest/v1/machines?select=id&limit=1", user_token)
        check("business table access restored after password change", s_m2 == 200 and len(d_m2) == 1, (s_m2, d_m2))

        s_rpc2, d_rpc2 = rpc(
            "rpc_create_work_order",
            user_token,
            p_command_id=str(uuid.uuid4()),
            p_wo_id=wo_id,
            p_title="Post-change WO",
            p_description="Should succeed",
            p_machine_id=draw_m,
            p_type="breakdown",
            p_priority="high",
            p_failure_categories=["mechanical"],
        )
        check("business RPC succeeds after password change", s_rpc2 == 200 and d_rpc2.get("status") == "open", (s_rpc2, d_rpc2))
    finally:
        sql(
            f"BEGIN; "
            f"ALTER TABLE public.work_order_commands DISABLE TRIGGER trg_wo_commands_immutable; "
            f"ALTER TABLE public.work_order_events DISABLE TRIGGER trg_wo_events_immutable; "
            f"DELETE FROM public.work_order_commands WHERE work_order_id = '{wo_id}'; "
            f"DELETE FROM public.work_order_events WHERE work_order_id = '{wo_id}'; "
            f"DELETE FROM public.work_orders WHERE id = '{wo_id}'; "
            f"ALTER TABLE public.work_order_commands ENABLE TRIGGER trg_wo_commands_immutable; "
            f"ALTER TABLE public.work_order_events ENABLE TRIGGER trg_wo_events_immutable; "
            f"ALTER TABLE public.admin_audit_log DISABLE TRIGGER trg_admin_audit_immutable; "
            f"DELETE FROM public.admin_audit_log WHERE target_user_id = '{uid}'; "
            f"DELETE FROM public.user_profiles WHERE id = '{uid}'; "
            f"DELETE FROM auth.users WHERE id = '{uid}'; "
            f"ALTER TABLE public.admin_audit_log ENABLE TRIGGER trg_admin_audit_immutable; "
            f"COMMIT;"
        )

    return finish()


if __name__ == "__main__":
    sys.exit(main())
