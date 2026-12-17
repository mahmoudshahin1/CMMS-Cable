-- =============================================================================
-- Migration: 20261215000002_idle_timeout_setting.sql
-- Purpose: Admin-controlled auto sign-out after inactivity (web + mobile).
--   app_settings.idle_timeout_minutes: minutes without use before the session
--   ends; 0 turns it off. Every signed-in user may read it (clients enforce it).
-- =============================================================================

INSERT INTO public.app_settings (key, value)
VALUES ('idle_timeout_minutes', '60')
ON CONFLICT (key) DO NOTHING;

DROP POLICY IF EXISTS app_settings_select_auth ON public.app_settings;
CREATE POLICY app_settings_select_auth ON public.app_settings
  FOR SELECT TO authenticated
  USING (key IN ('admin_contact_email', 'idle_timeout_minutes') OR private.is_admin());

ALTER TABLE public.app_settings DROP CONSTRAINT IF EXISTS app_settings_idle_timeout_valid;
ALTER TABLE public.app_settings ADD CONSTRAINT app_settings_idle_timeout_valid
  CHECK (key <> 'idle_timeout_minutes' OR value ~ '^(0|[1-9][0-9]{0,3})$');
