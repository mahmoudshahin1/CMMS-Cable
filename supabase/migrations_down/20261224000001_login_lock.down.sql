-- Undoes 20261224000001_login_lock.sql.
-- FIRST switch the question off in deploy/docker-compose.yml (put # before the two
-- GOTRUE_HOOK_PASSWORD_VERIFICATION_ATTEMPT_ lines) and run: docker compose up -d auth
-- Otherwise nobody can sign in, because the sign-in service asks a function that is gone.
DROP TRIGGER IF EXISTS trg_unlock_after_reset ON public.admin_audit_log;
DROP TRIGGER IF EXISTS trg_check_login_lock_setting ON public.app_settings;
DELETE FROM public.app_settings WHERE key = 'login_lock';
DROP FUNCTION IF EXISTS public.password_verification_attempt(jsonb);
DROP FUNCTION IF EXISTS public.rpc_admin_login_locks();
DROP FUNCTION IF EXISTS public.rpc_admin_unlock_login(uuid);
DROP FUNCTION IF EXISTS private.unlock_after_reset();
DROP FUNCTION IF EXISTS private.check_login_lock_setting();
DROP TABLE IF EXISTS private.login_guard;
NOTIFY pgrst, 'reload schema';
