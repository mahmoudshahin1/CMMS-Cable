-- Down migration for 20261214000003_enforce_must_change_password.sql

DROP TRIGGER IF EXISTS trg_wo_block_must_change_pw ON public.work_orders;
DROP TRIGGER IF EXISTS trg_del_block_must_change_pw ON public.department_delegations;
DROP TRIGGER IF EXISTS trg_dt_block_must_change_pw ON public.downtime_logs;
DROP FUNCTION IF EXISTS private.trg_block_must_change_password();

DO $$
DECLARE
  v_tbl TEXT;
  v_tables TEXT[] := ARRAY[
    'work_orders',
    'work_order_events',
    'work_order_parts',
    'work_order_attachments',
    'work_order_comments',
    'machines',
    'downtime_logs',
    'spare_parts',
    'machine_bom',
    'pm_templates',
    'pm_template_items',
    'pm_readings',
    'department_delegations',
    'support_tickets'
  ];
BEGIN
  FOREACH v_tbl IN ARRAY v_tables LOOP
    EXECUTE format('DROP POLICY IF EXISTS block_until_password_changed ON public.%I', v_tbl);
  END LOOP;
END $$;

DROP TRIGGER IF EXISTS trg_capture_initial_pw_hash ON public.user_profiles;
DROP FUNCTION IF EXISTS private.capture_initial_password_hash();
DROP TABLE IF EXISTS private.password_change_locks;
DROP FUNCTION IF EXISTS public.rpc_clear_must_change_password();
DROP FUNCTION IF EXISTS private.assert_password_changed();
DROP FUNCTION IF EXISTS private.must_change_password();

NOTIFY pgrst, 'reload schema';
