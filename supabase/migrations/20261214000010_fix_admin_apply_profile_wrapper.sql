-- ==============================================================================
-- Fix: public.admin_apply_profile wrapper after 20261209000001
--
-- 20261209000001 dropped private.admin_apply_profile(10 args) and created an
-- 11-arg version (p_extra_departments), but left the public wrapper calling the
-- dropped function, and without the new parameter. The admin-users edge function
-- posts p_extra_departments, so every create/update from the Users screen failed
-- with "Could not find the function public.admin_apply_profile(...)".
-- This recreates the wrapper with the new signature and restores the grants the
-- private function had in 20261203000001 (service_role only).
-- ==============================================================================

DROP FUNCTION IF EXISTS public.admin_apply_profile(
  UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT
);

CREATE OR REPLACE FUNCTION public.admin_apply_profile(
  p_actor_id UUID, p_user_id UUID, p_email TEXT, p_full_name TEXT, p_role TEXT,
  p_department TEXT, p_specialty TEXT, p_employee_code TEXT, p_is_active BOOLEAN,
  p_action TEXT, p_extra_departments TEXT[] DEFAULT NULL
)
RETURNS public.user_profiles
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT * FROM private.admin_apply_profile(p_actor_id, p_user_id, p_email,
    p_full_name, p_role, p_department, p_specialty, p_employee_code,
    p_is_active, p_action, p_extra_departments);
$$;

REVOKE EXECUTE ON FUNCTION public.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT[])
  FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT[])
  TO service_role;

REVOKE EXECUTE ON FUNCTION private.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT[])
  FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT[])
  TO service_role;

NOTIFY pgrst, 'reload schema';
