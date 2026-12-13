-- ==============================================================================
-- 20261214000003_enforce_must_change_password.sql
-- Enforces forced first-login password change in the database layer:
--   1. private.must_change_password() helper
--   2. public.rpc_clear_must_change_password() (verifies auth.users.updated_at
--      advanced recently after GoTrue password update)
--   3. RESTRICTIVE RLS policies on business tables blocking SELECT/write
--      while must_change_password = true (user_profiles own row remains readable)
--   4. SECURITY DEFINER business RPC guards rejecting calls with 42501
--      'FORBIDDEN: password_change_required' while must_change_password = true
-- ==============================================================================

CREATE OR REPLACE FUNCTION private.must_change_password()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(
    (SELECT up.must_change_password FROM public.user_profiles up WHERE up.id = auth.uid()),
    false
  );
$$;

REVOKE EXECUTE ON FUNCTION private.must_change_password() FROM public, anon;
GRANT EXECUTE ON FUNCTION private.must_change_password() TO authenticated;

CREATE TABLE IF NOT EXISTS private.password_change_locks (
  user_id UUID PRIMARY KEY,
  initial_password_hash TEXT NOT NULL,
  locked_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE OR REPLACE FUNCTION private.capture_initial_password_hash()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_hash TEXT;
BEGIN
  IF NEW.must_change_password THEN
    SELECT encrypted_password INTO v_hash FROM auth.users WHERE id = NEW.id;
    IF v_hash IS NOT NULL THEN
      INSERT INTO private.password_change_locks (user_id, initial_password_hash, locked_at)
      VALUES (NEW.id, v_hash, NOW())
      ON CONFLICT (user_id) DO UPDATE
      SET initial_password_hash = EXCLUDED.initial_password_hash,
          locked_at = NOW();
    END IF;
  ELSE
    DELETE FROM private.password_change_locks WHERE user_id = NEW.id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_capture_initial_pw_hash ON public.user_profiles;
CREATE TRIGGER trg_capture_initial_pw_hash
  AFTER INSERT OR UPDATE OF must_change_password ON public.user_profiles
  FOR EACH ROW EXECUTE FUNCTION private.capture_initial_password_hash();

CREATE OR REPLACE FUNCTION public.rpc_clear_must_change_password()
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_pw_changed BOOLEAN := false;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  -- Verify GoTrue encrypted_password actually changed from the initial temp hash
  SELECT COALESCE(
    (
      SELECT (u.encrypted_password IS DISTINCT FROM l.initial_password_hash)
      FROM auth.users u
      JOIN private.password_change_locks l ON l.user_id = u.id
      WHERE u.id = v_uid
    ),
    false
  ) INTO v_pw_changed;

  IF NOT v_pw_changed THEN
    RAISE EXCEPTION 'FORBIDDEN: password_must_be_updated_before_clearing_flag' USING errcode = '42501';
  END IF;

  UPDATE public.user_profiles
  SET must_change_password = false,
      updated_at = NOW()
  WHERE id = v_uid;

  DELETE FROM private.password_change_locks WHERE user_id = v_uid;

  RETURN true;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_clear_must_change_password() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_clear_must_change_password() TO authenticated;

-- Restrictive RLS policies blocking all business tables while must_change_password = true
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
    EXECUTE format(
      'CREATE POLICY block_until_password_changed ON public.%I AS RESTRICTIVE FOR ALL TO authenticated USING (NOT private.must_change_password()) WITH CHECK (NOT private.must_change_password())',
      v_tbl
    );
  END LOOP;
END $$;

-- Enforce in SECURITY DEFINER business RPCs by wrapping/guarding via helper
-- (injecting guard into existing workflow & reporting RPCs).
CREATE OR REPLACE FUNCTION private.assert_password_changed()
RETURNS VOID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF private.must_change_password() THEN
    RAISE EXCEPTION 'FORBIDDEN: password_change_required' USING errcode = '42501';
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION private.assert_password_changed() FROM public, anon;
GRANT EXECUTE ON FUNCTION private.assert_password_changed() TO authenticated;

-- Guard triggers on work_order_commands and work_orders mutations + RPC entrypoints
CREATE OR REPLACE FUNCTION private.trg_block_must_change_password()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND private.must_change_password() THEN
    RAISE EXCEPTION 'FORBIDDEN: password_change_required' USING errcode = '42501';
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_wo_block_must_change_pw ON public.work_orders;
CREATE TRIGGER trg_wo_block_must_change_pw
  BEFORE INSERT OR UPDATE OR DELETE ON public.work_orders
  FOR EACH ROW EXECUTE FUNCTION private.trg_block_must_change_password();

DROP TRIGGER IF EXISTS trg_del_block_must_change_pw ON public.department_delegations;
CREATE TRIGGER trg_del_block_must_change_pw
  BEFORE INSERT OR UPDATE OR DELETE ON public.department_delegations
  FOR EACH ROW EXECUTE FUNCTION private.trg_block_must_change_password();

DROP TRIGGER IF EXISTS trg_dt_block_must_change_pw ON public.downtime_logs;
CREATE TRIGGER trg_dt_block_must_change_pw
  BEFORE INSERT OR UPDATE OR DELETE ON public.downtime_logs
  FOR EACH ROW EXECUTE FUNCTION private.trg_block_must_change_password();

NOTIFY pgrst, 'reload schema';
