-- Used by start-fresh.ps1. DELETES DATA. It removes every account except the admins named
-- in :keep, and everything recorded during the trial (reports and what hangs on them).
-- It keeps machines, departments, the store and its book, preventive plans, settings and
-- the admin log. One transaction: all of it or nothing.
--   psql -v ON_ERROR_STOP=1 -v keep='admin@example.com,0001' -f start-fresh.sql
BEGIN;
SELECT set_config('app.keep', lower(:'keep'), true) \g /dev/null

CREATE TEMP TABLE kept ON COMMIT DROP AS
SELECT u.id FROM public.user_profiles p JOIN auth.users u ON u.id = p.id
WHERE p.is_active AND upper(p.role) = 'ADMIN'
  AND (lower(u.email) = ANY (string_to_array(replace(current_setting('app.keep'), ' ', ''), ','))
       OR lower(coalesce(p.employee_code, '')) = ANY (string_to_array(replace(current_setting('app.keep'), ' ', ''), ',')));

DO $check$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM kept)
     OR (SELECT count(*) FROM kept) <> (SELECT count(DISTINCT x) FROM unnest(string_to_array(replace(current_setting('app.keep'), ' ', ''), ',')) x WHERE x <> '') THEN
    RAISE EXCEPTION 'Each admin to keep must be an active ADMIN account. Nothing was changed.';
  END IF;
END $check$;

-- The history tables refuse deletes through triggers; replica mode lets this one job through.
-- It also skips cascades, so the sweep at the end removes whatever hung on the deleted rows.
SET LOCAL session_replication_role = replica;

DELETE FROM public.work_orders;
DELETE FROM public.work_order_commands;
DELETE FROM private.work_order_counters;
UPDATE public.pm_schedule SET last_order_id = NULL, last_done_at = NULL, hours_from = now(), next_due = greatest(next_due, current_date);
DELETE FROM public.notifications;
DELETE FROM public.downtime_logs;
DELETE FROM public.machine_process_logs;
DELETE FROM public.machine_internal_stops;
DELETE FROM public.requests;
DELETE FROM public.facility_requests;
DELETE FROM public.shift_notes;
DELETE FROM public.attendance_days;
DELETE FROM public.report_mails;
DELETE FROM public.department_delegations;
DELETE FROM public.support_tickets;
DELETE FROM public.device_tokens;
DELETE FROM private.login_guard;
DELETE FROM private.phone_watch;
DELETE FROM private.whatsapp_log;
DELETE FROM storage.objects WHERE bucket_id IN ('work-order-attachments', 'request-files');
DELETE FROM public.user_profiles WHERE id NOT IN (SELECT id FROM kept);
DELETE FROM auth.refresh_tokens;
DELETE FROM auth.users WHERE id NOT IN (SELECT id FROM kept);
UPDATE public.machines SET status = 'running', updated_at = now() WHERE status NOT IN ('running', 'offline');

-- The same sweep as ORPHAN_SWEEP_SQL in deploy/factory/lib.sh. The admin log keeps its lines;
-- only the pointer to a deleted person is cleared, so a restore of this database still loads.
DO $sweep$
DECLARE f record; n bigint; changed bigint;
BEGIN
  FOR i IN 1..6 LOOP
    changed := 0;
    FOR f IN
      SELECT c.conrelid::regclass AS child, a.attname AS col, a.attnotnull AS must, c.confrelid::regclass AS parent, b.attname AS key
      FROM pg_constraint c
      JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
      JOIN pg_attribute b ON b.attrelid = c.confrelid AND b.attnum = c.confkey[1]
      JOIN pg_namespace s ON s.oid = c.connamespace
      WHERE c.contype = 'f' AND cardinality(c.conkey) = 1 AND s.nspname IN ('public', 'private', 'auth')
    LOOP
      IF f.must THEN
        EXECUTE format('DELETE FROM %s x WHERE NOT EXISTS (SELECT 1 FROM %s p WHERE p.%I = x.%I)', f.child, f.parent, f.key, f.col);
      ELSE
        EXECUTE format('UPDATE %s x SET %I = NULL WHERE x.%I IS NOT NULL AND NOT EXISTS (SELECT 1 FROM %s p WHERE p.%I = x.%I)', f.child, f.col, f.col, f.parent, f.key, f.col);
      END IF;
      GET DIAGNOSTICS n = ROW_COUNT;
      changed := changed + n;
    END LOOP;
    EXIT WHEN changed = 0;
  END LOOP;
END $sweep$;

COMMIT;
