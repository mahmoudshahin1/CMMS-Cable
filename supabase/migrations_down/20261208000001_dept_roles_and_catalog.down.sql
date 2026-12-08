-- Down migration for 20261208000001_dept_roles_and_catalog.sql

DROP POLICY IF EXISTS dt_update ON public.downtime_logs;
CREATE POLICY dt_update ON public.downtime_logs FOR UPDATE TO authenticated USING (
  created_by = auth.uid()
  OR private.current_app_role() IN ('SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
                                    'PRODUCTION_SUPERVISOR', 'production_supervisor')
) WITH CHECK (
  created_by = auth.uid()
  OR private.current_app_role() IN ('SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
                                    'PRODUCTION_SUPERVISOR', 'production_supervisor')
);

DROP POLICY IF EXISTS dt_insert ON public.downtime_logs;
CREATE POLICY dt_insert ON public.downtime_logs FOR INSERT TO authenticated WITH CHECK (
  created_by = auth.uid()
  AND (
    private.current_app_role() IN ('SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
                                   'PRODUCTION_SUPERVISOR', 'production_supervisor')
    OR (
      private.current_app_role() = 'OPERATOR'
      AND private.machine_department(machine_id) = private.current_app_department()
    )
  )
);

DROP POLICY IF EXISTS dt_select ON public.downtime_logs;
CREATE POLICY dt_select ON public.downtime_logs FOR SELECT TO authenticated USING (
  private.current_app_role() IN ('ADMIN', 'admin', 'PLANT_MANAGER', 'plant_manager',
                                 'SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
                                 'PRODUCTION_SUPERVISOR', 'production_supervisor')
  OR (private.current_app_role() = 'OPERATOR'
      AND private.machine_department(machine_id) = private.current_app_department())
  OR (private.current_app_role() IN ('TECHNICIAN', 'technician', 'MAINTENANCE_TECH', 'maintenance_tech')
      AND private.is_assigned_to_machine(machine_id))
);

DROP POLICY IF EXISTS wo_select ON public.work_orders;
CREATE POLICY wo_select ON public.work_orders FOR SELECT TO authenticated USING (
  private.current_app_role() IN ('ADMIN', 'admin', 'PLANT_MANAGER', 'plant_manager',
                                 'SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
                                 'PRODUCTION_SUPERVISOR', 'production_supervisor')
  OR (private.current_app_role() = 'OPERATOR'
      AND private.machine_department(machine_id) = private.current_app_department())
  OR (private.current_app_role() IN ('TECHNICIAN', 'technician', 'MAINTENANCE_TECH', 'maintenance_tech')
      AND assigned_to_technician_id = auth.uid())
);

DROP POLICY IF EXISTS machines_select ON public.machines;
CREATE POLICY machines_select ON public.machines FOR SELECT TO authenticated USING (
  private.current_app_role() IN ('ADMIN', 'admin', 'PLANT_MANAGER', 'plant_manager',
                                 'SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
                                 'PRODUCTION_SUPERVISOR', 'production_supervisor')
  OR (private.current_app_role() = 'OPERATOR' AND department = private.current_app_department())
  OR (private.current_app_role() IN ('TECHNICIAN', 'technician', 'MAINTENANCE_TECH', 'maintenance_tech')
      AND private.is_assigned_to_machine(id))
);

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
        private.current_app_role() IN ('ADMIN', 'admin', 'PLANT_MANAGER', 'plant_manager',
                                       'SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
                                       'PRODUCTION_SUPERVISOR', 'production_supervisor')
        OR (
          private.current_app_role() = 'OPERATOR'
          AND private.machine_department(w.machine_id) = private.current_app_department()
        )
        OR (
          private.current_app_role() IN ('TECHNICIAN', 'technician', 'MAINTENANCE_TECH', 'maintenance_tech')
          AND w.assigned_to_technician_id = auth.uid()
        )
      )
  );
$$;

CREATE OR REPLACE FUNCTION private.admin_apply_profile(
  p_actor_id UUID, p_user_id UUID, p_email TEXT, p_full_name TEXT, p_role TEXT,
  p_department TEXT, p_specialty TEXT, p_employee_code TEXT, p_is_active BOOLEAN,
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
  IF NOT EXISTS (SELECT 1 FROM public.factory_roles WHERE code = v_new_role) THEN
    RAISE EXCEPTION 'VALIDATION: unknown role %', v_new_role USING ERRCODE = '22023';
  END IF;
  IF v_existing.id IS NULL AND nullif(trim(p_full_name), '') IS NULL THEN
    RAISE EXCEPTION 'VALIDATION: full_name is required' USING ERRCODE = '22023';
  END IF;
  IF v_existing.id IS NOT NULL AND upper(v_existing.role) = 'ADMIN' AND v_existing.is_active
     AND (v_new_role <> 'ADMIN' OR v_new_active = FALSE) THEN
    IF p_user_id = p_actor_id THEN
      RAISE EXCEPTION 'SELF_LOCKOUT: you cannot remove your own admin access' USING ERRCODE = '42501';
    END IF;
    SELECT count(*) INTO v_other_admins FROM public.user_profiles
    WHERE is_active AND upper(role) = 'ADMIN' AND id <> p_user_id;
    IF v_other_admins = 0 THEN
      RAISE EXCEPTION 'SELF_LOCKOUT: last active admin' USING ERRCODE = '42501';
    END IF;
  END IF;
  INSERT INTO public.user_profiles AS up
    (id, email, full_name, role, department, specialty, employee_code, is_active, updated_at, updated_by)
  VALUES
    (p_user_id, coalesce(p_email, v_existing.email),
     coalesce(nullif(trim(p_full_name), ''), v_existing.full_name), v_new_role,
     nullif(trim(p_department), ''), nullif(trim(p_specialty), ''),
     nullif(trim(p_employee_code), ''), v_new_active, NOW(), p_actor_id)
  ON CONFLICT (id) DO UPDATE SET
    email = coalesce(EXCLUDED.email, up.email),
    full_name = coalesce(nullif(trim(p_full_name), ''), up.full_name),
    role = v_new_role,
    department = CASE WHEN p_department IS NULL THEN up.department ELSE nullif(trim(p_department), '') END,
    specialty = CASE WHEN p_specialty IS NULL THEN up.specialty ELSE nullif(trim(p_specialty), '') END,
    employee_code = CASE WHEN p_employee_code IS NULL THEN up.employee_code ELSE nullif(trim(p_employee_code), '') END,
    is_active = v_new_active,
    updated_at = NOW(),
    updated_by = p_actor_id
  RETURNING * INTO v_result;
  INSERT INTO public.admin_audit_log (actor_id, action, target_user_id, details)
  VALUES (p_actor_id, p_action, p_user_id, jsonb_build_object(
    'before', CASE WHEN v_existing.id IS NULL THEN NULL ELSE jsonb_build_object('role', v_existing.role, 'department', v_existing.department, 'is_active', v_existing.is_active) END,
    'after', jsonb_build_object('role', v_result.role, 'department', v_result.department, 'is_active', v_result.is_active)));
  RETURN v_result;
END;
$$;

DROP FUNCTION IF EXISTS private.is_maintenance_assignee_role(TEXT);
DROP FUNCTION IF EXISTS private.is_maintenance_lead();
DROP FUNCTION IF EXISTS private.is_production_side();
DELETE FROM public.factory_roles WHERE code IN ('PRODUCTION_ENGINEER', 'MAINTENANCE_ENGINEER');
