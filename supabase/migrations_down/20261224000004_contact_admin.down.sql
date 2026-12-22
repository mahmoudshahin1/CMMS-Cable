-- Undoes 20261224000004_contact_admin.sql. Messages written on the sign-in page, the WhatsApp details and their settings are lost.
-- Run it in one transaction: psql -1 -f <this file>

SET LOCAL check_function_bodies = off;

DELETE FROM vault.secrets WHERE id IN (SELECT token_id FROM private.whatsapp);
DELETE FROM public.report_mails WHERE kind = 'notice';
DROP TRIGGER IF EXISTS trg_check_contact_settings ON public.app_settings;
DROP TRIGGER IF EXISTS trg_tell_admin_about_message ON public.support_tickets;
DROP POLICY IF EXISTS "app_settings_select_anon" ON public.app_settings;
ALTER TABLE public.support_tickets DROP CONSTRAINT IF EXISTS support_tickets_from_somebody;
ALTER TABLE public.support_tickets DROP CONSTRAINT IF EXISTS support_tickets_guest_login_check;
ALTER TABLE public.support_tickets DROP CONSTRAINT IF EXISTS support_tickets_guest_name_check;
ALTER TABLE public.support_tickets DROP CONSTRAINT IF EXISTS support_tickets_guest_phone_check;
ALTER TABLE public.report_mails DROP CONSTRAINT IF EXISTS report_mails_kind_check;
DROP VIEW IF EXISTS public.v_support_inbox;
DROP TABLE IF EXISTS private.whatsapp CASCADE;
DELETE FROM public.app_settings WHERE key = 'admin_notify';
DELETE FROM public.app_settings WHERE key = 'admin_whatsapp';

CREATE OR REPLACE FUNCTION private.is_public_setting(p_key text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ SELECT p_key IN ('admin_contact_email', 'idle_timeout_minutes', 'order_flow', 'due_hours', 'shifts',
                       'common_faults', 'internal_stop_reasons', 'features', 'attendance', 'stock') $function$;

CREATE OR REPLACE FUNCTION public.mail_take(p_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v private.mail_server;
  v_mails jsonb;
BEGIN
  SELECT * INTO v FROM private.mail_server;
  IF p_key IS DISTINCT FROM v.worker_key THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  WITH due AS (SELECT id FROM public.report_mails WHERE status = 'waiting' ORDER BY created_at LIMIT 20 FOR UPDATE SKIP LOCKED),
       taken AS (UPDATE public.report_mails m SET status = 'sending', attempts = attempts + 1, updated_at = now() FROM due WHERE m.id = due.id RETURNING m.*)
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', id, 'to', to_email, 'kind', kind, 'data', CASE WHEN user_id IS NOT NULL THEN private.report_data(user_id, day - 1) END)), '[]')
  INTO v_mails FROM taken;
  RETURN jsonb_build_object('mails', v_mails, 'server', jsonb_build_object('host', v.host, 'port', v.port, 'security', v.security, 'username', v.username,
    'password', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE id = v.password_id), 'from_email', v.from_email, 'from_name', v.from_name, 'site_url', v.site_url, 'ca_cert', v.ca_cert));
END $function$;

DROP FUNCTION IF EXISTS private.check_contact_settings() CASCADE;
DROP FUNCTION IF EXISTS private.tell_admin_about_message() CASCADE;
DROP FUNCTION IF EXISTS private.whatsapp_send(text, text) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_admin_save_whatsapp(jsonb) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_admin_test_whatsapp() CASCADE;
DROP FUNCTION IF EXISTS public.rpc_admin_whatsapp() CASCADE;
DROP FUNCTION IF EXISTS public.rpc_contact_admin(uuid, text, text, text, text, text) CASCADE;
ALTER TABLE public.report_mails DROP COLUMN IF EXISTS notice;
ALTER TABLE public.support_tickets DROP COLUMN IF EXISTS guest_from;
ALTER TABLE public.support_tickets DROP COLUMN IF EXISTS guest_login;
ALTER TABLE public.support_tickets DROP COLUMN IF EXISTS guest_name;
ALTER TABLE public.support_tickets DROP COLUMN IF EXISTS guest_phone;
DELETE FROM public.support_tickets WHERE created_by IS NULL;
ALTER TABLE public.support_tickets ALTER COLUMN created_by SET NOT NULL;

CREATE VIEW public.v_support_inbox WITH (security_invoker=true) AS
 SELECT t.id,
    t.kind,
    t.category,
    t.subject,
    t.body,
    t.status,
    t.created_by,
    t.created_at,
    t.updated_at,
    t.admin_reply,
    t.replied_by,
    t.replied_at,
    up.full_name,
    up.role,
    up.department
   FROM (support_tickets t
     LEFT JOIN user_profiles up ON ((up.id = t.created_by)));
REVOKE ALL ON public.v_support_inbox FROM PUBLIC, anon, authenticated, service_role;
GRANT DELETE, INSERT, MAINTAIN, SELECT, UPDATE ON TABLE public.v_support_inbox TO authenticated;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.v_support_inbox TO service_role;
ALTER TABLE public.report_mails ADD CONSTRAINT report_mails_kind_check CHECK ((kind = ANY (ARRAY['daily'::text, 'test'::text]))) NOT VALID;

CREATE POLICY app_settings_select_anon ON public.app_settings AS PERMISSIVE FOR SELECT TO anon
  USING ((key = 'admin_contact_email'::text));
