-- Whoever has several departments works in all of them, operators too. Before, an operator only had the first one.
-- An employee code belongs to one person, because people sign in with it.

UPDATE public.factory_departments SET name_ar = 'CV Insulation', name_en = 'CV Insulation'
WHERE code = 'ccv' AND name_ar = 'العزل والتكسية';

CREATE OR REPLACE FUNCTION private.can_view_work_order(p_wo_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.work_orders w
    WHERE w.id = p_wo_id
      AND private.can_access_machine(w.machine_id)
      AND (
        upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER')
        OR private.is_maintenance_lead()
        OR private.is_production_side()
        OR (
          upper(coalesce(private.current_app_role(), '')) = 'OPERATOR'
          AND private.user_owns_department(auth.uid(), private.machine_department(w.machine_id))
        )
        OR (
          upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')
          AND (w.assigned_to_technician_id = auth.uid() OR w.id IN (SELECT private.my_track_order_ids()))
        )
      )
  );
$function$;

CREATE OR REPLACE FUNCTION private.can_write_wo_attachment(p_object_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.work_orders wo
    JOIN public.machines m ON m.id = wo.machine_id
    WHERE wo.id = private.attachment_work_order_id(p_object_name)
      AND private.can_access_factory(m.factory_code)
      AND (
        upper(coalesce(private.current_app_role(), '')) IN
          ('ADMIN', 'PLANT_MANAGER', 'SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER')
        OR private.user_owns_department(auth.uid(), m.department)
        OR wo.assigned_to_technician_id = auth.uid() OR wo.id IN (SELECT private.my_track_order_ids())
        OR wo.reported_by = auth.uid()
      )
  );
$function$;

CREATE OR REPLACE FUNCTION public.rpc_close_downtime_log(p_id uuid, p_end_chronology jsonb DEFAULT NULL::jsonb, p_shift_minutes jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT := private.current_app_role();
  v_server_time TIMESTAMPTZ := NOW();
  v_created_by UUID;
  v_machine_id TEXT;
  v_result JSONB;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT d.created_by, d.machine_id
  INTO v_created_by, v_machine_id
  FROM public.downtime_logs d
  WHERE d.id = p_id AND d.ended_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Active downtime log % not found or already closed', p_id
      USING errcode = 'P0002';
  END IF;

  IF NOT (
    v_role IN (
      'ADMIN', 'admin',
      'PLANT_MANAGER', 'plant_manager',
      'SUPERVISOR', 'supervisor',
      'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
      'PRODUCTION_SUPERVISOR', 'production_supervisor'
    )
    OR (
      v_created_by = v_caller_id
      AND v_role IN ('OPERATOR', 'operator')
      AND private.user_owns_department(auth.uid(), private.machine_department(v_machine_id))
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Role % cannot close downtime log %', COALESCE(v_role, 'NONE'), p_id
      USING errcode = '42501';
  END IF;

  UPDATE public.downtime_logs
  SET ended_at = v_server_time,
      end_chronology = p_end_chronology,
      shift_minutes = p_shift_minutes,
      updated_at = v_server_time
  WHERE id = p_id AND ended_at IS NULL;

  SELECT to_jsonb(d) INTO v_result
  FROM public.downtime_logs d
  WHERE d.id = p_id;

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_create_downtime_log(p_id uuid, p_machine_id text, p_category text, p_reason text, p_is_maintenance_requested boolean DEFAULT false, p_work_order_id uuid DEFAULT NULL::uuid, p_comments text DEFAULT NULL::text, p_start_chronology jsonb DEFAULT NULL::jsonb, p_shift_minutes jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT := private.current_app_role();
  v_server_time TIMESTAMPTZ := NOW();
  v_result JSONB;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  IF NOT (
    v_role IN (
      'ADMIN', 'admin',
      'PLANT_MANAGER', 'plant_manager',
      'SUPERVISOR', 'supervisor',
      'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
      'PRODUCTION_SUPERVISOR', 'production_supervisor'
    )
    OR (
      v_role IN ('OPERATOR', 'operator')
      AND private.user_owns_department(auth.uid(), private.machine_department(p_machine_id))
    )
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Role % cannot create downtime log for machine %', COALESCE(v_role, 'NONE'), p_machine_id
      USING errcode = '42501';
  END IF;

  INSERT INTO public.downtime_logs (
    id, machine_id, category, reason, is_maintenance_requested,
    work_order_id, comments, started_at, production_date,
    start_chronology, shift_minutes, created_by, updated_at
  ) VALUES (
    p_id, p_machine_id, p_category, p_reason, p_is_maintenance_requested,
    p_work_order_id, p_comments, v_server_time, CURRENT_DATE,
    p_start_chronology, p_shift_minutes, v_caller_id, v_server_time
  );

  SELECT to_jsonb(d) INTO v_result
  FROM public.downtime_logs d
  WHERE d.id = p_id;

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_record_machine_process_log(p_id uuid, p_machine_id text, p_speed_mpm numeric, p_meter_count numeric DEFAULT 0, p_temperature_celsius numeric DEFAULT NULL::numeric, p_notes text DEFAULT NULL::text, p_runtime_hours_delta numeric DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_hours_delta NUMERIC := GREATEST(COALESCE(p_runtime_hours_delta, 0), 0);
  v_result JSONB;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := lower(coalesce(private.current_app_role(), ''));

  IF v_role = 'operator' THEN
    IF NOT private.user_owns_department(auth.uid(), private.machine_department(p_machine_id)) THEN
      RAISE EXCEPTION 'FORBIDDEN: machine belongs to another department' USING errcode = '42501';
    END IF;
  ELSIF v_role NOT IN ('production_supervisor', 'admin', 'plant_manager') THEN
    RAISE EXCEPTION 'FORBIDDEN: role % may not record process logs', v_role USING errcode = '42501';
  END IF;

  INSERT INTO public.machine_process_logs
    (id, machine_id, operator_id, speed_mpm, meter_count, temperature_celsius, notes, runtime_hours_delta)
  VALUES
    (p_id, p_machine_id, v_caller_id, p_speed_mpm, COALESCE(p_meter_count, 0), p_temperature_celsius, p_notes, v_hours_delta)
  ON CONFLICT (id) DO NOTHING;

  IF FOUND THEN
    UPDATE public.machines
       SET current_speed_mpm = p_speed_mpm,
           total_meters_produced = total_meters_produced + COALESCE(p_meter_count, 0),
           runtime_hours = runtime_hours + v_hours_delta,
           updated_at = NOW()
     WHERE id = p_machine_id;
  END IF;

  SELECT to_jsonb(l) INTO v_result FROM public.machine_process_logs l WHERE l.id = p_id;
  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION private.my_department_machine_ids()
 RETURNS SETOF text
 LANGUAGE sql
 STABLE SECURITY DEFINER ROWS 30
 SET search_path TO ''
AS $function$ SELECT m.id FROM public.machines m WHERE m.department IN (SELECT d.code FROM public.factory_departments d WHERE private.user_owns_department(auth.uid(), d.code)) $function$;

CREATE OR REPLACE FUNCTION private.admin_apply_profile(p_actor_id uuid, p_user_id uuid, p_email text, p_full_name text, p_role text, p_department text, p_specialty text, p_employee_code text, p_is_active boolean, p_action text, p_extra_departments text[] DEFAULT NULL::text[])
 RETURNS user_profiles
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

  -- People sign in with their code, so it belongs to one person.
  IF nullif(trim(p_employee_code), '') IS NOT NULL AND lower(trim(p_employee_code)) IS DISTINCT FROM lower(v_existing.employee_code)
     AND EXISTS (SELECT 1 FROM public.user_profiles x WHERE lower(x.employee_code) = lower(trim(p_employee_code)) AND x.id <> p_user_id) THEN
    RAISE EXCEPTION 'VALIDATION: employee_code_taken' USING ERRCODE = '22023';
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
    IF p_user_id = p_actor_id THEN
      RAISE EXCEPTION 'SELF_LOCKOUT: you cannot remove your own admin access' USING ERRCODE = '42501';
    END IF;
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
$function$;

ALTER POLICY machines_select ON public.machines USING ((( SELECT ((upper(COALESCE(private.current_app_role(), ''::text)) = ANY (ARRAY['ADMIN'::text, 'PLANT_MANAGER'::text])) OR private.is_maintenance_lead() OR private.is_production_side())) OR (( SELECT (upper(COALESCE(private.current_app_role(), ''::text)) = 'OPERATOR'::text)) AND (id IN ( SELECT private.my_department_machine_ids() AS my_department_machine_ids))) OR (( SELECT (upper(COALESCE(private.current_app_role(), ''::text)) = ANY (ARRAY['TECHNICIAN'::text, 'MAINTENANCE_TECH'::text]))) AND private.is_assigned_to_machine(id))));
ALTER POLICY mpl_select ON public.machine_process_logs USING (((private.current_app_role() = ANY (ARRAY['ADMIN'::text, 'admin'::text, 'PLANT_MANAGER'::text, 'plant_manager'::text, 'SUPERVISOR'::text, 'supervisor'::text, 'MAINTENANCE_SUPERVISOR'::text, 'maintenance_supervisor'::text, 'PRODUCTION_SUPERVISOR'::text, 'production_supervisor'::text])) OR ((private.current_app_role() = 'OPERATOR'::text) AND (machine_id IN ( SELECT private.my_department_machine_ids() AS my_department_machine_ids)))));
ALTER POLICY dt_insert ON public.downtime_logs WITH CHECK (((created_by = auth.uid()) AND (private.is_maintenance_lead() OR private.is_production_side() OR ((upper(COALESCE(private.current_app_role(), ''::text)) = 'OPERATOR'::text) AND (machine_id IN ( SELECT private.my_department_machine_ids() AS my_department_machine_ids))))));

CREATE INDEX IF NOT EXISTS idx_user_profiles_employee_code ON public.user_profiles (lower(employee_code));
