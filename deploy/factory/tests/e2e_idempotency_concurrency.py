"""Regression test for concurrent duplicate p_command_id idempotency (pg_advisory_xact_lock).

Usage (from deploy/):
  CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... python factory/tests/e2e_idempotency_concurrency.py
"""
import concurrent.futures
import sys
import uuid

from lib_http import ADMIN_EMAIL, ADMIN_PASSWORD, check, finish, login, rpc, sql


def main():
    admin_tok = login(ADMIN_EMAIL, ADMIN_PASSWORD)
    check("setup: admin signed in", bool(admin_tok))
    if not admin_tok:
        return finish()

    draw_m = sql("SELECT id FROM public.machines WHERE department = 'drawing' LIMIT 1;").strip()
    cmd_id = str(uuid.uuid4())
    wo_id = str(uuid.uuid4())

    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=10) as ex:
            futs = [
                ex.submit(
                    rpc,
                    "rpc_create_work_order",
                    admin_tok,
                    p_command_id=cmd_id,
                    p_wo_id=wo_id,
                    p_title="Concurrent Idempotency Test",
                    p_description="10 parallel identical commands",
                    p_machine_id=draw_m,
                    p_type="breakdown",
                    p_priority="low",
                    p_breakdown_type="mechanical",
                )
                for _ in range(10)
            ]
            results = [f.result() for f in concurrent.futures.as_completed(futs)]

        statuses = [s for s, _ in results]
        ids = {d.get("id") for _, d in results if isinstance(d, dict)}
        row_cnt = int(sql(f"SELECT count(*) FROM public.work_orders WHERE id = '{wo_id}';").strip())
        check(
            "concurrent duplicate command_id: 10/10 HTTP 200, same WO returned, exactly 1 row created",
            all(s == 200 for s in statuses) and ids == {wo_id} and row_cnt == 1,
            (statuses, ids, row_cnt),
        )
    finally:
        sql(
            f"BEGIN; "
            f"ALTER TABLE public.work_order_commands DISABLE TRIGGER trg_wo_commands_immutable; "
            f"ALTER TABLE public.work_order_events DISABLE TRIGGER trg_wo_events_immutable; "
            f"DELETE FROM public.work_order_specialty_tracks WHERE work_order_id = '{wo_id}'; "
            f"DELETE FROM public.work_order_commands WHERE work_order_id = '{wo_id}'; "
            f"DELETE FROM public.work_order_events WHERE work_order_id = '{wo_id}'; "
            f"DELETE FROM public.work_orders WHERE id = '{wo_id}'; "
            f"ALTER TABLE public.work_order_commands ENABLE TRIGGER trg_wo_commands_immutable; "
            f"ALTER TABLE public.work_order_events ENABLE TRIGGER trg_wo_events_immutable; "
            f"COMMIT;"
        )

    return finish()


if __name__ == "__main__":
    sys.exit(main())
