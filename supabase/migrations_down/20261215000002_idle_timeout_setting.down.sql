-- Rollback for 20261215000002_idle_timeout_setting.sql
ALTER TABLE public.app_settings DROP CONSTRAINT IF EXISTS app_settings_idle_timeout_valid;
DROP POLICY IF EXISTS app_settings_select_auth ON public.app_settings;
CREATE POLICY app_settings_select_auth ON public.app_settings
  FOR SELECT TO authenticated
  USING (key = 'admin_contact_email' OR private.is_admin());
DELETE FROM public.app_settings WHERE key = 'idle_timeout_minutes';
