-- Notifications on a phone while the app is closed. The phones have no internet, only the
-- factory network, so Google's push cannot reach them: a small service on the phone asks
-- this server instead.
--   * at sign-in the phone gets a secret of its own, good until the shift changes;
--   * with it the service can only read that person's unread notifications;
--   * signing out, the shift changing, or someone else signing in on the phone ends it.

CREATE TABLE IF NOT EXISTS private.phone_watch (
  secret_hash text PRIMARY KEY,
  device_id text NOT NULL UNIQUE,
  user_id uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  valid_until timestamptz NOT NULL
);
REVOKE ALL ON private.phone_watch FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.watch_hash(p_secret text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex')
$$;
REVOKE ALL ON FUNCTION private.watch_hash(text) FROM PUBLIC, anon, authenticated;

-- The first shift change after p_from, by the admin's shift times.
CREATE OR REPLACE FUNCTION private.next_shift_change(p_from timestamptz)
RETURNS timestamptz LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT min(((p_from AT TIME ZONE 'Africa/Cairo')::date + d.ahead + (c.v ->> s.name)::time) AT TIME ZONE 'Africa/Cairo')
  FROM (SELECT coalesce(private.setting('shifts')::jsonb, '{"shift1":"07:30","shift2":"15:30","shift3":"23:30"}'::jsonb) AS v) c,
       (VALUES ('shift1'), ('shift2'), ('shift3')) AS s(name),
       (VALUES (0), (1), (2)) AS d(ahead)
  WHERE ((p_from AT TIME ZONE 'Africa/Cairo')::date + d.ahead + (c.v ->> s.name)::time) AT TIME ZONE 'Africa/Cairo' > p_from
$$;
REVOKE ALL ON FUNCTION private.next_shift_change(timestamptz) FROM PUBLIC, anon, authenticated;

-- p_device: the phone's own random name. p_until: when the app will sign out.
-- p_again: the app renewing what it already had, not a sign-in: it must not take
-- the watch back from another phone the person signed in on since (NULL is returned).
CREATE OR REPLACE FUNCTION public.rpc_watch_device(p_device text, p_until timestamptz DEFAULT NULL, p_again boolean DEFAULT false)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_secret text := encode(extensions.gen_random_bytes(32), 'hex');
  -- As the app reckons its own end: signing in just before a change counts for the next shift.
  v_end timestamptz := private.next_shift_change(now() + interval '30 minutes');
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF coalesce(length(p_device), 0) NOT BETWEEN 16 AND 80 THEN RAISE EXCEPTION 'INVALID_ARGUMENT: device' USING ERRCODE = 'P0001'; END IF;
  IF p_again AND EXISTS (SELECT 1 FROM private.phone_watch
                         WHERE user_id = auth.uid() AND device_id <> p_device AND valid_until > now()) THEN
    RETURN NULL;
  END IF;
  -- Already over (the phone's clock is behind): nothing to watch.
  IF least(coalesce(p_until, v_end), v_end) <= now() THEN RETURN NULL; END IF;
  -- One phone to a person, as one person to a phone.
  DELETE FROM private.phone_watch WHERE device_id = p_device OR user_id = auth.uid() OR valid_until < now();
  -- Never past the shift change, whatever the phone says.
  INSERT INTO private.phone_watch (secret_hash, device_id, user_id, valid_until)
  VALUES (private.watch_hash(v_secret), p_device, auth.uid(), least(coalesce(p_until, v_end), v_end));
  RETURN v_secret;
END $$;
REVOKE ALL ON FUNCTION public.rpc_watch_device(text, timestamptz, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_watch_device(text, timestamptz, boolean) TO authenticated;

-- Without a session: the secret is all the service has.
CREATE OR REPLACE FUNCTION public.rpc_unwatch_device(p_secret text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO '' AS $$
  DELETE FROM private.phone_watch WHERE secret_hash = private.watch_hash(p_secret)
$$;

CREATE OR REPLACE FUNCTION public.rpc_poll_notifications(p_secret text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v private.phone_watch;
BEGIN
  SELECT w.* INTO v FROM private.phone_watch w
  JOIN public.user_profiles u ON u.id = w.user_id AND u.is_active AND NOT u.must_change_password
  WHERE w.secret_hash = private.watch_hash(p_secret) AND w.valid_until > now()
    -- A shift change the admin moved earlier ends it too; counted from the change of the
    -- times at the earliest, so a change never ends a session in the past.
    AND private.next_shift_change(greatest(w.created_at + interval '30 minutes',
          (SELECT s.updated_at FROM public.app_settings s WHERE s.key = 'shifts'))) > now();
  -- The service stops itself on this.
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false); END IF;
  RETURN jsonb_build_object('ok', true, 'items', (
    SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.created_at), '[]') FROM (
      SELECT n.id, n.kind, n.work_order_id, n.title, n.body, n.created_at FROM public.notifications n
      WHERE n.user_id = v.user_id AND n.read_at IS NULL AND n.created_at > v.created_at - interval '5 minutes'
      ORDER BY n.created_at DESC LIMIT 20) t));
END $$;
REVOKE ALL ON FUNCTION public.rpc_unwatch_device(text), public.rpc_poll_notifications(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_unwatch_device(text), public.rpc_poll_notifications(text) TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
