-- Restore self-lockout protection in private.admin_apply_profile (forbid admin from demoting or deactivating self).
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
$$;
