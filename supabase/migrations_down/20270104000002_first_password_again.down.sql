-- As 20261214000003 left it: asked a second time, it is refused.
CREATE OR REPLACE FUNCTION public.rpc_clear_must_change_password()
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

;
