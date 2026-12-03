"""End-to-end tests for work_order_attachments, work_order_comments, and
v_work_order_engagement (Phase 4, Task 4.1).

Usage (from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python factory/tests/e2e_wo_photos_comments.py
"""
import sys
import urllib.error
import urllib.request
import uuid

from lib_http import (
    ADMIN_EMAIL,
    ADMIN_PASSWORD,
    ANON,
    API,
    admin_create_user,
    check,
    finish,
    login,
    req,
    rpc,
    sql,
)


def upload_bytes(path: str, data: bytes, token: str, content_type: str = "image/jpeg"):
    url = f"{API}/storage/v1/object/work-order-attachments/{path}"
    r = urllib.request.Request(
        url,
        data=data,
        method="POST",
        headers={
            "apikey": ANON,
            "Authorization": f"Bearer {token}",
            "Content-Type": content_type,
            "x-upsert": "true",
        },
    )
    try:
        with urllib.request.urlopen(r, timeout=15) as resp:
            return resp.status, resp.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as err:
        return err.code, err.read().decode("utf-8", "replace")


def main():
    admin_token = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("admin sign in", bool(admin_token))
    if not admin_token:
        sys.exit(finish())

    # Operator in drawing, operator in extrusion (other dept)
    op_draw_id, op_draw_email, op_draw_pw = admin_create_user(admin_token, "OPERATOR", "drawing")
    op_ext_id, op_ext_email, op_ext_pw = admin_create_user(admin_token, "OPERATOR", "extrusion")
    op_draw_tok = login(op_draw_email, op_draw_pw)
    op_ext_tok = login(op_ext_email, op_ext_pw)
    check("operators signed in", bool(op_draw_tok and op_ext_tok))
    if not (op_draw_tok and op_ext_tok):
        sys.exit(finish())

    # Pick a drawing machine
    s, machines = req("GET", "/rest/v1/machines?department=eq.drawing&select=id,code&limit=1", token=admin_token)
    check("found drawing machine", s == 200 and isinstance(machines, list) and len(machines) == 1, (s, machines))
    if not (s == 200 and machines):
        sys.exit(finish())
    machine_id = machines[0]["id"]

    # Create a breakdown WO as drawing operator
    wo_id = str(uuid.uuid4())
    s, d = rpc(
        "rpc_create_work_order",
        op_draw_tok,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_machine_id=machine_id,
        p_title="Photo & Comment E2E Test",
        p_description="Testing photo upload and comments",
        p_priority="high",
        p_type="breakdown",
    )
    check("create WO for photos/comments", s == 200, (s, d))

    # 1. Operator uploads photo to <wo>/photo-1.jpg then calls rpc_add_work_order_attachment
    photo_path = f"{wo_id}/photo-1.jpg"
    fake_jpeg = b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xff\xd9"
    s, body = upload_bytes(photo_path, fake_jpeg, op_draw_tok)
    check("storage upload photo", s in (200, 201), (s, body))

    cmd_id = str(uuid.uuid4())
    s, d = rpc(
        "rpc_add_work_order_attachment",
        op_draw_tok,
        p_command_id=cmd_id,
        p_wo_id=wo_id,
        p_storage_path=photo_path,
        p_kind="photo",
    )
    check("rpc_add_work_order_attachment succeeds", s == 200, (s, d))

    # Idempotent retry with same command_id
    s, d = rpc(
        "rpc_add_work_order_attachment",
        op_draw_tok,
        p_command_id=cmd_id,
        p_wo_id=wo_id,
        p_storage_path=photo_path,
        p_kind="photo",
    )
    check("rpc_add_work_order_attachment idempotent", s == 200, (s, d))

    # Listed for drawing operator
    s, rows = req("GET", f"/rest/v1/work_order_attachments?work_order_id=eq.{wo_id}&select=*", token=op_draw_tok)
    check(
        "drawing operator sees uploaded photo",
        s == 200 and isinstance(rows, list) and len(rows) == 1 and rows[0]["storage_path"] == photo_path,
        (s, rows),
    )

    # 2. Mismatched path prefix rejected
    s, d = rpc(
        "rpc_add_work_order_attachment",
        op_draw_tok,
        p_command_id=str(uuid.uuid4()),
        p_wo_id=wo_id,
        p_storage_path=f"{uuid.uuid4()}/wrong.jpg",
        p_kind="photo",
    )
    check("mismatched path prefix rejected", s >= 400, (s, d))

    # 3. Other-department operator cannot see the photo
    s, other_rows = req("GET", f"/rest/v1/work_order_attachments?work_order_id=eq.{wo_id}&select=*", token=op_ext_tok)
    check("other-dept operator cannot see attachment", s == 200 and other_rows == [], (s, other_rows))

    # 4. Comment insert by viewer OK
    s, c_created = req(
        "POST",
        "/rest/v1/work_order_comments",
        token=op_draw_tok,
        body={"work_order_id": wo_id, "body": "Checking bearing noise now"},
        headers={"Prefer": "return=representation"},
    )
    check(
        "viewer can insert comment",
        s == 201 and isinstance(c_created, list) and len(c_created) == 1,
        (s, c_created),
    )
    comment_id = c_created[0]["id"] if (s == 201 and isinstance(c_created, list) and c_created) else None

    # 5. Comment insert by unrelated operator rejected
    s, d = req(
        "POST",
        "/rest/v1/work_order_comments",
        token=op_ext_tok,
        body={"work_order_id": wo_id, "body": "Unauthorized comment"},
        headers={"Prefer": "return=representation"},
    )
    check("unrelated operator cannot insert comment", s in (401, 403), (s, d))

    # 6. Comment UPDATE rejected (append-only)
    if comment_id:
        s, d = req(
            "PATCH",
            f"/rest/v1/work_order_comments?id=eq.{comment_id}",
            token=op_draw_tok,
            body={"body": "Edited comment"},
            headers={"Prefer": "return=representation"},
        )
        check("comment UPDATE rejected", s >= 400 or d == [], (s, d))
        # Also verify via direct SQL (bypassing RLS) that the append-only trigger blocks UPDATE
        try:
            sql(f"UPDATE public.work_order_comments SET body = 'Admin edited' WHERE id = '{comment_id}';")
            trigger_blocked = False
        except Exception:
            trigger_blocked = True
        check("comment UPDATE blocked by immutability trigger even bypassing RLS", trigger_blocked)

    # 7. v_work_order_engagement counts
    s, eng = req("GET", f"/rest/v1/v_work_order_engagement?work_order_id=eq.{wo_id}&select=*", token=op_draw_tok)
    check(
        "v_work_order_engagement returns photo_count=1 comment_count=1",
        s == 200
        and isinstance(eng, list)
        and len(eng) == 1
        and eng[0]["photo_count"] == 1
        and eng[0]["comment_count"] == 1,
        (s, eng),
    )

    sys.exit(finish())


if __name__ == "__main__":
    main()
