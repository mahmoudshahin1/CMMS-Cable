-- Notifications reach a phone that is closed: the server sends them through Google's FCM.
--   * the admin pastes the Firebase service account key once, in the admin page; it sits
--     in the vault and is never shown again;
--   * the database wakes the sender function for every new notification, and each minute
--     while one is still waiting (three tries);
--   * a phone signs out when the shift changes, so only phones signed in since the last
--     change are sent to.

ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS pushed_at timestamptz,
  ADD COLUMN IF NOT EXISTS push_attempts integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS push_claimed_at timestamptz;
CREATE INDEX IF NOT EXISTS idx_notifications_unpushed ON public.notifications (created_at) WHERE pushed_at IS NULL;

CREATE TABLE IF NOT EXISTS private.push (
  one boolean PRIMARY KEY DEFAULT true CHECK (one),
  enabled boolean NOT NULL DEFAULT false,
  account_id uuid,                              -- the whole service account key, in vault.secrets
  project_id text NOT NULL DEFAULT '',
  worker_url text NOT NULL DEFAULT 'http://functions:9000/push',
  api_key text NOT NULL DEFAULT '',             -- the public site key, needed to pass the function gateway
  worker_key text NOT NULL DEFAULT encode(extensions.gen_random_bytes(32), 'hex'),
  last_at timestamptz,
  last_error text NOT NULL DEFAULT ''
);
INSERT INTO private.push DEFAULT VALUES ON CONFLICT DO NOTHING;
REVOKE ALL ON private.push FROM PUBLIC, anon, authenticated;

-- A phone is shared by shifts: its address goes to whoever signed in last, even if the
-- person before never signed out.
CREATE OR REPLACE FUNCTION public.rpc_register_device(p_token text, p_platform text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING ERRCODE = '42501'; END IF;
  IF coalesce(length(p_token), 0) NOT BETWEEN 10 AND 4096 OR p_platform NOT IN ('android', 'ios', 'web') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: device' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO public.device_tokens (user_id, fcm_token, platform, last_seen_at)
  VALUES (auth.uid(), p_token, p_platform, now())
  ON CONFLICT (fcm_token) DO UPDATE SET user_id = EXCLUDED.user_id, platform = EXCLUDED.platform, last_seen_at = now();
END $$;
REVOKE ALL ON FUNCTION public.rpc_register_device(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_register_device(text, text) TO authenticated;

-- When the shift now running started.
CREATE OR REPLACE FUNCTION private.last_shift_change(p_now timestamptz DEFAULT now())
RETURNS timestamptz LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT max(((p_now AT TIME ZONE 'Africa/Cairo')::date - d.back + (c.v ->> s.name)::time) AT TIME ZONE 'Africa/Cairo')
  FROM (SELECT coalesce(private.setting('shifts')::jsonb, '{"shift1":"07:30","shift2":"15:30","shift3":"23:30"}'::jsonb) AS v) c,
       (VALUES ('shift1'), ('shift2'), ('shift3')) AS s(name),
       (VALUES (0), (1)) AS d(back)
  WHERE ((p_now AT TIME ZONE 'Africa/Cairo')::date - d.back + (c.v ->> s.name)::time) AT TIME ZONE 'Africa/Cairo' <= p_now
$$;

CREATE OR REPLACE FUNCTION private.wake_push()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v private.push;
BEGIN
  SELECT * INTO v FROM private.push;
  IF NOT v.enabled OR v.account_id IS NULL OR v.worker_url = '' THEN RETURN; END IF;
  PERFORM net.http_post(url := v.worker_url, body := '{}'::jsonb, timeout_milliseconds := 60000,
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v.api_key, 'x-worker-key', v.worker_key));
END $$;

CREATE OR REPLACE FUNCTION private.on_notification_push()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  BEGIN
    PERFORM private.wake_push();
  EXCEPTION WHEN others THEN
    RAISE WARNING 'push sender not woken: %', SQLERRM;
  END;
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS trg_notification_push ON public.notifications;
CREATE TRIGGER trg_notification_push AFTER INSERT ON public.notifications
  FOR EACH STATEMENT EXECUTE FUNCTION private.on_notification_push();

CREATE OR REPLACE FUNCTION private.retry_push()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.notifications WHERE pushed_at IS NULL AND push_attempts < 3
             AND created_at > now() - interval '1 hour') THEN
    PERFORM private.wake_push();
  END IF;
END $$;
REVOKE ALL ON FUNCTION private.last_shift_change(timestamptz), private.wake_push(), private.on_notification_push(), private.retry_push() FROM PUBLIC, anon, authenticated;

-- For the sender only (service role, and the key it was called with).
CREATE OR REPLACE FUNCTION public.push_take(p_key text, p_test boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v private.push;
  v_since timestamptz := private.last_shift_change() - interval '30 minutes';
  v_items jsonb;
BEGIN
  SELECT * INTO v FROM private.push;
  IF p_key IS DISTINCT FROM v.worker_key THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  IF NOT p_test THEN
    WITH due AS (
      SELECT n.id FROM public.notifications n
      WHERE n.pushed_at IS NULL AND n.push_attempts < 3 AND n.created_at > now() - interval '1 hour'
        AND (n.push_claimed_at IS NULL OR n.push_claimed_at < now() - interval '50 seconds')
      ORDER BY n.created_at LIMIT 100 FOR UPDATE SKIP LOCKED),
    taken AS (
      UPDATE public.notifications n SET push_attempts = n.push_attempts + 1, push_claimed_at = now()
      FROM due WHERE n.id = due.id RETURNING n.*)
    SELECT coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'kind', t.kind, 'work_order_id', t.work_order_id,
             'title', t.title, 'body', t.body, 'tokens',
             (SELECT coalesce(jsonb_agg(d.fcm_token), '[]') FROM public.device_tokens d
              WHERE d.user_id = t.user_id AND d.platform <> 'web' AND d.last_seen_at >= v_since))), '[]')
    INTO v_items FROM taken t;
  END IF;
  RETURN jsonb_build_object('items', coalesce(v_items, '[]'),
    'account', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE id = v.account_id));
END $$;

CREATE OR REPLACE FUNCTION public.push_done(p_key text, p_sent uuid[], p_dead text[], p_error text DEFAULT '')
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF p_key IS DISTINCT FROM (SELECT worker_key FROM private.push) THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
  UPDATE public.notifications SET pushed_at = now() WHERE id = ANY (coalesce(p_sent, '{}'));
  DELETE FROM public.device_tokens WHERE fcm_token = ANY (coalesce(p_dead, '{}'));
  UPDATE private.push SET last_at = now(), last_error = left(coalesce(p_error, ''), 500) WHERE one;
END $$;
REVOKE ALL ON FUNCTION public.push_take(text, boolean), public.push_done(text, uuid[], text[], text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.push_take(text, boolean), public.push_done(text, uuid[], text[], text) TO service_role;

CREATE OR REPLACE FUNCTION public.rpc_admin_push()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NOT private.is_admin() OR private.must_change_password() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  RETURN (SELECT jsonb_build_object('enabled', v.enabled, 'has_key', v.account_id IS NOT NULL, 'project_id', v.project_id,
      'phones', (SELECT count(*) FROM public.device_tokens d WHERE d.platform <> 'web' AND d.last_seen_at >= private.last_shift_change() - interval '30 minutes'),
      'waiting', (SELECT count(*) FROM public.notifications n WHERE n.pushed_at IS NULL AND n.push_attempts < 3 AND n.created_at > now() - interval '1 hour'),
      'last_at', v.last_at, 'last_error', v.last_error)
    FROM private.push v);
END $$;

-- p: enabled, api_key, service_account (the key file's text: absent = keep, empty = remove).
CREATE OR REPLACE FUNCTION public.rpc_admin_save_push(p jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v private.push;
  v_text text := p ->> 'service_account';
  v_key jsonb;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT * INTO v FROM private.push FOR UPDATE;
  IF v_text IS NOT NULL THEN
    IF btrim(v_text) <> '' THEN
      BEGIN
        v_key := v_text::jsonb;
      EXCEPTION WHEN others THEN
        RAISE EXCEPTION 'VALIDATION: service_account' USING ERRCODE = '22023';
      END;
      IF length(v_text) > 10000 OR coalesce(v_key ->> 'type', '') <> 'service_account'
         OR coalesce(v_key ->> 'project_id', '') !~ '^[a-z0-9-]{3,60}$' OR coalesce(v_key ->> 'client_email', '') !~ '@'
         OR position('PRIVATE KEY' IN coalesce(v_key ->> 'private_key', '')) = 0 THEN
        RAISE EXCEPTION 'VALIDATION: service_account' USING ERRCODE = '22023';
      END IF;
    END IF;
    IF v.account_id IS NOT NULL THEN DELETE FROM vault.secrets WHERE id = v.account_id; END IF;
    v.account_id := CASE WHEN btrim(v_text) = '' THEN NULL ELSE vault.create_secret(v_text) END;
    v.project_id := coalesce(v_key ->> 'project_id', '');
  END IF;
  UPDATE private.push SET
    enabled = coalesce((p ->> 'enabled')::boolean, enabled) AND v.account_id IS NOT NULL,
    account_id = v.account_id, project_id = v.project_id,
    api_key = coalesce(nullif(p ->> 'api_key', ''), api_key), last_error = '', last_at = NULL
  WHERE one;
  PERFORM private.admin_log(auth.uid(), 'push.update', NULL, jsonb_build_object('enabled', p -> 'enabled', 'key_changed', p ? 'service_account'));
END $$;

-- Asks Google for a sending token with the saved key; the answer lands in last_error.
CREATE OR REPLACE FUNCTION public.rpc_admin_test_push()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v private.push;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT * INTO v FROM private.push;
  IF v.account_id IS NULL THEN RAISE EXCEPTION 'VALIDATION: service_account' USING ERRCODE = '22023'; END IF;
  UPDATE private.push SET last_at = NULL, last_error = '' WHERE one;
  PERFORM net.http_post(url := v.worker_url, body := '{"test":true}'::jsonb, timeout_milliseconds := 60000,
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v.api_key, 'x-worker-key', v.worker_key));
END $$;
REVOKE ALL ON FUNCTION public.rpc_admin_push(), public.rpc_admin_save_push(jsonb), public.rpc_admin_test_push() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_admin_push(), public.rpc_admin_save_push(jsonb), public.rpc_admin_test_push() TO authenticated;

DO $$ BEGIN
  PERFORM cron.schedule('cmms-push-retry', '* * * * *', 'SELECT private.retry_push()');
EXCEPTION WHEN others THEN
  RAISE WARNING 'pg_cron is not available (%). A push that failed is not tried again.', SQLERRM;
END $$;

NOTIFY pgrst, 'reload schema';
