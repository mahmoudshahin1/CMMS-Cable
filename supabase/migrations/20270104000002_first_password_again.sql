-- The phone asks for the lock on a new account to be lifted after the first password was changed. On weak Wi-Fi the
-- answer may be lost although it was lifted: asked again, it was refused, and the person stayed on that screen.
CREATE OR REPLACE FUNCTION public.rpc_clear_must_change_password()
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_pw_changed BOOLEAN := false;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  -- Lifted already: nothing left to do, and nothing to refuse.
  IF EXISTS (SELECT 1 FROM public.user_profiles WHERE id = v_uid AND must_change_password = false) THEN
    RETURN true;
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
$$;
