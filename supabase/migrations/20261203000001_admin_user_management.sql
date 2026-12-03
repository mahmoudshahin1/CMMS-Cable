-- ==============================================================================
-- 20261203000001_admin_user_management.sql
-- Admin-managed users, roles and account activation.
--
-- * user_profiles gains is_active / email / updated_at / updated_by.
-- * Deactivated users lose every role-based permission immediately: the role
--   helpers return NULL for inactive profiles, so RLS and RPC checks fail
--   closed even while an old JWT is still valid (GoTrue ban blocks refresh).
-- * factory_roles becomes writable by ADMIN only (insert/update, no delete).
-- * admin_audit_log records every admin action (append-only).
-- Auth account creation / password reset / ban happen in the `admin-users`
-- Edge Function (service role, server-side only), which calls
-- private.admin_apply_profile() below for the profile part.
-- ==============================================================================

ALTER TABLE public.user_profiles
  ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS email TEXT,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  ADD COLUMN IF NOT EXISTS updated_by UUID REFERENCES auth.users(id) ON DELETE SET NULL;

-- Backfill e-mail from auth.users for existing rows.
UPDATE public.user_profiles p
SET email = u.email
FROM auth.users u
WHERE u.id = p.id AND p.email IS DISTINCT FROM u.email;

-- ------------------------------------------------------------------------------
-- Role helpers: inactive users have no role.
-- (Same signatures as before -> every existing policy/RPC picks this up.)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT role FROM public.user_profiles WHERE id = auth.uid() AND is_active;
$$;

CREATE OR REPLACE FUNCTION public.current_user_department()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT department FROM public.user_profiles WHERE id = auth.uid() AND is_active;
$$;

CREATE OR REPLACE FUNCTION private.current_app_role()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT role FROM public.user_profiles WHERE id = auth.uid() AND is_active;
$$;

CREATE OR REPLACE FUNCTION private.current_app_department()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT department FROM public.user_profiles WHERE id = auth.uid() AND is_active;
$$;

CREATE OR REPLACE FUNCTION private.is_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_profiles
    WHERE id = auth.uid() AND is_active AND upper(role) = 'ADMIN'
  );
$$;
REVOKE EXECUTE ON FUNCTION private.is_admin() FROM public, anon;
GRANT EXECUTE ON FUNCTION private.is_admin() TO authenticated;

-- ------------------------------------------------------------------------------
-- Audit log (append-only)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.admin_audit_log (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  actor_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  action TEXT NOT NULL,
  target_user_id UUID,
  details JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.admin_audit_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.admin_audit_log FROM anon, authenticated;
GRANT SELECT ON public.admin_audit_log TO authenticated;
DROP POLICY IF EXISTS "Admins read admin audit log" ON public.admin_audit_log;
CREATE POLICY "Admins read admin audit log" ON public.admin_audit_log
  FOR SELECT TO authenticated USING (private.is_admin());

CREATE OR REPLACE FUNCTION private.block_admin_audit_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'admin_audit_log is append-only' USING ERRCODE = '42501';
END;
$$;
DROP TRIGGER IF EXISTS trg_admin_audit_immutable ON public.admin_audit_log;
CREATE TRIGGER trg_admin_audit_immutable
  BEFORE UPDATE OR DELETE ON public.admin_audit_log
  FOR EACH ROW EXECUTE FUNCTION private.block_admin_audit_mutation();

-- ------------------------------------------------------------------------------
-- factory_roles: ADMIN can add / rename / toggle web access (no delete).
-- ------------------------------------------------------------------------------
GRANT INSERT, UPDATE ON public.factory_roles TO authenticated;
DROP POLICY IF EXISTS "Admins insert factory roles" ON public.factory_roles;
CREATE POLICY "Admins insert factory roles" ON public.factory_roles
  FOR INSERT TO authenticated
  WITH CHECK (private.is_admin() AND code ~ '^[A-Z][A-Z0-9_]{2,39}$');
DROP POLICY IF EXISTS "Admins update factory roles" ON public.factory_roles;
CREATE POLICY "Admins update factory roles" ON public.factory_roles
  FOR UPDATE TO authenticated
  USING (private.is_admin())
  WITH CHECK (private.is_admin() AND code ~ '^[A-Z][A-Z0-9_]{2,39}$');

-- ADMIN must always keep web access, otherwise nobody can manage users.
CREATE OR REPLACE FUNCTION private.protect_admin_role()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF OLD.code = 'ADMIN' AND (NEW.code <> 'ADMIN' OR NEW.web_access IS NOT TRUE) THEN
    RAISE EXCEPTION 'SELF_LOCKOUT: ADMIN role must keep web access' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_protect_admin_role ON public.factory_roles;
CREATE TRIGGER trg_protect_admin_role
  BEFORE UPDATE ON public.factory_roles
  FOR EACH ROW EXECUTE FUNCTION private.protect_admin_role();

-- ------------------------------------------------------------------------------
-- private.admin_apply_profile: profile part of create/update/activate.
-- Called by the admin-users Edge Function with the service role, passing the
-- verified caller id. Enforces: caller is an active ADMIN, role exists in the
-- catalog, no self-lockout, last active admin cannot be removed.
-- ------------------------------------------------------------------------------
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
     nullif(trim(p_department), ''), nullif(trim(p_specialty), ''),
     nullif(trim(p_employee_code), ''), v_new_active, NOW(), p_actor_id)
  ON CONFLICT (id) DO UPDATE SET
    email = coalesce(EXCLUDED.email, up.email),
    full_name = coalesce(nullif(trim(p_full_name), ''), up.full_name),
    role = v_new_role,
    department = CASE WHEN p_department IS NULL THEN up.department
                      ELSE nullif(trim(p_department), '') END,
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

-- Generic audit entry for actions that only touch auth (password reset).
CREATE OR REPLACE FUNCTION private.admin_log(
  p_actor_id UUID, p_action TEXT, p_target UUID, p_details JSONB
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.admin_audit_log (actor_id, action, target_user_id, details)
  VALUES (p_actor_id, p_action, p_target, coalesce(p_details, '{}'::jsonb));
$$;

-- Only the service role (Edge Function) may call these.
REVOKE EXECUTE ON FUNCTION private.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT)
  FROM public, anon, authenticated;
REVOKE EXECUTE ON FUNCTION private.admin_log(UUID, TEXT, UUID, JSONB)
  FROM public, anon, authenticated;
GRANT USAGE ON SCHEMA private TO service_role;
GRANT EXECUTE ON FUNCTION private.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT)
  TO service_role;
GRANT EXECUTE ON FUNCTION private.admin_log(UUID, TEXT, UUID, JSONB) TO service_role;

-- PostgREST only exposes `public`; thin public wrappers callable by service_role only.
CREATE OR REPLACE FUNCTION public.admin_apply_profile(
  p_actor_id UUID, p_user_id UUID, p_email TEXT, p_full_name TEXT, p_role TEXT,
  p_department TEXT, p_specialty TEXT, p_employee_code TEXT, p_is_active BOOLEAN,
  p_action TEXT
)
RETURNS public.user_profiles
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT * FROM private.admin_apply_profile(p_actor_id, p_user_id, p_email,
    p_full_name, p_role, p_department, p_specialty, p_employee_code,
    p_is_active, p_action);
$$;
CREATE OR REPLACE FUNCTION public.admin_log(
  p_actor_id UUID, p_action TEXT, p_target UUID, p_details JSONB
)
RETURNS VOID
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT private.admin_log(p_actor_id, p_action, p_target, p_details);
$$;
REVOKE EXECUTE ON FUNCTION public.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT)
  FROM public, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.admin_log(UUID, TEXT, UUID, JSONB)
  FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.admin_log(UUID, TEXT, UUID, JSONB) TO service_role;
