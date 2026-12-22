-- =============================================================================
-- A morning e-mail to each chosen engineer with yesterday's report of their machines.
--
--   app_settings.daily_report  on/off, time (09:00), days of the week  (admin only)
--   report_recipients          who gets it, and for which machines
--   report_mails               every message: waiting, sent or failed, and why
--   private.mail_server        the company mail server; its password sits in the vault
--
-- pg_cron looks every five minutes, writes the messages that are due, and calls
-- the daily-report function, which collects and sends them.
-- =============================================================================
INSERT INTO public.app_settings (key, value) VALUES ('daily_report', '{"enabled":false,"time":"09:00","days":[0,1,2,3,4,6]}') ON CONFLICT (key) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.report_recipients (
  user_id UUID PRIMARY KEY REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  email TEXT NOT NULL DEFAULT '' CHECK (email = '' OR email ~ '^[^[:space:]@<>,;]+@[^[:space:]@<>,;]+\.[^[:space:]@<>,;]+$'),   -- empty = the sign-in address
  -- Nothing chosen = the departments and machines this person already has.
  departments TEXT[] NOT NULL DEFAULT '{}',
  machine_ids TEXT[] NOT NULL DEFAULT '{}',
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.report_mails (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  day DATE NOT NULL,                     -- the day it was due
  kind TEXT NOT NULL CHECK (kind IN ('daily', 'test')),
  user_id UUID REFERENCES public.user_profiles(id) ON DELETE SET NULL,
  to_email TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'waiting' CHECK (status IN ('waiting', 'sending', 'sent', 'failed')),
  attempts INT NOT NULL DEFAULT 0,
  error TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS report_mails_once_a_day ON public.report_mails (day, user_id) WHERE kind = 'daily';
CREATE INDEX IF NOT EXISTS idx_report_mails_created ON public.report_mails (created_at DESC);

CREATE TABLE IF NOT EXISTS private.mail_server (
  one BOOLEAN PRIMARY KEY DEFAULT true CHECK (one),
  host TEXT NOT NULL DEFAULT '',
  port INT NOT NULL DEFAULT 587 CHECK (port BETWEEN 1 AND 65535),
  security TEXT NOT NULL DEFAULT 'starttls' CHECK (security IN ('starttls', 'tls', 'none')),
  username TEXT NOT NULL DEFAULT '',
  password_id UUID,                       -- in vault.secrets
  from_email TEXT NOT NULL DEFAULT '',
  from_name TEXT NOT NULL DEFAULT 'Energya Cable Maintenance',
  site_url TEXT NOT NULL DEFAULT '',
  ca_cert TEXT NOT NULL DEFAULT '',       -- the company's own certificate authority, if the mail server uses one
  worker_url TEXT NOT NULL DEFAULT 'http://functions:9000/daily-report',
  api_key TEXT NOT NULL DEFAULT '',       -- the public site key, needed to pass the function gateway
  worker_key TEXT NOT NULL DEFAULT encode(extensions.gen_random_bytes(32), 'hex')
);
ALTER TABLE private.mail_server ADD COLUMN IF NOT EXISTS ca_cert TEXT NOT NULL DEFAULT '';
INSERT INTO private.mail_server DEFAULT VALUES ON CONFLICT DO NOTHING;
REVOKE ALL ON private.mail_server FROM PUBLIC, anon, authenticated;

ALTER TABLE public.report_recipients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_mails ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.report_recipients, public.report_mails FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.report_recipients TO authenticated;
GRANT SELECT ON public.report_mails TO authenticated;
GRANT ALL ON public.report_recipients, public.report_mails TO service_role;
DROP POLICY IF EXISTS report_recipients_admin ON public.report_recipients;
CREATE POLICY report_recipients_admin ON public.report_recipients FOR ALL TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));
DROP POLICY IF EXISTS report_mails_admin ON public.report_mails;
CREATE POLICY report_mails_admin ON public.report_mails FOR SELECT TO authenticated USING ((SELECT private.is_admin()));
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.report_recipients;
CREATE TRIGGER trg_log_setup_change AFTER INSERT OR UPDATE OR DELETE ON public.report_recipients FOR EACH ROW EXECUTE FUNCTION private.log_setup_change();

-- ---------------------------------------------------------------------------
-- 1. What one person's report says
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.report_machines(p_user uuid)
 RETURNS SETOF text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  WITH r AS (SELECT departments, machine_ids, cardinality(departments) + cardinality(machine_ids) > 0 AS chosen FROM public.report_recipients WHERE user_id = p_user),
       u AS (SELECT * FROM public.user_profiles WHERE id = p_user),
       own AS (SELECT d.code FROM public.factory_departments d WHERE private.user_owns_department(p_user, d.code)
               UNION SELECT department FROM public.department_engineers WHERE user_id = p_user)
  SELECT m.id FROM public.machines m
  WHERE CASE WHEN (SELECT chosen FROM r) THEN m.department = ANY ((SELECT departments FROM r)::text[]) OR m.id = ANY ((SELECT machine_ids FROM r)::text[])
             WHEN EXISTS (SELECT 1 FROM public.user_machine_assignments a WHERE a.user_id = p_user) THEN
               m.id IN (SELECT machine_id FROM public.user_machine_assignments WHERE user_id = p_user) OR m.department IN (SELECT department FROM public.department_engineers WHERE user_id = p_user)
             WHEN EXISTS (SELECT 1 FROM own) THEN m.department IN (SELECT code FROM own)
             -- Maintenance and managers without a department look after every machine.
             ELSE upper(private.effective_role((SELECT role FROM u))) NOT IN ('OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER') END
$$;

CREATE OR REPLACE FUNCTION private.report_data(p_user uuid, p_day date)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_from timestamptz := p_day::timestamp AT TIME ZONE 'Africa/Cairo';
  v_to timestamptz := (p_day + 1)::timestamp AT TIME ZONE 'Africa/Cairo';
  v_ids text[] := ARRAY(SELECT private.report_machines(p_user));
  -- Internal stops are production's business: maintenance supervisors and technicians do not get them.
  v_internal boolean := (SELECT upper(private.effective_role(role)) NOT IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'TECHNICIAN', 'MAINTENANCE_TECH') FROM public.user_profiles WHERE id = p_user);
BEGIN
  RETURN jsonb_build_object(
    'name', (SELECT full_name FROM public.user_profiles WHERE id = p_user),
    'day', p_day, 'internal', v_internal,
    'machines', (SELECT coalesce(jsonb_agg(jsonb_build_object('code', r.code, 'name', r.name, 'department', coalesce(d.name_ar, r.department), 'status', r.status,
        'running', CASE WHEN r.calendar_hours > 0 THEN least(CASE WHEN r.downtime_hours > 0 THEN 99 ELSE 100 END, round((r.calendar_hours - r.downtime_hours - CASE WHEN v_internal THEN r.internal_stop_hours ELSE 0 END) / r.calendar_hours * 100)) ELSE 0 END,
        'breakdown_hours', r.downtime_hours, 'breakdowns', r.breakdown_count, 'internal_hours', CASE WHEN v_internal THEN r.internal_stop_hours ELSE 0 END)
        ORDER BY r.downtime_hours DESC, r.internal_stop_hours DESC, r.code), '[]')
      FROM public.rpc_machine_report(v_from, v_to) r LEFT JOIN public.factory_departments d ON d.code = r.department WHERE r.machine_id = ANY (v_ids)),
    'stops', (SELECT coalesce(jsonb_agg(jsonb_build_object('order', e.work_order_code, 'code', e.code, 'title', e.title, 'kind', e.kind, 'hours', e.hours, 'technician', e.technician, 'open', e.ended_at IS NULL)
        ORDER BY e.hours DESC), '[]')
      FROM public.rpc_stop_events(v_from, v_to) e WHERE e.machine_id = ANY (v_ids) AND e.hours > 0 AND (v_internal OR e.kind <> 'internal')),
    'open', (SELECT coalesce(jsonb_agg(jsonb_build_object('order', w.code, 'code', m.code, 'title', w.title, 'status', w.status, 'priority', w.priority,
        'hours', round(extract(epoch FROM now() - w.created_at) / 3600), 'late', coalesce(w.due_at < now(), false)) ORDER BY w.created_at), '[]')
      FROM public.work_orders w JOIN public.machines m ON m.id = w.machine_id
      WHERE w.machine_id = ANY (v_ids) AND w.type IN ('breakdown', 'corrective') AND w.status <> 'verifiedClosed'));
END $$;

CREATE OR REPLACE FUNCTION public.rpc_admin_report_preview(p_user_id uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  IF NOT private.is_admin() OR private.must_change_password() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  RETURN private.report_data(p_user_id, (now() AT TIME ZONE 'Africa/Cairo')::date - 1);
END $$;

-- ---------------------------------------------------------------------------
-- 2. The mail server, as the admin sees it (never the password)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_admin_mail_server()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  IF NOT private.is_admin() OR private.must_change_password() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  RETURN (SELECT jsonb_build_object('host', host, 'port', port, 'security', security, 'username', username, 'from_email', from_email, 'from_name', from_name, 'ca_cert', ca_cert,
    'has_password', password_id IS NOT NULL, 'scheduled', EXISTS (SELECT 1 FROM pg_catalog.pg_extension WHERE extname = 'pg_cron')) FROM private.mail_server);
END $$;

CREATE OR REPLACE FUNCTION public.rpc_admin_save_mail_server(p jsonb)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v private.mail_server;
  v_password text := p ->> 'password';     -- absent = keep, empty = remove
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT * INTO v FROM private.mail_server FOR UPDATE;
  IF p ->> 'host' ~ '[[:space:]/]' OR coalesce(p ->> 'from_email', '') !~ '^[^[:space:]@<>]+@[^[:space:]@<>]+$' OR p ->> 'from_name' ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'VALIDATION: mail_server' USING ERRCODE = '22023';
  END IF;
  -- A new server must not be handed the old server's password.
  IF v_password IS NULL AND (lower(btrim(p ->> 'host')) <> lower(v.host) OR btrim(coalesce(p ->> 'username', '')) <> v.username) THEN v_password := ''; END IF;
  IF v_password IS NOT NULL THEN
    IF v.password_id IS NOT NULL THEN DELETE FROM vault.secrets WHERE id = v.password_id; END IF;
    v.password_id := CASE WHEN v_password = '' THEN NULL ELSE vault.create_secret(v_password) END;
  END IF;
  UPDATE private.mail_server SET host = btrim(p ->> 'host'), port = (p ->> 'port')::int, security = p ->> 'security', username = btrim(coalesce(p ->> 'username', '')),
    password_id = v.password_id, from_email = btrim(p ->> 'from_email'), from_name = btrim(coalesce(p ->> 'from_name', '')),
    site_url = left(coalesce(p ->> 'site_url', site_url), 200), ca_cert = left(btrim(coalesce(p ->> 'ca_cert', ca_cert)), 20000), api_key = coalesce(nullif(p ->> 'api_key', ''), api_key)
  WHERE one;
  PERFORM private.admin_log(auth.uid(), 'mail_server.update', NULL, (p - 'password' - 'api_key' - 'ca_cert') || jsonb_build_object('password_changed', p ? 'password'));
END $$;

-- ---------------------------------------------------------------------------
-- 3. Writing the messages that are due, and waking the sender
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.wake_mail_sender()
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE v private.mail_server;
BEGIN
  SELECT * INTO v FROM private.mail_server;
  IF v.host = '' THEN RETURN; END IF;
  PERFORM net.http_post(url := v.worker_url, body := '{}'::jsonb, timeout_milliseconds := 120000,
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v.api_key, 'x-worker-key', v.worker_key));
END $$;

CREATE OR REPLACE FUNCTION private.queue_daily_reports()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v jsonb := private.setting('daily_report')::jsonb;
  v_now timestamp := now() AT TIME ZONE 'Africa/Cairo';
  n int := 0;
BEGIN
  IF coalesce((v ->> 'enabled')::boolean, false) AND v_now::time >= (v ->> 'time')::time AND (v -> 'days') @> to_jsonb(extract(dow FROM v_now)::int) THEN
    INSERT INTO public.report_mails (day, kind, user_id, to_email)
    SELECT v_now::date, 'daily', r.user_id, coalesce(nullif(r.email, ''), u.email, '')
    FROM public.report_recipients r JOIN public.user_profiles u ON u.id = r.user_id
    WHERE r.is_active AND u.is_active
    ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS n = ROW_COUNT;
  END IF;
  -- Three tries, ten minutes apart; a message left half-way is taken up again.
  UPDATE public.report_mails SET status = 'waiting', updated_at = now()
  WHERE status IN ('failed', 'sending') AND kind = 'daily' AND attempts < 3 AND day = v_now::date AND updated_at < now() - interval '10 minutes';
  IF EXISTS (SELECT 1 FROM public.report_mails WHERE status = 'waiting') THEN PERFORM private.wake_mail_sender(); END IF;
  RETURN n;
END $$;

CREATE OR REPLACE FUNCTION public.rpc_admin_send_report(p_user_id uuid, p_to text)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF (SELECT host FROM private.mail_server) = '' THEN RAISE EXCEPTION 'VALIDATION: mail_server_missing' USING ERRCODE = '22023'; END IF;
  IF p_to !~ '^[^[:space:]@<>,;]+@[^[:space:]@<>,;]+\.[^[:space:]@<>,;]+$' THEN RAISE EXCEPTION 'VALIDATION: email' USING ERRCODE = '22023'; END IF;
  INSERT INTO public.report_mails (day, kind, user_id, to_email) VALUES ((now() AT TIME ZONE 'Africa/Cairo')::date, 'test', p_user_id, p_to) RETURNING id INTO v_id;
  PERFORM private.wake_mail_sender();
  RETURN v_id;
END $$;

-- For the sender only (service role, and the key it was called with).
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
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', id, 'to', to_email, 'kind', kind, 'data', CASE WHEN user_id IS NOT NULL THEN private.report_data(user_id, day - 1) END)), '[]')
  INTO v_mails FROM taken;
  RETURN jsonb_build_object('mails', v_mails, 'server', jsonb_build_object('host', v.host, 'port', v.port, 'security', v.security, 'username', v.username,
    'password', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE id = v.password_id), 'from_email', v.from_email, 'from_name', v.from_name, 'site_url', v.site_url, 'ca_cert', v.ca_cert));
END $$;
CREATE OR REPLACE FUNCTION public.mail_done(p_key text, p_id uuid, p_error text DEFAULT '')
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  IF p_key IS DISTINCT FROM (SELECT worker_key FROM private.mail_server) THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  UPDATE public.report_mails SET status = CASE WHEN coalesce(p_error, '') = '' THEN 'sent' ELSE 'failed' END, error = left(coalesce(p_error, ''), 500), updated_at = now() WHERE id = p_id;
END $$;

CREATE OR REPLACE FUNCTION private.check_daily_report_setting()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO ''
AS $$
DECLARE v jsonb := NEW.value::jsonb;
BEGIN
  IF coalesce(jsonb_typeof(v -> 'enabled'), '') <> 'boolean' OR coalesce(v ->> 'time', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' OR coalesce(jsonb_typeof(v -> 'days'), '') <> 'array' THEN
    RAISE EXCEPTION 'VALIDATION: daily_report' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_check_daily_report_setting ON public.app_settings;
CREATE TRIGGER trg_check_daily_report_setting BEFORE INSERT OR UPDATE ON public.app_settings FOR EACH ROW WHEN (NEW.key = 'daily_report')
  EXECUTE FUNCTION private.check_daily_report_setting();

-- ---------------------------------------------------------------------------
-- 4. The clock
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.every_five_minutes()
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  PERFORM private.auto_close_orders();
  PERFORM private.queue_daily_reports();
END $$;

DO $$ BEGIN
  CREATE EXTENSION IF NOT EXISTS pg_cron;
  PERFORM cron.schedule('cmms-every-five-minutes', '*/5 * * * *', 'SELECT private.every_five_minutes()');
  PERFORM cron.schedule('cmms-clean-history', '30 2 * * *', $c$DELETE FROM cron.job_run_details WHERE end_time < now() - interval '7 days'; DELETE FROM public.report_mails WHERE created_at < now() - interval '90 days'$c$);
EXCEPTION WHEN others THEN
  RAISE WARNING 'pg_cron is not available (%). Run this from the server''s own scheduler every five minutes: SELECT private.every_five_minutes();', SQLERRM;
END $$;

-- ---------------------------------------------------------------------------
-- 5. One call that tells an app what this person may do and how things are set
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_app_config()
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT jsonb_build_object(
    'role', upper(u.role),
    'acts_as', upper(private.effective_role(u.role)),
    'is_admin', upper(u.role) = 'ADMIN',
    'permissions', (SELECT coalesce(jsonb_agg(a.code ORDER BY a.sort), '[]') FROM public.permission_actions a WHERE private.role_has(u.role, a.code)),
    'can_do_work', (SELECT coalesce(jsonb_agg(p.role_code), '[]') FROM public.role_permissions p WHERE p.action = 'order_execute'),
    'attendance', u.is_active AND (upper(u.role) = 'ADMIN' AND private.setting('attendance')::jsonb ->> 'status' <> 'off'
                  OR private.setting('attendance')::jsonb ->> 'status' = 'on' AND private.role_has(u.role, 'attendance_manage')),
    -- Is there any kind of request open to this person at all?
    'requests_open', EXISTS (SELECT 1 FROM public.request_flows f WHERE f.status = 'active' OR (f.status = 'trial' AND upper(u.role) = 'ADMIN')),
    'settings', (SELECT jsonb_object_agg(s.key, s.value) FROM public.app_settings s WHERE private.is_public_setting(s.key)))
  FROM public.user_profiles u WHERE u.id = auth.uid() AND u.is_active
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['rpc_admin_report_preview(uuid)', 'rpc_admin_mail_server()', 'rpc_admin_save_mail_server(jsonb)', 'rpc_admin_send_report(uuid,text)', 'rpc_app_config()'] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION public.' || f || ' FROM PUBLIC, anon';
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.' || f || ' TO authenticated';
  END LOOP;
  FOREACH f IN ARRAY ARRAY['mail_take(text)', 'mail_done(text,uuid,text)'] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION public.' || f || ' FROM PUBLIC, anon, authenticated';
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.' || f || ' TO service_role';
  END LOOP;
  FOREACH f IN ARRAY ARRAY['report_machines(uuid)', 'report_data(uuid,date)', 'wake_mail_sender()', 'queue_daily_reports()', 'every_five_minutes()'] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION private.' || f || ' FROM PUBLIC';
  END LOOP;
END $$;
NOTIFY pgrst, 'reload schema';
