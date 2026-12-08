-- ==============================================================================
-- 20261208000001_dept_roles_and_catalog.sql
-- Phase 1 (1.1, 1.2, 1.3):
--   1.1 Seed PRODUCTION_ENGINEER and MAINTENANCE_ENGINEER into factory_roles,
--       add private.is_production_side(), private.is_maintenance_lead(),
--       and private.is_maintenance_assignee_role(TEXT).
--   1.2 Enforce department catalog & required department in admin_apply_profile.
--   1.3 Update RLS SELECT/INSERT/UPDATE policies and can_view_work_order() for
--       PRODUCTION_ENGINEER and MAINTENANCE_ENGINEER.
-- ==============================================================================

-- 1.1 Seed new roles into public.factory_roles (idempotent)
INSERT INTO public.factory_roles (code, name_en, name_ar, web_access)
VALUES
  ('PRODUCTION_ENGINEER',  'Production Engineer',  'مهندس إنتاج',  TRUE),
  ('MAINTENANCE_ENGINEER', 'Maintenance Engineer', 'مهندس صيانة',  TRUE)
ON CONFLICT (code) DO UPDATE
SET name_en    = EXCLUDED.name_en,
    name_ar    = EXCLUDED.name_ar,
    web_access = EXCLUDED.web_access;

-- Role helper functions
CREATE OR REPLACE FUNCTION private.is_production_side()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT upper(coalesce(private.current_app_role(), ''))
         IN ('PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER');
$$;

CREATE OR REPLACE FUNCTION private.is_maintenance_lead()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT upper(coalesce(private.current_app_role(), ''))
         IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER');
$$;

CREATE OR REPLACE FUNCTION private.is_maintenance_assignee_role(p_role TEXT)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT upper(coalesce(p_role, ''))
         IN ('TECHNICIAN', 'MAINTENANCE_TECH',
             'SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER');
$$;

REVOKE EXECUTE ON FUNCTION private.is_production_side() FROM public, anon;
REVOKE EXECUTE ON FUNCTION private.is_maintenance_lead() FROM public, anon;
REVOKE EXECUTE ON FUNCTION private.is_maintenance_assignee_role(TEXT) FROM public, anon;
GRANT EXECUTE ON FUNCTION private.is_production_side() TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_maintenance_lead() TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_maintenance_assignee_role(TEXT) TO authenticated;

-- 1.2 Enforce department catalog integrity & required departments in admin_apply_profile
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
  p_action TEXT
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
  v_new_active BOOLEAN;
  v_other_admins INT;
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
  ELSE
    v_new_dept := nullif(trim(p_department), '');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.factory_roles WHERE code = v_new_role) THEN
    RAISE EXCEPTION 'VALIDATION: unknown role %', v_new_role USING ERRCODE = '22023';
  END IF;

  IF v_new_dept IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.factory_departments WHERE code = v_new_dept
  ) THEN
    RAISE EXCEPTION 'VALIDATION: unknown department %', v_new_dept USING ERRCODE = '22023';
  END IF;

  IF v_new_role IN ('PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'OPERATOR')
     AND v_new_dept IS NULL THEN
    RAISE EXCEPTION 'VALIDATION: department is required for role %', v_new_role USING ERRCODE = '22023';
  END IF;

  IF v_existing.id IS NULL AND nullif(trim(p_full_name), '') IS NULL THEN
    RAISE EXCEPTION 'VALIDATION: full_name is required' USING ERRCODE = '22023';
  END IF;

  -- Removing admin power (demote or deactivate) from an admin?
  IF v_existing.id IS NOT NULL
     AND upper(v_existing.role) = 'ADMIN' AND v_existing.is_active
     AND (v_new_role <> 'ADMIN' OR v_new_active = FALSE) THEN
    IF p_user_id = p_actor_id THEN
      RAISE EXCEPTION 'SELF_LOCKOUT: you cannot remove your own admin access'
        USING ERRCODE = '42501';
    END IF;
    SELECT count(*) INTO v_other_admins FROM public.user_profiles
    WHERE is_active AND upper(role) = 'ADMIN' AND id <> p_user_id;
    IF v_other_admins = 0 THEN
      RAISE EXCEPTION 'SELF_LOCKOUT: last active admin' USING ERRCODE = '42501';
    END IF;
  END IF;

  INSERT INTO public.user_profiles AS up
    (id, email, full_name, role, department, specialty, employee_code,
     is_active, updated_at, updated_by)
  VALUES
    (p_user_id, coalesce(p_email, v_existing.email),
     coalesce(nullif(trim(p_full_name), ''), v_existing.full_name), v_new_role,
     v_new_dept, nullif(trim(p_specialty), ''),
     nullif(trim(p_employee_code), ''), v_new_active, NOW(), p_actor_id)
  ON CONFLICT (id) DO UPDATE SET
    email = coalesce(EXCLUDED.email, up.email),
    full_name = coalesce(nullif(trim(p_full_name), ''), up.full_name),
    role = v_new_role,
    department = v_new_dept,
    specialty = CASE WHEN p_specialty IS NULL THEN up.specialty
                     ELSE nullif(trim(p_specialty), '') END,
    employee_code = CASE WHEN p_employee_code IS NULL THEN up.employee_code
                         ELSE nullif(trim(p_employee_code), '') END,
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
                       'is_active', v_existing.is_active) END,
      'after', jsonb_build_object('role', v_result.role,
        'department', v_result.department, 'is_active', v_result.is_active)
    )
  );

  RETURN v_result;
END;
$$;

-- 1.3 Read access (RLS) for PRODUCTION_ENGINEER and MAINTENANCE_ENGINEER
CREATE OR REPLACE FUNCTION private.can_view_work_order(p_wo_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.work_orders w
    WHERE w.id = p_wo_id
      AND (
        upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER')
        OR private.is_maintenance_lead()
        OR private.is_production_side()
        OR (
          upper(coalesce(private.current_app_role(), '')) = 'OPERATOR'
          AND private.machine_department(w.machine_id) = private.current_app_department()
        )
        OR (
          upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')
          AND w.assigned_to_technician_id = auth.uid()
        )
      )
  );
$$;

DROP POLICY IF EXISTS machines_select ON public.machines;
CREATE POLICY machines_select ON public.machines FOR SELECT TO authenticated USING (
  upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER')
  OR private.is_maintenance_lead()
  OR private.is_production_side()
  OR (upper(coalesce(private.current_app_role(), '')) = 'OPERATOR'
      AND department = private.current_app_department())
  OR (upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')
      AND private.is_assigned_to_machine(id))
);

DROP POLICY IF EXISTS wo_select ON public.work_orders;
CREATE POLICY wo_select ON public.work_orders FOR SELECT TO authenticated USING (
  upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER')
  OR private.is_maintenance_lead()
  OR private.is_production_side()
  OR (upper(coalesce(private.current_app_role(), '')) = 'OPERATOR'
      AND private.machine_department(machine_id) = private.current_app_department())
  OR (upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')
      AND assigned_to_technician_id = auth.uid())
);

DROP POLICY IF EXISTS dt_select ON public.downtime_logs;
CREATE POLICY dt_select ON public.downtime_logs FOR SELECT TO authenticated USING (
  upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER')
  OR private.is_maintenance_lead()
  OR private.is_production_side()
  OR (upper(coalesce(private.current_app_role(), '')) = 'OPERATOR'
      AND private.machine_department(machine_id) = private.current_app_department())
  OR (upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')
      AND private.is_assigned_to_machine(machine_id))
);

DROP POLICY IF EXISTS dt_insert ON public.downtime_logs;
CREATE POLICY dt_insert ON public.downtime_logs FOR INSERT TO authenticated WITH CHECK (
  created_by = auth.uid()
  AND (
    private.is_maintenance_lead()
    OR private.is_production_side()
    OR (
      upper(coalesce(private.current_app_role(), '')) = 'OPERATOR'
      AND private.machine_department(machine_id) = private.current_app_department()
    )
  )
);

DROP POLICY IF EXISTS dt_update ON public.downtime_logs;
CREATE POLICY dt_update ON public.downtime_logs FOR UPDATE TO authenticated USING (
  created_by = auth.uid()
  OR private.is_maintenance_lead()
  OR private.is_production_side()
) WITH CHECK (
  created_by = auth.uid()
  OR private.is_maintenance_lead()
  OR private.is_production_side()
);
