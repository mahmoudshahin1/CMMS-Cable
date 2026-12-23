-- Accounts for the 1.6.0 launch: a general supervisor, a shift for supervisors, a 4-digit code for every
-- new account, and a phone and report e-mail that only their owner and the admin can see.

-- A general supervisor works like a production supervisor, in every department given to them.
INSERT INTO public.factory_roles (code, name_en, name_ar, web_access, acts_as)
VALUES ('GENERAL_SUPERVISOR', 'General Supervisor', 'مشرف عام', true, 'PRODUCTION_SUPERVISOR')
ON CONFLICT (code) DO UPDATE SET web_access = true, acts_as = 'PRODUCTION_SUPERVISOR';

ALTER TABLE public.user_profiles ADD COLUMN IF NOT EXISTS shift smallint;
ALTER TABLE public.user_profiles DROP CONSTRAINT IF EXISTS user_profiles_shift_valid;
ALTER TABLE public.user_profiles ADD CONSTRAINT user_profiles_shift_valid CHECK (shift BETWEEN 1 AND 3);

-- A table of its own: the people's list is read whole by the apps, so nothing private goes in it.
CREATE TABLE IF NOT EXISTS public.user_contacts (
  user_id uuid PRIMARY KEY REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  phone text,
  contact_email text,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.user_contacts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.user_contacts FROM anon, authenticated;
GRANT SELECT ON public.user_contacts TO authenticated;
GRANT ALL ON public.user_contacts TO service_role;
DROP POLICY IF EXISTS user_contacts_owner_or_admin ON public.user_contacts;
CREATE POLICY user_contacts_owner_or_admin ON public.user_contacts FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()) OR (SELECT private.is_admin()));

-- The next free 4-digit code, from 1001 up. Only the server asks.
CREATE OR REPLACE FUNCTION private.next_employee_code()
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT g.code FROM (SELECT n::text AS code FROM generate_series(1001, 9999) AS n) AS g
  WHERE NOT EXISTS (SELECT 1 FROM public.user_profiles p WHERE p.employee_code = g.code)
    AND NOT EXISTS (SELECT 1 FROM auth.users u WHERE lower(u.email) = g.code || '@energya.local')
  ORDER BY g.code LIMIT 1
$$;
CREATE OR REPLACE FUNCTION public.next_employee_code()
 RETURNS text LANGUAGE sql SET search_path TO ''
AS $$ SELECT private.next_employee_code() $$;
REVOKE ALL ON FUNCTION private.next_employee_code() FROM public, anon, authenticated;
REVOKE ALL ON FUNCTION public.next_employee_code() FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.next_employee_code(), public.next_employee_code() TO service_role;

-- The admin's one way of writing an account, now with the shift, the phone and the report e-mail.
-- For each of those: NULL keeps what is there, an empty text (0 for the shift) takes it away.
DROP FUNCTION IF EXISTS public.admin_apply_profile(uuid, uuid, text, text, text, text, text, text, boolean, text, text[]);
DROP FUNCTION IF EXISTS private.admin_apply_profile(uuid, uuid, text, text, text, text, text, text, boolean, text, text[]);

CREATE OR REPLACE FUNCTION private.admin_apply_profile(p_actor_id uuid, p_user_id uuid, p_email text, p_full_name text, p_role text, p_department text, p_specialty text, p_employee_code text, p_is_active boolean, p_action text, p_extra_departments text[] DEFAULT NULL::text[], p_shift smallint DEFAULT NULL, p_phone text DEFAULT NULL, p_contact_email text DEFAULT NULL)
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
  v_new_shift SMALLINT;
  v_code TEXT := nullif(trim(p_employee_code), '');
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
  v_new_shift := CASE WHEN p_shift IS NULL THEN v_existing.shift ELSE nullif(p_shift, 0::smallint) END;

  IF p_shift IS NOT NULL AND p_shift NOT BETWEEN 0 AND 3 THEN
    RAISE EXCEPTION 'VALIDATION: there are three shifts' USING ERRCODE = '22023';
  END IF;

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

  IF upper(private.effective_role(v_new_role)) IN ('PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'OPERATOR')
     AND v_new_dept IS NULL THEN
    RAISE EXCEPTION 'VALIDATION: department is required for role %', v_new_role USING ERRCODE = '22023';
  END IF;

  -- People sign in with their code, so it belongs to one person. One writer at a time.
  IF v_code IS NOT NULL AND lower(v_code) IS DISTINCT FROM lower(v_existing.employee_code) THEN
    IF v_code !~ '^[0-9]{4}$' THEN
      RAISE EXCEPTION 'VALIDATION: employee_code is 4 digits' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtext('cmms.employee_code'));
    IF EXISTS (SELECT 1 FROM public.user_profiles x WHERE lower(x.employee_code) = lower(v_code) AND x.id <> p_user_id) THEN
      RAISE EXCEPTION 'VALIDATION: employee_code_taken' USING ERRCODE = '22023';
    END IF;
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
     is_active, updated_at, updated_by, shift)
  VALUES
    (p_user_id, coalesce(p_email, v_existing.email),
     coalesce(nullif(trim(p_full_name), ''), v_existing.full_name), v_new_role,
     v_new_dept, v_new_extra, nullif(trim(p_specialty), ''),
     v_code, v_new_active, NOW(), p_actor_id, v_new_shift)
  ON CONFLICT (id) DO UPDATE SET
    email = coalesce(EXCLUDED.email, up.email),
    full_name = coalesce(nullif(trim(p_full_name), ''), up.full_name),
    role = v_new_role,
    department = CASE WHEN p_department IS NULL THEN up.department ELSE v_new_dept END,
    extra_departments = CASE WHEN p_extra_departments IS NULL THEN up.extra_departments ELSE v_new_extra END,
    specialty = CASE WHEN p_specialty IS NULL THEN up.specialty ELSE nullif(trim(p_specialty), '') END,
    employee_code = CASE WHEN p_employee_code IS NULL THEN up.employee_code ELSE v_code END,
    shift = v_new_shift,
    is_active = v_new_active,
    updated_at = NOW(),
    updated_by = p_actor_id
  RETURNING * INTO v_result;

  IF p_phone IS NOT NULL OR p_contact_email IS NOT NULL THEN
    INSERT INTO public.user_contacts AS c (user_id, phone, contact_email, updated_at)
    VALUES (p_user_id, nullif(trim(p_phone), ''), nullif(lower(trim(p_contact_email)), ''), NOW())
    ON CONFLICT (user_id) DO UPDATE SET
      phone = CASE WHEN p_phone IS NULL THEN c.phone ELSE EXCLUDED.phone END,
      contact_email = CASE WHEN p_contact_email IS NULL THEN c.contact_email ELSE EXCLUDED.contact_email END,
      updated_at = NOW();
  END IF;

  -- The log says that a phone or e-mail changed, never what it is.
  INSERT INTO public.admin_audit_log (actor_id, action, target_user_id, details)
  VALUES (
    p_actor_id, p_action, p_user_id,
    jsonb_build_object(
      'before', CASE WHEN v_existing.id IS NULL THEN NULL
                     ELSE jsonb_build_object('role', v_existing.role,
                       'department', v_existing.department,
                       'extra_departments', v_existing.extra_departments,
                       'shift', v_existing.shift,
                       'is_active', v_existing.is_active) END,
      'after', jsonb_build_object('role', v_result.role,
        'department', v_result.department,
        'extra_departments', v_result.extra_departments,
        'shift', v_result.shift,
        'is_active', v_result.is_active),
      'contacts_changed', p_phone IS NOT NULL OR p_contact_email IS NOT NULL
    )
  );

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_apply_profile(p_actor_id uuid, p_user_id uuid, p_email text, p_full_name text, p_role text, p_department text, p_specialty text, p_employee_code text, p_is_active boolean, p_action text, p_extra_departments text[] DEFAULT NULL::text[], p_shift smallint DEFAULT NULL, p_phone text DEFAULT NULL, p_contact_email text DEFAULT NULL)
 RETURNS user_profiles
 LANGUAGE sql
 SET search_path TO ''
AS $function$
  SELECT * FROM private.admin_apply_profile(p_actor_id, p_user_id, p_email,
    p_full_name, p_role, p_department, p_specialty, p_employee_code,
    p_is_active, p_action, p_extra_departments, p_shift, p_phone, p_contact_email);
$function$;

REVOKE ALL ON FUNCTION private.admin_apply_profile(uuid, uuid, text, text, text, text, text, text, boolean, text, text[], smallint, text, text) FROM public, anon, authenticated;
REVOKE ALL ON FUNCTION public.admin_apply_profile(uuid, uuid, text, text, text, text, text, text, boolean, text, text[], smallint, text, text) FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.admin_apply_profile(uuid, uuid, text, text, text, text, text, text, boolean, text, text[], smallint, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.admin_apply_profile(uuid, uuid, text, text, text, text, text, text, boolean, text, text[], smallint, text, text) TO service_role;

NOTIFY pgrst, 'reload schema';
