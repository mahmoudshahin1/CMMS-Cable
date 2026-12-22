-- =============================================================================
-- After several wrong passwords in a row an account is locked for a while.
--
-- The sign-in service asks public.password_verification_attempt() on every try
-- (docker-compose: GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_*). Until that is
-- switched on (deploy/factory/enable-login-lock.sh) nothing here has an effect.
--
-- Only signing in is refused: whoever is already in stays in. The lock opens by
-- itself, or when the admin opens it or gives the person a new password.
-- =============================================================================

INSERT INTO public.app_settings (key, value) VALUES ('login_lock', '{"enabled":true,"tries":5,"minutes":15}') ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION private.check_login_lock_setting()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO ''
AS $$
DECLARE v jsonb;
BEGIN
  BEGIN
    v := NEW.value::jsonb;
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION 'VALIDATION: login_lock' USING ERRCODE = '22023';
  END;
  IF jsonb_typeof(v) <> 'object' OR coalesce(jsonb_typeof(v -> 'enabled'), '') <> 'boolean'
     OR coalesce(v ->> 'tries', '') !~ '^[0-9]{1,2}$' OR (v ->> 'tries')::int NOT BETWEEN 3 AND 20
     OR coalesce(v ->> 'minutes', '') !~ '^[0-9]{1,4}$' OR (v ->> 'minutes')::int NOT BETWEEN 1 AND 1440 THEN
    RAISE EXCEPTION 'VALIDATION: login_lock' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_check_login_lock_setting ON public.app_settings;
CREATE TRIGGER trg_check_login_lock_setting BEFORE INSERT OR UPDATE ON public.app_settings
  FOR EACH ROW WHEN (NEW.key = 'login_lock') EXECUTE FUNCTION private.check_login_lock_setting();

CREATE TABLE IF NOT EXISTS private.login_guard (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  failed INTEGER NOT NULL DEFAULT 0,
  last_failed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  locked_until TIMESTAMPTZ
);
REVOKE ALL ON private.login_guard FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- The question the sign-in service asks. The answer the apps read starts with
-- LOGIN_LOCKED:<minutes left>:<tries>, then the same thing in words for old ones.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.password_verification_attempt(event jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  c_go CONSTANT jsonb := '{"decision":"continue"}';
  v_user uuid := (event ->> 'user_id')::uuid;
  v_valid boolean := coalesce((event ->> 'valid')::boolean, false);
  v_rule jsonb := private.setting('login_lock')::jsonb;
  v_tries int := coalesce((v_rule ->> 'tries')::int, 5);
  v_minutes int := coalesce((v_rule ->> 'minutes')::int, 15);
  v_now timestamptz := clock_timestamp();
  v_left int;
  g private.login_guard;
BEGIN
  IF v_rule IS NULL OR NOT coalesce((v_rule ->> 'enabled')::boolean, true) THEN RETURN c_go; END IF;

  IF NOT v_valid THEN
    INSERT INTO private.login_guard (user_id) VALUES (v_user) ON CONFLICT (user_id) DO NOTHING;
  END IF;
  -- Tries that arrive together wait for each other here, so none escapes the count.
  SELECT * INTO g FROM private.login_guard WHERE user_id = v_user FOR UPDATE;
  IF NOT FOUND THEN RETURN c_go; END IF;

  IF g.locked_until IS NULL OR g.locked_until <= v_now THEN
    IF v_valid THEN
      DELETE FROM private.login_guard WHERE user_id = v_user;
      RETURN c_go;
    END IF;
    -- A new count after a lock ended, or when the last wrong try was long ago.
    IF g.locked_until IS NOT NULL OR g.last_failed_at < v_now - v_minutes * interval '1 minute' THEN g.failed := 0; END IF;
    g.failed := g.failed + 1;
    g.locked_until := CASE WHEN g.failed >= v_tries THEN v_now + v_minutes * interval '1 minute' END;
    UPDATE private.login_guard SET failed = g.failed, last_failed_at = v_now, locked_until = g.locked_until WHERE user_id = v_user;
    IF g.locked_until IS NULL THEN RETURN c_go; END IF;
    PERFORM private.admin_log(NULL, 'user.login_locked', v_user, jsonb_build_object('tries', g.failed, 'minutes', v_minutes));
  END IF;

  -- Locked: even the right password waits, or guessing could go on.
  v_left := greatest(1, ceil(extract(epoch FROM g.locked_until - v_now) / 60)::int);
  RETURN jsonb_build_object('decision', 'reject', 'should_logout_user', false, 'message', format(
    'LOGIN_LOCKED:%s:%s الحساب اتقفل بعد محاولات دخول غلط كتير. تواصل مع مدير النظام أو استنى %s دقيقة. Account locked, contact the system admin or wait %s min.',
    v_left, v_tries, v_left, v_left));
EXCEPTION WHEN others THEN
  -- A fault here must not keep the whole factory out; the password was still checked.
  RAISE WARNING 'password_verification_attempt: %', SQLERRM;
  RETURN c_go;
END $$;
REVOKE EXECUTE ON FUNCTION public.password_verification_attempt(jsonb) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA public TO supabase_auth_admin;
GRANT EXECUTE ON FUNCTION public.password_verification_attempt(jsonb) TO supabase_auth_admin;

-- ---------------------------------------------------------------------------
-- What the admin sees and does
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_admin_login_locks()
 RETURNS TABLE (user_id uuid, locked_until timestamptz) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  RETURN QUERY SELECT g.user_id, g.locked_until FROM private.login_guard g WHERE g.locked_until > now() ORDER BY g.locked_until DESC;
END $$;

CREATE OR REPLACE FUNCTION public.rpc_admin_unlock_login(p_user_id uuid)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  DELETE FROM private.login_guard WHERE user_id = p_user_id;
  IF FOUND THEN PERFORM private.admin_log(auth.uid(), 'user.login_unlocked', p_user_id, '{}'::jsonb); END IF;
END $$;
REVOKE EXECUTE ON FUNCTION public.rpc_admin_login_locks(), public.rpc_admin_unlock_login(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_admin_login_locks(), public.rpc_admin_unlock_login(uuid) TO authenticated;

-- A new password from the admin opens the account too. The reset is done by the
-- admin-users function, which always writes this line in the log.
CREATE OR REPLACE FUNCTION private.unlock_after_reset()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  DELETE FROM private.login_guard WHERE user_id = NEW.target_user_id;
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS trg_unlock_after_reset ON public.admin_audit_log;
CREATE TRIGGER trg_unlock_after_reset AFTER INSERT ON public.admin_audit_log
  FOR EACH ROW WHEN (NEW.action = 'user.reset_password') EXECUTE FUNCTION private.unlock_after_reset();

NOTIFY pgrst, 'reload schema';
