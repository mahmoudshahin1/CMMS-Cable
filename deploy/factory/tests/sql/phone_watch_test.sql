-- What a closed phone can read, and when it stops.
-- Run on a THROWAWAY database that has the migrations and the seed; everything is rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/phone_watch_test.sql
BEGIN;
INSERT INTO auth.users (id, email)
SELECT format('d0000000-0000-0000-0000-00000000000%s', n)::uuid, format('p%s@test.local', n) FROM generate_series(1, 3) n;
INSERT INTO public.user_profiles (id, full_name, role, department, specialty) VALUES
  ('d0000000-0000-0000-0000-000000000001', 'P production', 'PRODUCTION_SUPERVISOR', 'drawing', NULL),
  ('d0000000-0000-0000-0000-000000000002', 'P mechanical', 'MAINTENANCE_SUPERVISOR', NULL, 'mechanical'),
  ('d0000000-0000-0000-0000-000000000003', 'P electrical', 'MAINTENANCE_SUPERVISOR', NULL, 'electrical')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, department = EXCLUDED.department, specialty = EXCLUDED.specialty;

CREATE FUNCTION pg_temp.act_as(p_user int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', format('{"sub":"d0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p_user), true)
$$;
CREATE FUNCTION pg_temp.ok(p_what text, p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %', p_what; END IF;
  RAISE NOTICE 'ok: %', p_what;
END $$;

DO $$
DECLARE
  v_machine text := (SELECT min(id) FROM public.machines WHERE department = 'drawing');
  v_phone text := 'phone-0123456789abcdef';
  v_secret text;
  v_next text;
  v_got jsonb;
BEGIN
  UPDATE public.user_profiles SET must_change_password = false WHERE id::text LIKE 'd0000000-%';
  PERFORM pg_temp.act_as(2);
  v_secret := public.rpc_watch_device(v_phone, now() + interval '30 days');
  PERFORM pg_temp.ok('a secret never lasts past the shift change',
    (SELECT valid_until = private.next_shift_change(now() + interval '30 minutes') FROM private.phone_watch));
  PERFORM pg_temp.ok('the next change is by the shift times',
    private.next_shift_change('2027-01-01 03:00+02') = '2027-01-01 07:30+02'
    AND private.next_shift_change('2027-01-01 16:00+02') = '2027-01-01 23:00+02'
    AND private.next_shift_change('2027-01-01 23:00+02') = '2027-01-02 07:30+02');
  PERFORM pg_temp.ok('only its hash is kept', NOT EXISTS (SELECT 1 FROM private.phone_watch WHERE secret_hash = v_secret));

  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_create_work_order(gen_random_uuid(), gen_random_uuid(), 'P fault', '', v_machine, 'breakdown', 'high',
                                       p_breakdown_type => 'mechanical');
  -- The phone asks without a session.
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true);
  SET LOCAL ROLE anon;
  v_got := public.rpc_poll_notifications(v_secret);
  PERFORM pg_temp.ok('the closed phone reads what is new for its person',
    (v_got ->> 'ok')::boolean AND jsonb_array_length(v_got -> 'items') = 1 AND v_got -> 'items' -> 0 ->> 'body' = 'P fault');
  PERFORM pg_temp.ok('a wrong secret reads nothing', NOT (public.rpc_poll_notifications('nope') ->> 'ok')::boolean);
  RESET ROLE;

  -- The next person on the same phone ends the first one's secret.
  PERFORM pg_temp.act_as(3);
  v_next := public.rpc_watch_device(v_phone);
  PERFORM pg_temp.ok('signing in on the same phone ends the earlier secret',
    NOT (public.rpc_poll_notifications(v_secret) ->> 'ok')::boolean
    AND jsonb_array_length(public.rpc_poll_notifications(v_next) -> 'items') = 0);

  PERFORM public.rpc_watch_device('second-phone-0123456789');
  PERFORM pg_temp.ok('a second phone ends the first one', NOT (public.rpc_poll_notifications(v_next) ->> 'ok')::boolean);
  v_next := public.rpc_watch_device(v_phone);
  UPDATE private.phone_watch SET created_at = now() - interval '2 days';
  -- Saving a setting stamps it (check_setting); put it in the past for this one.
  ALTER TABLE public.app_settings DISABLE TRIGGER trg_check_setting;
  UPDATE public.app_settings SET updated_at = now() - interval '3 days' WHERE key = 'shifts';
  ALTER TABLE public.app_settings ENABLE TRIGGER trg_check_setting;
  PERFORM pg_temp.ok('a shift change since it was given ends it', NOT (public.rpc_poll_notifications(v_next) ->> 'ok')::boolean);
  v_next := public.rpc_watch_device(v_phone);
  UPDATE private.phone_watch SET created_at = now() - interval '2 days';
  UPDATE public.app_settings SET value = '{"shift1":"07:45","shift2":"15:30","shift3":"23:00"}' WHERE key = 'shifts';
  PERFORM pg_temp.ok('changing the shift times now does not end it in the past',
    (public.rpc_poll_notifications(v_next) ->> 'ok')::boolean);

  PERFORM pg_temp.ok('nothing is given for a shift already over',
    public.rpc_watch_device(v_phone, now() - interval '1 minute') IS NULL);

  -- Phone A, then the same person on phone B, then A renewing by itself.
  v_secret := public.rpc_watch_device(v_phone);
  v_next := public.rpc_watch_device('second-phone-0123456789');
  PERFORM pg_temp.ok('a renewal never takes the watch back from the newer phone',
    public.rpc_watch_device(v_phone, NULL, true) IS NULL AND (public.rpc_poll_notifications(v_next) ->> 'ok')::boolean);
  PERFORM pg_temp.ok('but the newer phone renews', public.rpc_watch_device('second-phone-0123456789', NULL, true) IS NOT NULL);
  v_next := public.rpc_watch_device(v_phone);

  UPDATE private.phone_watch SET valid_until = now() - interval '1 second';
  PERFORM pg_temp.ok('after the shift the phone is told to stop', NOT (public.rpc_poll_notifications(v_next) ->> 'ok')::boolean);

  v_next := public.rpc_watch_device(v_phone);
  PERFORM public.rpc_unwatch_device(v_next);
  PERFORM pg_temp.ok('signing out ends it', NOT (public.rpc_poll_notifications(v_next) ->> 'ok')::boolean);

  v_next := public.rpc_watch_device(v_phone);
  UPDATE public.user_profiles SET is_active = false WHERE id = 'd0000000-0000-0000-0000-000000000003';
  PERFORM pg_temp.ok('a stopped account reads nothing', NOT (public.rpc_poll_notifications(v_next) ->> 'ok')::boolean);
END $$;
ROLLBACK;
