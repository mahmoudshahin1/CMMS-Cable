#!/usr/bin/env bash
# Removes ONLY the data created by the automated e2e test suites from the
# LOCAL stack, so demos / training videos start from a clean factory:
#   * users e2e-*@test.local (created by factory/tests/*.py) and everything
#     they reported, were assigned, commented, uploaded or logged
#   * preventive plans named "E2E …" / "فحص اختبار …" and the work orders made from them
#   * spare parts coded E2E-P-… / UI-T-… and their lines in the stock book
# Real accounts (admin, operators, technicians, engineers) and seeded catalog
# data are never touched.
#
# Usage (from deploy/):
#   factory/cleanup-e2e.sh            dry run: prints what would be removed, changes nothing
#   factory/cleanup-e2e.sh --apply    deletes it (one transaction; rolls back on any error)
#
# Never run this against production.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

MODE="ROLLBACK"
[ "${1:-}" = "--apply" ] && MODE="COMMIT"

log "e2e cleanup — mode: $([ "$MODE" = COMMIT ] && echo APPLY || echo 'DRY RUN (nothing is changed)')"

docker exec -i "$DB_CONTAINER" psql -U postgres -d "${TARGET_DB:-postgres}" -v ON_ERROR_STOP=1 -q <<SQL
BEGIN;
-- The audit tables are append-only via triggers; replica mode lets this
-- maintenance job remove test rows. It also skips FK cascades, so every
-- child table is cleaned explicitly below, children first.
SET LOCAL session_replication_role = replica;

CREATE TEMP TABLE e2e_users ON COMMIT DROP AS
  SELECT id FROM auth.users WHERE email LIKE 'e2e-%@test.local';
CREATE TEMP TABLE e2e_templates ON COMMIT DROP AS
  SELECT id FROM public.pm_templates WHERE name_en LIKE 'E2E%' OR name_ar LIKE 'فحص اختبار%';
CREATE TEMP TABLE e2e_parts ON COMMIT DROP AS
  SELECT id FROM public.spare_parts WHERE part_code LIKE 'E2E-%' OR part_code LIKE 'UI-T-%';
CREATE TEMP TABLE e2e_wos ON COMMIT DROP AS
  SELECT id FROM public.work_orders
  WHERE reported_by IN (SELECT id FROM e2e_users)
     OR assigned_to_technician_id IN (SELECT id FROM e2e_users)
     OR pm_template_id IN (SELECT id FROM e2e_templates);

\echo
\echo '--- will remove ---'
SELECT 'e2e users' AS what, count(*) FROM e2e_users
UNION ALL SELECT 'e2e PM templates', count(*) FROM e2e_templates
UNION ALL SELECT 'e2e spare parts', count(*) FROM e2e_parts
UNION ALL SELECT 'work orders', count(*) FROM e2e_wos
UNION ALL SELECT 'support tickets', count(*) FROM public.support_tickets WHERE created_by IN (SELECT id FROM e2e_users)
UNION ALL SELECT 'downtime logs', count(*) FROM public.downtime_logs WHERE created_by IN (SELECT id FROM e2e_users) OR work_order_id IN (SELECT id FROM e2e_wos)
UNION ALL SELECT 'attachment objects', count(*) FROM storage.objects WHERE bucket_id = 'work-order-attachments' AND split_part(name, '/', 1) IN (SELECT id::text FROM e2e_wos);

-- children of the test work orders
DELETE FROM public.pm_readings            WHERE work_order_id IN (SELECT id FROM e2e_wos);
DELETE FROM public.work_order_comments    WHERE work_order_id IN (SELECT id FROM e2e_wos) OR author_id IN (SELECT id FROM e2e_users);
DELETE FROM public.work_order_attachments WHERE work_order_id IN (SELECT id FROM e2e_wos) OR uploaded_by IN (SELECT id FROM e2e_users);
DELETE FROM public.work_order_parts       WHERE work_order_id IN (SELECT id FROM e2e_wos) OR added_by IN (SELECT id FROM e2e_users);
DELETE FROM public.work_order_events      WHERE work_order_id IN (SELECT id FROM e2e_wos) OR actor_id IN (SELECT id FROM e2e_users);
DELETE FROM public.work_order_commands    WHERE work_order_id IN (SELECT id FROM e2e_wos) OR actor_id IN (SELECT id FROM e2e_users);
DELETE FROM public.downtime_logs          WHERE work_order_id IN (SELECT id FROM e2e_wos) OR created_by IN (SELECT id FROM e2e_users);
DELETE FROM storage.objects               WHERE bucket_id = 'work-order-attachments' AND split_part(name, '/', 1) IN (SELECT id::text FROM e2e_wos);
DELETE FROM public.flow_log               WHERE run_id IN (SELECT id FROM public.flow_runs WHERE subject_id IN (SELECT id FROM e2e_wos));
DELETE FROM public.flow_tasks             WHERE run_id IN (SELECT id FROM public.flow_runs WHERE subject_id IN (SELECT id FROM e2e_wos));
DELETE FROM public.flow_runs              WHERE subject_id IN (SELECT id FROM e2e_wos);
DELETE FROM public.work_orders            WHERE id IN (SELECT id FROM e2e_wos);
DELETE FROM public.stock_movements        WHERE spare_part_id IN (SELECT id FROM e2e_parts) OR work_order_id IN (SELECT id FROM e2e_wos);
DELETE FROM public.spare_parts            WHERE id IN (SELECT id FROM e2e_parts);
DELETE FROM public.pm_template_items      WHERE template_id IN (SELECT id FROM e2e_templates);
DELETE FROM public.pm_templates           WHERE id IN (SELECT id FROM e2e_templates);

-- other rows that belong to the test users
DELETE FROM public.support_tickets        WHERE created_by IN (SELECT id FROM e2e_users) OR guest_name LIKE 'E2E%';
DELETE FROM public.machine_internal_stops WHERE created_by IN (SELECT id FROM e2e_users);
UPDATE public.support_tickets   SET replied_by = NULL WHERE replied_by IN (SELECT id FROM e2e_users);
DELETE FROM public.machine_process_logs   WHERE operator_id IN (SELECT id FROM e2e_users);
DELETE FROM public.device_tokens          WHERE user_id IN (SELECT id FROM e2e_users);
DELETE FROM public.admin_audit_log        WHERE actor_id IN (SELECT id FROM e2e_users) OR target_user_id IN (SELECT id FROM e2e_users);
UPDATE public.work_orders SET assigned_by_supervisor_id = NULL WHERE assigned_by_supervisor_id IN (SELECT id FROM e2e_users);
UPDATE public.work_orders SET closed_by = NULL               WHERE closed_by IN (SELECT id FROM e2e_users);
UPDATE public.user_profiles SET updated_by = NULL            WHERE updated_by IN (SELECT id FROM e2e_users);
DELETE FROM public.user_profiles WHERE id IN (SELECT id FROM e2e_users);
DELETE FROM auth.identities      WHERE user_id IN (SELECT id FROM e2e_users);
DELETE FROM auth.sessions        WHERE user_id IN (SELECT id FROM e2e_users);
DELETE FROM auth.one_time_tokens WHERE user_id IN (SELECT id FROM e2e_users);
DELETE FROM auth.mfa_factors     WHERE user_id IN (SELECT id FROM e2e_users);
DELETE FROM auth.refresh_tokens  WHERE user_id IN (SELECT id::text FROM e2e_users);
DELETE FROM auth.users           WHERE id IN (SELECT id FROM e2e_users);

-- everything else that hung on what was just removed
$ORPHAN_SWEEP_SQL

-- machines the tests left "down" with nothing open on them any more go back to running
UPDATE public.machines m SET status = 'running', updated_at = now()
WHERE m.status IN ('downtimeMaintenance', 'underRepair', 'downtimeProcess', 'down')
  AND NOT EXISTS (SELECT 1 FROM public.work_orders w WHERE w.machine_id = m.id AND w.status IN ('open','assigned','inProgress','pendingParts'))
  AND NOT EXISTS (SELECT 1 FROM public.downtime_logs d WHERE d.machine_id = m.id AND d.ended_at IS NULL);

\echo
\echo '--- after (inside the transaction) ---'
SELECT 'users left' AS what, count(*) FROM auth.users
UNION ALL SELECT 'work orders left', count(*) FROM public.work_orders
UNION ALL SELECT 'machines not running', count(*) FROM public.machines WHERE status <> 'running' AND status <> 'idle';

$MODE;
SQL

if [ "$MODE" = COMMIT ]; then
  log "e2e test data removed (attachment files may remain on the storage volume as unreferenced blobs)"
else
  log "dry run only — re-run with --apply to delete"
fi
