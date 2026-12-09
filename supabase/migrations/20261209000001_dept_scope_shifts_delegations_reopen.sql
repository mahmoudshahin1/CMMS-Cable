-- ==============================================================================
-- 20261209000001_dept_scope_shifts_delegations_reopen.sql
--   - Multi-department support per account (user_profiles.extra_departments)
--   - Foreign key machines.department -> factory_departments(code)
--   - Temporary department delegations (department_delegations + grant/revoke RPCs)
--   - Automatic Africa/Cairo shift + is_cover tracking on work_order_events
--   - Reopen closed work order RPC (rpc_reopen_work_order) preserving close history
--   - Updated create/close/reject RPCs respecting multi-dept + delegations
-- ==============================================================================

-- 1. Multi-department support on user_profiles
ALTER TABLE public.user_profiles
  ADD COLUMN IF NOT EXISTS extra_departments TEXT[] NOT NULL DEFAULT '{}'::text[];

-- 2. Enforce machines.department against factory_departments
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'fk_machines_department'
  ) THEN
    ALTER TABLE public.machines
      ADD CONSTRAINT fk_machines_department
      FOREIGN KEY (department) REFERENCES public.factory_departments(code)
      ON UPDATE CASCADE;
  END IF;
END $$;

-- 3. Temporary department delegations
CREATE TABLE IF NOT EXISTS public.department_delegations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  delegate_user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  department TEXT NOT NULL REFERENCES public.factory_departments(code),
  starts_at TIMESTAMPTZ NOT NULL,
  ends_at TIMESTAMPTZ NOT NULL,
  reason TEXT,
  created_by UUID NOT NULL REFERENCES auth.users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  revoked_at TIMESTAMPTZ,
  revoked_by UUID REFERENCES auth.users(id),
  CONSTRAINT chk_delegation_window CHECK (ends_at > starts_at)
);

CREATE INDEX IF NOT EXISTS idx_dept_delegations_active
  ON public.department_delegations (delegate_user_id, department, starts_at, ends_at)
  WHERE revoked_at IS NULL;

ALTER TABLE public.department_delegations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS dd_select ON public.department_delegations;
CREATE POLICY dd_select ON public.department_delegations
  FOR SELECT TO authenticated
  USING (
    private.is_admin()
    OR upper(coalesce(private.current_app_role(), '')) = 'PLANT_MANAGER'
    OR delegate_user_id = auth.uid()
  );

-- 4. Ownership & cover helpers
CREATE OR REPLACE FUNCTION private.user_owns_department(
  p_user_id UUID,
  p_dept TEXT
) RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_profiles up
    WHERE up.id = p_user_id
      AND up.is_active
      AND (
        up.department = p_dept
        OR p_dept = ANY(up.extra_departments)
      )
  ) OR EXISTS (
    SELECT 1
    FROM public.department_delegations d
    WHERE d.delegate_user_id = p_user_id
      AND d.department = p_dept
      AND d.revoked_at IS NULL
      AND NOW() >= d.starts_at
      AND NOW() < d.ends_at
  );
$$;

CREATE OR REPLACE FUNCTION private.is_acting_as_cover(
  p_user_id UUID,
  p_dept TEXT
) RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT NOT EXISTS (
    SELECT 1
    FROM public.user_profiles up
    WHERE up.id = p_user_id
      AND (
        up.department = p_dept
        OR p_dept = ANY(up.extra_departments)
      )
  ) AND EXISTS (
    SELECT 1
    FROM public.department_delegations d
    WHERE d.delegate_user_id = p_user_id
      AND d.department = p_dept
      AND d.revoked_at IS NULL
      AND NOW() >= d.starts_at
      AND NOW() < d.ends_at
  );
$$;

REVOKE EXECUTE ON FUNCTION private.user_owns_department(UUID, TEXT) FROM public, anon;
REVOKE EXECUTE ON FUNCTION private.is_acting_as_cover(UUID, TEXT) FROM public, anon;
GRANT EXECUTE ON FUNCTION private.user_owns_department(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_acting_as_cover(UUID, TEXT) TO authenticated;

-- 5. Shift calculation & event columns (shift + is_cover)
CREATE OR REPLACE FUNCTION private.cairo_shift_at(p_ts TIMESTAMPTZ DEFAULT NOW())
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_local TIMESTAMP := coalesce(p_ts, NOW()) AT TIME ZONE 'Africa/Cairo';
  v_mins INT := EXTRACT(HOUR FROM v_local)::int * 60 + EXTRACT(MINUTE FROM v_local)::int;
BEGIN
  IF v_mins >= 450 AND v_mins < 930 THEN
    RETURN 'shift1';
  ELSIF v_mins >= 930 AND v_mins < 1410 THEN
    RETURN 'shift2';
  ELSE
    RETURN 'shift3';
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION private.cairo_shift_at(TIMESTAMPTZ) FROM public, anon;
GRANT EXECUTE ON FUNCTION private.cairo_shift_at(TIMESTAMPTZ) TO authenticated;

ALTER TABLE public.work_order_events
  ADD COLUMN IF NOT EXISTS shift TEXT,
  ADD COLUMN IF NOT EXISTS is_cover BOOLEAN NOT NULL DEFAULT FALSE;

CREATE OR REPLACE FUNCTION public.set_wo_event_shift()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.shift IS NULL THEN
    NEW.shift := private.cairo_shift_at(coalesce(NEW.received_at, NEW.occurred_at, NOW()));
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_wo_events_shift ON public.work_order_events;
CREATE TRIGGER trg_wo_events_shift
  BEFORE INSERT ON public.work_order_events
  FOR EACH ROW
  EXECUTE FUNCTION public.set_wo_event_shift();

-- 6. Admin delegation grant/revoke RPCs
CREATE OR REPLACE FUNCTION public.rpc_grant_department_delegation(
  p_delegate_user_id UUID,
  p_department TEXT,
  p_starts_at TIMESTAMPTZ,
  p_ends_at TIMESTAMPTZ,
  p_reason TEXT DEFAULT NULL
) RETURNS public.department_delegations
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_row public.department_delegations;
BEGIN
  IF v_caller_id IS NULL OR NOT private.is_admin() THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501';
  END IF;

  IF p_starts_at IS NULL OR p_ends_at IS NULL OR p_ends_at <= p_starts_at THEN
    RAISE EXCEPTION 'VALIDATION: ends_at must be strictly after starts_at' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.factory_departments WHERE code = p_department) THEN
    RAISE EXCEPTION 'VALIDATION: unknown department %', p_department USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.user_profiles WHERE id = p_delegate_user_id AND is_active) THEN
    RAISE EXCEPTION 'NOT_FOUND: active user % not found', p_delegate_user_id USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO public.department_delegations (
    delegate_user_id, department, starts_at, ends_at, reason, created_by
  ) VALUES (
    p_delegate_user_id, p_department, p_starts_at, p_ends_at, nullif(trim(p_reason), ''), v_caller_id
  )
  RETURNING * INTO v_row;

  INSERT INTO public.admin_audit_log (actor_id, action, target_user_id, details)
  VALUES (
    v_caller_id,
    'grant_delegation',
    p_delegate_user_id,
    jsonb_build_object(
      'delegation_id', v_row.id,
      'department', p_department,
      'starts_at', p_starts_at,
      'ends_at', p_ends_at,
      'reason', v_row.reason
    )
  );

  RETURN v_row;
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_revoke_department_delegation(
  p_delegation_id UUID
) RETURNS public.department_delegations
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_row public.department_delegations;
BEGIN
  IF v_caller_id IS NULL OR NOT private.is_admin() THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501';
  END IF;

  UPDATE public.department_delegations
  SET revoked_at = NOW(),
      revoked_by = v_caller_id
  WHERE id = p_delegation_id
    AND revoked_at IS NULL
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: active delegation % not found', p_delegation_id USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO public.admin_audit_log (actor_id, action, target_user_id, details)
  VALUES (
    v_caller_id,
    'revoke_delegation',
    v_row.delegate_user_id,
    jsonb_build_object('delegation_id', v_row.id, 'department', v_row.department)
  );

  RETURN v_row;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_grant_department_delegation(UUID, TEXT, TIMESTAMPTZ, TIMESTAMPTZ, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.rpc_revoke_department_delegation(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_grant_department_delegation(UUID, TEXT, TIMESTAMPTZ, TIMESTAMPTZ, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_revoke_department_delegation(UUID) TO authenticated;

-- 7. Update admin_apply_profile to support optional extra_departments
DROP FUNCTION IF EXISTS private.admin_apply_profile(
  UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT
);

CREATE OR REPLACE FUNCTION private.admin_apply_profile(
  p_actor_id UUID,
  p_user_id UUID,
  p_email TEXT,
  p_full_name TEXT,
  p_role TEXT,
  p_department TEXT,
  p_specialty TEXT,
  p_employee_code TEXT,
  p_is_active BOOLEAN,
  p_action TEXT,
  p_extra_departments TEXT[] DEFAULT NULL
)
RETURNS public.user_profiles
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_existing public.user_profiles;
  v_result public.user_profiles;
  v_new_role TEXT;
  v_new_dept TEXT;
  v_new_extra TEXT[];
  v_new_active BOOLEAN;
  v_other_admins INT;
  v_d TEXT;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.user_profiles
    WHERE id = p_actor_id AND is_active AND upper(role) = 'ADMIN'
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_existing FROM public.user_profiles WHERE id = p_user_id;

  v_new_role := upper(coalesce(nullif(trim(p_role), ''), v_existing.role, 'OPERATOR'));
  v_new_active := coalesce(p_is_active, v_existing.is_active, TRUE);

  IF p_department IS NULL THEN
    v_new_dept := v_existing.department;
  ELSIF trim(p_department) = '' THEN
    v_new_dept := NULL;
  ELSE
    v_new_dept := trim(p_department);
  END IF;

  IF p_extra_departments IS NULL THEN
    v_new_extra := coalesce(v_existing.extra_departments, '{}'::text[]);
  ELSE
    SELECT coalesce(array_agg(DISTINCT trim(d)), '{}'::text[])
    INTO v_new_extra
    FROM unnest(p_extra_departments) AS d
    WHERE nullif(trim(d), '') IS NOT NULL
      AND trim(d) IS DISTINCT FROM v_new_dept;
  END IF;

  IF v_new_dept IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.factory_departments WHERE code = v_new_dept
  ) THEN
    RAISE EXCEPTION 'VALIDATION: unknown department %', v_new_dept USING ERRCODE = '22023';
  END IF;

  FOREACH v_d IN ARRAY v_new_extra LOOP
    IF NOT EXISTS (SELECT 1 FROM public.factory_departments WHERE code = v_d) THEN
      RAISE EXCEPTION 'VALIDATION: unknown department %', v_d USING ERRCODE = '22023';
    END IF;
  END LOOP;

  IF v_new_role IN ('PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'OPERATOR')
     AND v_new_dept IS NULL THEN
    RAISE EXCEPTION 'VALIDATION: department is required for role %', v_new_role USING ERRCODE = '22023';
  END IF;

  IF v_existing.id IS NULL AND nullif(trim(p_full_name), '') IS NULL THEN
    RAISE EXCEPTION 'VALIDATION: full_name required' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.factory_roles WHERE code = v_new_role) THEN
    RAISE EXCEPTION 'VALIDATION: unknown role %', v_new_role USING ERRCODE = '22023';
  END IF;

  IF v_existing.id IS NOT NULL
     AND upper(v_existing.role) = 'ADMIN'
     AND (v_new_role <> 'ADMIN' OR NOT v_new_active) THEN
    SELECT count(*) INTO v_other_admins
    FROM public.user_profiles
    WHERE upper(role) = 'ADMIN' AND is_active AND id <> p_user_id;
    IF v_other_admins = 0 THEN
      RAISE EXCEPTION 'SELF_LOCKOUT: cannot remove last active admin' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO public.user_profiles AS up
    (id, email, full_name, role, department, extra_departments, specialty, employee_code,
     is_active, updated_at, updated_by)
  VALUES
    (p_user_id, coalesce(p_email, v_existing.email),
     coalesce(nullif(trim(p_full_name), ''), v_existing.full_name), v_new_role,
     v_new_dept, v_new_extra, nullif(trim(p_specialty), ''),
     nullif(trim(p_employee_code), ''), v_new_active, NOW(), p_actor_id)
  ON CONFLICT (id) DO UPDATE SET
    email = coalesce(EXCLUDED.email, up.email),
    full_name = coalesce(nullif(trim(p_full_name), ''), up.full_name),
    role = v_new_role,
    department = CASE WHEN p_department IS NULL THEN up.department ELSE v_new_dept END,
    extra_departments = CASE WHEN p_extra_departments IS NULL THEN up.extra_departments ELSE v_new_extra END,
    specialty = CASE WHEN p_specialty IS NULL THEN up.specialty ELSE nullif(trim(p_specialty), '') END,
    employee_code = CASE WHEN p_employee_code IS NULL THEN up.employee_code ELSE nullif(trim(p_employee_code), '') END,
    is_active = v_new_active,
    updated_at = NOW(),
    updated_by = p_actor_id
  RETURNING * INTO v_result;

  INSERT INTO public.admin_audit_log (actor_id, action, target_user_id, details)
  VALUES (
    p_actor_id, p_action, p_user_id,
    jsonb_build_object(
      'before', CASE WHEN v_existing.id IS NULL THEN NULL
                     ELSE jsonb_build_object('role', v_existing.role,
                       'department', v_existing.department,
                       'extra_departments', v_existing.extra_departments,
                       'is_active', v_existing.is_active) END,
      'after', jsonb_build_object('role', v_result.role,
        'department', v_result.department,
        'extra_departments', v_result.extra_departments,
        'is_active', v_result.is_active)
    )
  );

  RETURN v_result;
END;
$$;

-- 8. Update rpc_create_work_order: multi-dept + delegation + is_cover
CREATE OR REPLACE FUNCTION public.rpc_create_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_title TEXT,
  p_description TEXT,
  p_machine_id TEXT,
  p_type TEXT,
  p_priority TEXT,
  p_voice_note_url TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW(),
  p_failure_categories TEXT[] DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_cats TEXT[] := '{}'::text[];
  v_is_cover BOOLEAN := FALSE;
BEGIN
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  SELECT department INTO v_machine_dept FROM public.machines WHERE id = p_machine_id;
  IF v_machine_dept IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Machine % does not exist', p_machine_id USING errcode = 'P0002';
  END IF;

  IF upper(coalesce(v_role, '')) = 'OPERATOR' OR private.is_production_side() THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: Production users can only report for their own or delegated department machines'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  ELSIF NOT (
    private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Role % cannot create work orders', v_role USING errcode = '42501';
  END IF;

  IF p_failure_categories IS NOT NULL THEN
    SELECT COALESCE(array_agg(DISTINCT lower(trim(c))), '{}'::text[])
    INTO v_cats
    FROM unnest(p_failure_categories) AS c
    WHERE nullif(trim(c), '') IS NOT NULL;
  END IF;

  IF NOT private.are_valid_failure_categories(v_cats) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_category' USING errcode = 'P0001';
  END IF;

  IF p_type = 'breakdown'
     AND private.is_production_side()
     AND coalesce(array_length(v_cats, 1), 0) = 0 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: failure_categories_required' USING errcode = 'P0001';
  END IF;

  INSERT INTO public.work_orders (
    id, title, description, machine_id, type, status, priority,
    reported_by, created_at, version, updated_at, voice_note_url, failure_categories
  ) VALUES (
    p_wo_id, p_title, p_description, p_machine_id, p_type, 'open', p_priority,
    v_caller_id, v_server_time, 1, v_server_time, p_voice_note_url, v_cats
  );

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPORTED', v_caller_id,
    p_occurred_at, v_server_time, NULL, 'open',
    jsonb_build_object(
      'title', p_title,
      'type', p_type,
      'priority', p_priority,
      'voice_note_url', p_voice_note_url,
      'failure_categories', v_cats,
      'is_cover', v_is_cover
    ),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CREATE_WORK_ORDER', v_caller_id,
    p_occurred_at, v_server_time, v_result
  );
  RETURN v_result;
END;
$$;

-- 9. Update rpc_close_work_order: multi-dept + delegation + is_cover + maintenance supervisor allowed
CREATE OR REPLACE FUNCTION public.rpc_close_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_comments TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW()
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_is_cover BOOLEAN := FALSE;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  IF NOT (
    private.is_production_side()
    OR private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Supervisors or Engineers can approve and close work orders'
      USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  v_machine_dept := private.machine_department(v_current_wo.machine_id);

  IF private.is_production_side() THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: department_mismatch - Production can only close work orders in their own or delegated department'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  END IF;

  IF v_caller_id = v_current_wo.assigned_to_technician_id THEN
    RAISE EXCEPTION 'FORBIDDEN: reviewer_must_differ - Assignee cannot close their own work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;

  IF v_current_wo.status NOT IN ('verified', 'completed') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot close ticket in status % (must be verified or completed)', v_current_wo.status
      USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'verifiedClosed',
      closed_by = v_caller_id,
      closed_at = COALESCE(closed_at, v_server_time),
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'CLOSED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'verifiedClosed',
    jsonb_build_object('comments', p_comments, 'is_cover', v_is_cover),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CLOSE_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;

-- 10. Reopen closed work order RPC (appends history, preserves original close)
CREATE OR REPLACE FUNCTION public.rpc_reopen_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_reason TEXT,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW()
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_is_cover BOOLEAN := FALSE;
  v_clean_reason TEXT := nullif(trim(coalesce(p_reason, '')), '');
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  IF v_clean_reason IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: reopen reason is required' USING errcode = 'P0001';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  IF NOT (
    private.is_production_side()
    OR private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Supervisors or Engineers can reopen work orders'
      USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  v_machine_dept := private.machine_department(v_current_wo.machine_id);

  IF private.is_production_side() THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: department_mismatch - Production can only reopen work orders in their own or delegated department'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;

  IF v_current_wo.status <> 'verifiedClosed' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Only verifiedClosed work orders can be reopened (current: %)', v_current_wo.status
      USING errcode = 'P0001';
  END IF;

  -- Preserve original closed_at / closed_by on the row AND in the immutable CLOSED event
  UPDATE public.work_orders
  SET status = 'open',
      review_note = v_clean_reason,
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REOPENED', v_caller_id,
    p_occurred_at, v_server_time, 'verifiedClosed', 'open',
    jsonb_build_object(
      'reason', v_clean_reason,
      'previous_closed_at', v_current_wo.closed_at,
      'previous_closed_by', v_current_wo.closed_by,
      'is_cover', v_is_cover
    ),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'REOPEN_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_reopen_work_order(UUID, UUID, INT, TEXT, TEXT, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_reopen_work_order(UUID, UUID, INT, TEXT, TEXT, TEXT, TIMESTAMPTZ) TO authenticated;

-- 11. Update rpc_reject_completion: multi-dept + delegation + is_cover
CREATE OR REPLACE FUNCTION public.rpc_reject_completion(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_reason TEXT,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW()
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
  v_is_cover BOOLEAN := FALSE;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  IF NOT (
    private.is_production_side()
    OR private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Supervisors or Engineers can reject repair completion'
      USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_reason IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: reason_required' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  v_machine_dept := private.machine_department(v_current_wo.machine_id);

  IF private.is_production_side() THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: department_mismatch - Production can only reject work orders in their own or delegated department'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  END IF;

  IF v_caller_id = v_current_wo.assigned_to_technician_id THEN
    RAISE EXCEPTION 'FORBIDDEN: reviewer_must_differ - Assignee cannot reject their own work order' USING errcode = '42501';
  END IF;
  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;
  IF v_current_wo.status NOT IN ('completed', 'verified') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot reject completion from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'inProgress',
      review_note = v_reason,
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'COMPLETION_REJECTED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'inProgress',
    jsonb_build_object('reason', v_reason, 'is_cover', v_is_cover),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'REJECT_COMPLETION', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;

NOTIFY pgrst, 'reload schema';
