"""End-to-end tests for app_settings and support_tickets (Phase 1, Task 1.1).

Usage (from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python factory/tests/e2e_support.py
"""
import sys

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


def main():
    admin_token = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("admin sign in", bool(admin_token))
    if not admin_token:
        sys.exit(finish())

    # 1. anon_can_read_admin_email
    s, d = req("GET", "/rest/v1/app_settings?key=eq.admin_contact_email&select=key,value")
    check(
        "anon_can_read_admin_email",
        s == 200
        and isinstance(d, list)
        and len(d) == 1
        and d[0].get("value") == "mahmoud.mohamed@energyacables.com",
        (s, d),
    )

    # 2. anon_cannot_read_other_settings
    other_key = "internal_secret_test_key"
    try:
        sql(
            f"INSERT INTO public.app_settings(key, value) VALUES ('{other_key}', 'top-secret') "
            f"ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;"
        )
        s, d = req("GET", f"/rest/v1/app_settings?key=eq.{other_key}&select=key,value")
        check("anon_cannot_read_other_settings", s == 200 and d == [], (s, d))
    except Exception as exc:
        check("anon_cannot_read_other_settings", False, str(exc))

    # Create two non-admin users
    u1_id, u1_email, u1_pw = admin_create_user(admin_token, "OPERATOR", "drawing")
    u2_id, u2_email, u2_pw = admin_create_user(admin_token, "OPERATOR", "drawing")
    u1_token = login(u1_email, u1_pw)
    u2_token = login(u2_email, u2_pw)
    check("two test operators signed in", bool(u1_token and u2_token))
    if not (u1_token and u2_token):
        sys.exit(finish())

    # 3. user_creates_message
    s, created = req(
        "POST",
        "/rest/v1/support_tickets",
        token=u1_token,
        body={
            "kind": "message",
            "subject": "Need scanner calibration",
            "body": "The QR scanner on line 2 is slow to focus.",
        },
        headers={"Prefer": "return=representation"},
    )
    ticket_id = created[0]["id"] if s == 201 and isinstance(created, list) and created else None
    check(
        "user_creates_message",
        s == 201 and ticket_id is not None and created[0].get("status") == "open",
        (s, created),
    )

    # 4. user_cannot_read_others_ticket
    if ticket_id:
        s, d = req("GET", f"/rest/v1/support_tickets?id=eq.{ticket_id}", token=u2_token)
        check("user_cannot_read_others_ticket", s == 200 and d == [], (s, d))
    else:
        check("user_cannot_read_others_ticket", False, "no ticket_id")

    # 5. complaint_without_category_rejected
    s, d = req(
        "POST",
        "/rest/v1/support_tickets",
        token=u1_token,
        body={
            "kind": "complaint",
            "subject": "Safety concern",
            "body": "Missing guard on conveyor",
        },
        headers={"Prefer": "return=representation"},
    )
    check("complaint_without_category_rejected", s == 400, (s, d))

    # 6. user_cannot_update_status (PATCH rejected + RPC forbidden)
    if ticket_id:
        s_patch, d_patch = req(
            "PATCH",
            f"/rest/v1/support_tickets?id=eq.{ticket_id}",
            token=u1_token,
            body={"status": "resolved"},
            headers={"Prefer": "return=representation"},
        )
        s_rpc, d_rpc = rpc(
            "rpc_admin_update_ticket",
            u1_token,
            p_id=ticket_id,
            p_status="resolved",
            p_reply="Hacked",
        )
        patch_blocked = s_patch in (401, 403) or d_patch == []
        rpc_blocked = s_rpc in (401, 403) and "forbidden" in str(d_rpc).lower()
        check(
            "user_cannot_update_status",
            patch_blocked and rpc_blocked,
            {"patch": (s_patch, d_patch), "rpc": (s_rpc, d_rpc)},
        )
    else:
        check("user_cannot_update_status", False, "no ticket_id")

    # 7. admin_reads_inbox_and_replies
    if ticket_id:
        s_inb, d_inb = req("GET", f"/rest/v1/v_support_inbox?id=eq.{ticket_id}", token=admin_token)
        in_inbox = (
            s_inb == 200
            and isinstance(d_inb, list)
            and len(d_inb) == 1
            and d_inb[0].get("role") == "OPERATOR"
            and bool(d_inb[0].get("full_name"))
        )
        s_upd, d_upd = rpc(
            "rpc_admin_update_ticket",
            admin_token,
            p_id=ticket_id,
            p_status="resolved",
            p_reply="Technician dispatched to check scanner.",
        )
        s_see, d_see = req("GET", f"/rest/v1/support_tickets?id=eq.{ticket_id}", token=u1_token)
        creator_sees = (
            s_see == 200
            and isinstance(d_see, list)
            and len(d_see) == 1
            and d_see[0].get("status") == "resolved"
            and d_see[0].get("admin_reply") == "Technician dispatched to check scanner."
            and d_see[0].get("replied_at") is not None
        )
        check(
            "admin_reads_inbox_and_replies",
            in_inbox and s_upd == 200 and creator_sees,
            {"inbox": (s_inb, d_inb), "upd": (s_upd, d_upd), "creator": (s_see, d_see)},
        )
    else:
        check("admin_reads_inbox_and_replies", False, "no ticket_id")

    sys.exit(finish())


if __name__ == "__main__":
    main()
