-- =============================================================================
-- Writing to the system admin without being signed in.
--
-- Somebody whose account is locked, or who forgot the password, writes a name and
-- a request on the sign-in page. It lands in the admin's inbox like any other
-- message, and on the admin's e-mail and WhatsApp when those are set up.
--
--   app_settings.admin_whatsapp   a number people may open a chat with (empty = not shown)
--   app_settings.admin_notify     tell the admin about every new message by e-mail / WhatsApp
--   private.whatsapp              Meta's WhatsApp Cloud API account; its token sits in the vault
-- =============================================================================

ALTER TABLE public.support_tickets ALTER COLUMN created_by DROP NOT NULL;
ALTER TABLE public.support_tickets
  ADD COLUMN IF NOT EXISTS guest_name TEXT CHECK (char_length(guest_name) BETWEEN 2 AND 80),
  ADD COLUMN IF NOT EXISTS guest_login TEXT CHECK (char_length(guest_login) <= 120),
  ADD COLUMN IF NOT EXISTS guest_phone TEXT CHECK (guest_phone ~ '^[0-9+]{6,20}$'),
  ADD COLUMN IF NOT EXISTS guest_from TEXT;           -- which device, scrambled: only used to count
ALTER TABLE public.support_tickets DROP CONSTRAINT IF EXISTS support_tickets_from_somebody;
ALTER TABLE public.support_tickets ADD CONSTRAINT support_tickets_from_somebody CHECK (created_by IS NOT NULL OR guest_name IS NOT NULL);

INSERT INTO public.app_settings (key, value) VALUES ('admin_whatsapp', ''), ('admin_notify', '{"email":true,"whatsapp":true}') ON CONFLICT (key) DO NOTHING;
CREATE OR REPLACE FUNCTION private.check_contact_settings()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO ''
AS $$
BEGIN
  IF NEW.key = 'admin_whatsapp' THEN
    NEW.value := regexp_replace(NEW.value, '[^0-9]', '', 'g');
    -- 010xxxxxxxx as people write it in Egypt becomes 2010xxxxxxxx, which WhatsApp needs.
    IF NEW.value ~ '^01[0-9]{9}$' THEN NEW.value := '2' || NEW.value; END IF;
    IF NEW.value <> '' AND NEW.value !~ '^[1-9][0-9]{7,14}$' THEN RAISE EXCEPTION 'VALIDATION: phone' USING ERRCODE = '22023'; END IF;
  ELSIF jsonb_typeof(NEW.value::jsonb -> 'email') IS DISTINCT FROM 'boolean' OR jsonb_typeof(NEW.value::jsonb -> 'whatsapp') IS DISTINCT FROM 'boolean' THEN
    RAISE EXCEPTION 'VALIDATION: admin_notify' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_check_contact_settings ON public.app_settings;
CREATE TRIGGER trg_check_contact_settings BEFORE INSERT OR UPDATE ON public.app_settings
  FOR EACH ROW WHEN (NEW.key IN ('admin_whatsapp', 'admin_notify')) EXECUTE FUNCTION private.check_contact_settings();

DROP POLICY IF EXISTS app_settings_select_anon ON public.app_settings;
CREATE POLICY app_settings_select_anon ON public.app_settings FOR SELECT TO anon USING (key IN ('admin_contact_email', 'admin_whatsapp'));
CREATE OR REPLACE FUNCTION private.is_public_setting(p_key text)
 RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO ''
AS $$ SELECT p_key IN ('admin_contact_email', 'admin_whatsapp', 'idle_timeout_minutes', 'order_flow', 'due_hours', 'shifts',
                       'common_faults', 'internal_stop_reasons', 'features', 'attendance', 'stock') $$;

-- ---------------------------------------------------------------------------
-- 1. The message from the sign-in page
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_contact_admin(p_id uuid, p_name text, p_login text, p_message text, p_phone text DEFAULT '', p_topic text DEFAULT 'other')
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_login text := lower(btrim(coalesce(p_login, '')));
  v_from text := split_part(coalesce(nullif(current_setting('request.headers', true), '')::jsonb ->> 'x-forwarded-for', ''), ',', 1);
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g'), '');
BEGIN
  IF p_id IS NULL OR char_length(btrim(coalesce(p_name, ''))) NOT BETWEEN 2 AND 80 THEN RAISE EXCEPTION 'VALIDATION: contact_name' USING ERRCODE = '22023'; END IF;
  IF char_length(btrim(coalesce(p_message, ''))) NOT BETWEEN 3 AND 1000 OR char_length(v_login) > 120 THEN RAISE EXCEPTION 'VALIDATION: contact_message' USING ERRCODE = '22023'; END IF;
  IF v_phone IS NOT NULL AND v_phone !~ '^[0-9+]{6,20}$' THEN RAISE EXCEPTION 'VALIDATION: phone' USING ERRCODE = '22023'; END IF;
  -- The page sends the same id again when the first answer was lost.
  IF EXISTS (SELECT 1 FROM public.support_tickets WHERE id = p_id) THEN RETURN; END IF;
  -- Anybody on the network can reach this, so it cannot fill the inbox.
  PERFORM pg_advisory_xact_lock(hashtext('contact_admin'));
  IF (SELECT count(*) FROM public.support_tickets WHERE created_by IS NULL AND created_at > now() - interval '1 hour') >= 60
     OR (SELECT count(*) FROM public.support_tickets WHERE created_by IS NULL AND created_at > now() - interval '1 hour'
         AND CASE WHEN v_login <> '' THEN guest_login = v_login ELSE lower(guest_name) = lower(btrim(p_name)) END) >= 3
     -- One device cannot use up everybody's turn.
     OR (v_from <> '' AND (SELECT count(*) FROM public.support_tickets WHERE guest_from = md5(v_from) AND created_at > now() - interval '1 hour') >= 10) THEN
    RAISE EXCEPTION 'TOO_MANY: contact' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO public.support_tickets (id, kind, subject, body, created_by, guest_name, guest_login, guest_phone, guest_from)
  VALUES (p_id, 'message',
    CASE p_topic WHEN 'locked' THEN 'حساب مقفول' WHEN 'password' THEN 'نسي كلمة السر' ELSE 'رسالة من شاشة الدخول' END,
    btrim(p_message), NULL, btrim(p_name), nullif(v_login, ''), v_phone, nullif(md5(v_from), md5('')));
END $$;
REVOKE EXECUTE ON FUNCTION public.rpc_contact_admin(uuid, text, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_contact_admin(uuid, text, text, text, text, text) TO anon, authenticated;

-- The inbox also shows who the account belongs to, when the code or e-mail matches one.
CREATE OR REPLACE VIEW public.v_support_inbox WITH (security_invoker = true) AS
SELECT t.id, t.kind, t.category, t.subject, t.body, t.status, t.created_by, t.created_at, t.updated_at, t.admin_reply, t.replied_by, t.replied_at,
  coalesce(up.full_name, t.guest_name) AS full_name, coalesce(up.role, g.role) AS role, coalesce(up.department, g.department) AS department,
  t.guest_login, t.guest_phone, g.id AS account_id, g.full_name AS account_name, g.is_active AS account_active
FROM public.support_tickets t
LEFT JOIN public.user_profiles up ON up.id = t.created_by
LEFT JOIN LATERAL (
  SELECT p.id, p.full_name, p.role, p.department, p.is_active FROM public.user_profiles p
  WHERE t.created_by IS NULL AND t.guest_login IS NOT NULL
    AND (lower(p.email) IN (t.guest_login, t.guest_login || '@energya.local') OR lower(p.employee_code) = t.guest_login)
  ORDER BY p.is_active DESC LIMIT 1) g ON true;
REVOKE ALL ON public.v_support_inbox FROM PUBLIC, anon;
GRANT SELECT ON public.v_support_inbox TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. WhatsApp through Meta's Cloud API. Off until the admin fills it in.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS private.whatsapp (
  one BOOLEAN PRIMARY KEY DEFAULT true CHECK (one),
  api_url TEXT NOT NULL DEFAULT 'https://graph.facebook.com/v27.0',
  phone_id TEXT NOT NULL DEFAULT '',          -- "Phone number ID" of the company's sender number
  token_id UUID,                              -- in vault.secrets
  template TEXT NOT NULL DEFAULT 'cmms_new_message',
  language TEXT NOT NULL DEFAULT 'ar',
  to_number TEXT NOT NULL DEFAULT '',         -- who is told
  last_request BIGINT,
  last_at TIMESTAMPTZ
);
INSERT INTO private.whatsapp DEFAULT VALUES ON CONFLICT DO NOTHING;
REVOKE ALL ON private.whatsapp FROM PUBLIC, anon, authenticated;

-- The template has two blanks: who, and what. Meta refuses new lines in them.
CREATE OR REPLACE FUNCTION private.whatsapp_send(p_who text, p_what text)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v private.whatsapp;
  v_token text;
  v_request bigint;
BEGIN
  SELECT * INTO v FROM private.whatsapp;
  v_token := (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE id = v.token_id);
  IF v.phone_id = '' OR v.to_number = '' OR coalesce(v_token, '') = '' THEN RETURN false; END IF;
  v_request := net.http_post(url := v.api_url || '/' || v.phone_id || '/messages', timeout_milliseconds := 15000,
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_token),
    body := jsonb_build_object('messaging_product', 'whatsapp', 'to', v.to_number, 'type', 'template', 'template', jsonb_build_object(
      'name', v.template, 'language', jsonb_build_object('code', v.language), 'components', jsonb_build_array(jsonb_build_object('type', 'body', 'parameters', jsonb_build_array(
        jsonb_build_object('type', 'text', 'text', left(btrim(regexp_replace(p_who, '\s+', ' ', 'g')), 120)),
        jsonb_build_object('type', 'text', 'text', left(btrim(regexp_replace(p_what, '\s+', ' ', 'g')), 600))))))));
  UPDATE private.whatsapp SET last_request = v_request, last_at = now() WHERE one;
  RETURN true;
END $$;
REVOKE EXECUTE ON FUNCTION private.whatsapp_send(text, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.rpc_admin_whatsapp()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  IF NOT private.is_admin() OR private.must_change_password() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  RETURN (SELECT jsonb_build_object('phone_id', v.phone_id, 'template', v.template, 'language', v.language, 'to_number', v.to_number, 'has_token', v.token_id IS NOT NULL, 'last_at', v.last_at,
      'last_status', r.status_code, 'last_error', CASE WHEN r.id IS NOT NULL AND coalesce(r.status_code, 0) NOT BETWEEN 200 AND 299 THEN left(coalesce(r.error_msg, r.content, ''), 300) END)
    FROM private.whatsapp v LEFT JOIN net._http_response r ON r.id = v.last_request);
END $$;

CREATE OR REPLACE FUNCTION public.rpc_admin_save_whatsapp(p jsonb)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v private.whatsapp;
  v_token text := p ->> 'token';      -- absent = keep, empty = remove
  v_to text := regexp_replace(coalesce(p ->> 'to_number', ''), '[^0-9]', '', 'g');
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF v_to ~ '^01[0-9]{9}$' THEN v_to := '2' || v_to; END IF;
  IF (v_to <> '' AND v_to !~ '^[1-9][0-9]{7,14}$') THEN RAISE EXCEPTION 'VALIDATION: phone' USING ERRCODE = '22023'; END IF;
  IF coalesce(p ->> 'phone_id', '') !~ '^[0-9]{0,30}$' OR coalesce(p ->> 'template', '') !~ '^[a-z0-9_]{1,100}$' OR coalesce(p ->> 'language', '') !~ '^[a-z]{2}(_[A-Z]{2})?$' THEN
    RAISE EXCEPTION 'VALIDATION: whatsapp' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v FROM private.whatsapp FOR UPDATE;
  IF v_token IS NOT NULL THEN
    IF v.token_id IS NOT NULL THEN DELETE FROM vault.secrets WHERE id = v.token_id; END IF;
    v.token_id := CASE WHEN btrim(v_token) = '' THEN NULL ELSE vault.create_secret(btrim(v_token)) END;
  END IF;
  UPDATE private.whatsapp SET phone_id = p ->> 'phone_id', template = p ->> 'template', language = p ->> 'language', to_number = v_to, token_id = v.token_id WHERE one;
  PERFORM private.admin_log(auth.uid(), 'whatsapp.update', NULL, jsonb_build_object('phone_id', p ->> 'phone_id', 'token_changed', v_token IS NOT NULL));
END $$;

CREATE OR REPLACE FUNCTION public.rpc_admin_test_whatsapp()
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF NOT private.whatsapp_send('تجربة', 'لو الرسالة دي وصلتك يبقى الواتساب شغال') THEN RAISE EXCEPTION 'VALIDATION: whatsapp_missing' USING ERRCODE = '22023'; END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 3. Telling the admin about a new message
-- ---------------------------------------------------------------------------
ALTER TABLE public.report_mails DROP CONSTRAINT IF EXISTS report_mails_kind_check;
ALTER TABLE public.report_mails ADD CONSTRAINT report_mails_kind_check CHECK (kind IN ('daily', 'test', 'notice'));
ALTER TABLE public.report_mails ADD COLUMN IF NOT EXISTS notice JSONB;    -- {"subject", "lines": [[label, value]]}

CREATE OR REPLACE FUNCTION public.mail_take(p_key text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v private.mail_server;
  v_mails jsonb;
BEGIN
  SELECT * INTO v FROM private.mail_server;
  IF p_key IS DISTINCT FROM v.worker_key THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  WITH due AS (SELECT id FROM public.report_mails WHERE status = 'waiting' ORDER BY created_at LIMIT 20 FOR UPDATE SKIP LOCKED),
       taken AS (UPDATE public.report_mails m SET status = 'sending', attempts = attempts + 1, updated_at = now() FROM due WHERE m.id = due.id RETURNING m.*)
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', id, 'to', to_email, 'kind', kind, 'notice', notice,
    'data', CASE WHEN kind <> 'notice' AND user_id IS NOT NULL THEN private.report_data(user_id, day - 1) END)), '[]')
  INTO v_mails FROM taken;
  RETURN jsonb_build_object('mails', v_mails, 'server', jsonb_build_object('host', v.host, 'port', v.port, 'security', v.security, 'username', v.username,
    'password', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE id = v.password_id), 'from_email', v.from_email, 'from_name', v.from_name, 'site_url', v.site_url, 'ca_cert', v.ca_cert));
END $$;

CREATE OR REPLACE FUNCTION private.tell_admin_about_message()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_how jsonb := coalesce(private.setting('admin_notify')::jsonb, '{}');
  v_who text := coalesce((SELECT full_name FROM public.user_profiles WHERE id = NEW.created_by), NEW.guest_name) || CASE WHEN NEW.guest_login IS NOT NULL THEN ' (' || NEW.guest_login || ')' ELSE '' END;
  v_email text := private.setting('admin_contact_email');
BEGIN
  -- Mail and WhatsApp are extras: whatever happens to them, the message is in the inbox.
  BEGIN
    IF (v_how ->> 'email')::boolean AND coalesce(v_email, '') LIKE '%@%' AND (SELECT host <> '' FROM private.mail_server) THEN
      INSERT INTO public.report_mails (day, kind, to_email, notice) VALUES ((now() AT TIME ZONE 'Africa/Cairo')::date, 'notice', v_email, jsonb_build_object(
        'subject', NEW.subject || ' - ' || v_who,
        'lines', jsonb_build_array(jsonb_build_array('من', v_who), jsonb_build_array('الموبايل', coalesce(NEW.guest_phone, '-')), jsonb_build_array('الموضوع', NEW.subject), jsonb_build_array('الرسالة', NEW.body))));
      PERFORM private.wake_mail_sender();
    END IF;
  EXCEPTION WHEN others THEN RAISE WARNING 'message mail: %', SQLERRM; END;
  BEGIN
    IF (v_how ->> 'whatsapp')::boolean THEN PERFORM private.whatsapp_send(v_who, NEW.subject || ': ' || NEW.body); END IF;
  EXCEPTION WHEN others THEN RAISE WARNING 'message whatsapp: %', SQLERRM; END;
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS trg_tell_admin_about_message ON public.support_tickets;
CREATE TRIGGER trg_tell_admin_about_message AFTER INSERT ON public.support_tickets FOR EACH ROW EXECUTE FUNCTION private.tell_admin_about_message();

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['rpc_admin_whatsapp()', 'rpc_admin_save_whatsapp(jsonb)', 'rpc_admin_test_whatsapp()'] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION public.' || f || ' FROM PUBLIC, anon';
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.' || f || ' TO authenticated';
  END LOOP;
END $$;

NOTIFY pgrst, 'reload schema';
