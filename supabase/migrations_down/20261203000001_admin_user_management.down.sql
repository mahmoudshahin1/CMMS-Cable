-- Roll back admin user management. Restores the role helpers without the
-- is_active filter. Keeps the added user_profiles columns and the audit log
-- data (dropping them would lose information); remove manually if required.
DROP FUNCTION IF EXISTS public.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT);
DROP FUNCTION IF EXISTS public.admin_log(UUID, TEXT, UUID, JSONB);
DROP FUNCTION IF EXISTS private.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT);
DROP FUNCTION IF EXISTS private.admin_log(UUID, TEXT, UUID, JSONB);

DROP TRIGGER IF EXISTS trg_protect_admin_role ON public.factory_roles;
DROP FUNCTION IF EXISTS private.protect_admin_role();
DROP POLICY IF EXISTS "Admins insert factory roles" ON public.factory_roles;
DROP POLICY IF EXISTS "Admins update factory roles" ON public.factory_roles;
REVOKE INSERT, UPDATE ON public.factory_roles FROM authenticated;

DROP POLICY IF EXISTS "Admins read admin audit log" ON public.admin_audit_log;
REVOKE SELECT ON public.admin_audit_log FROM authenticated;

CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS TEXT LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT role FROM public.user_profiles WHERE id = auth.uid();
$$;
CREATE OR REPLACE FUNCTION public.current_user_department()
RETURNS TEXT LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT department FROM public.user_profiles WHERE id = auth.uid();
$$;
CREATE OR REPLACE FUNCTION private.current_app_role()
RETURNS TEXT LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT role FROM public.user_profiles WHERE id = auth.uid();
$$;
CREATE OR REPLACE FUNCTION private.current_app_department()
RETURNS TEXT LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT department FROM public.user_profiles WHERE id = auth.uid();
$$;
DROP FUNCTION IF EXISTS private.is_admin();
