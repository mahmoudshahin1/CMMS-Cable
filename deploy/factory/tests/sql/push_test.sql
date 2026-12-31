-- Which phones a notification goes to, and the sender's key.
-- Run on a THROWAWAY database that has the migrations and the seed; everything is rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/push_test.sql
BEGIN;
INSERT INTO auth.users (id, email)
SELECT format('d0000000-0000-0000-0000-00000000000%s', n)::uuid, format('p%s@test.local', n) FROM generate_series(1, 3) n;
INSERT INTO public.user_profiles (id, full_name, role, department, specialty) VALUES
  ('d0000000-0000-0000-0000-000000000001', 'P production', 'PRODUCTION_SUPERVISOR', 'drawing', NULL),
  ('d0000000-0000-0000-0000-000000000002', 'P mechanical', 'MAINTENANCE_SUPERVISOR', NULL, 'mechanical'),
  ('d0000000-0000-0000-0000-000000000003', 'P admin', 'ADMIN', NULL, NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, department = EXCLUDED.department, specialty = EXCLUDED.specialty;

CREATE FUNCTION pg_temp.act_as(p_user int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', format('{"sub":"d0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p_user), true)
$$;
CREATE FUNCTION pg_temp.ok(p_what text, p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %', p_what; END IF;
  RAISE NOTICE 'ok: %', p_what;
END $$;
CREATE FUNCTION pg_temp.refusal(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'accepted';
EXCEPTION WHEN others THEN
  RETURN SQLSTATE;
END $$;

DO $$
DECLARE
  v_machine text := (SELECT min(id) FROM public.machines WHERE department = 'drawing');
  v_key text;
  v_taken jsonb;
  v_item jsonb;
BEGIN
  UPDATE public.user_profiles SET must_change_password = false WHERE id::text LIKE 'd0000000-%';
  PERFORM pg_temp.ok('the shift that runs started at the last change',
    private.last_shift_change('2027-01-01 03:00+02') = '2026-12-31 23:30+02'
    AND private.last_shift_change('2027-01-01 08:00+02') = '2027-01-01 07:30+02'
    AND private.last_shift_change('2027-01-01 15:30+02') = '2027-01-01 15:30+02');

  -- One shared phone: the last to sign in has it.
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_register_device('shared-phone-token', 'android');
  PERFORM pg_temp.act_as(2);
  PERFORM public.rpc_register_device('shared-phone-token', 'android');
  PERFORM pg_temp.ok('a shared phone belongs to whoever signed in last',
    (SELECT user_id::text FROM public.device_tokens WHERE fcm_token = 'shared-phone-token') LIKE '%2');
  PERFORM public.rpc_register_device('old-shift-token', 'android');
  UPDATE public.device_tokens SET last_seen_at = now() - interval '20 hours' WHERE fcm_token = 'old-shift-token';

  PERFORM pg_temp.act_as(3);
  PERFORM pg_temp.ok('a file that is not a key is refused',
    pg_temp.refusal($q$SELECT public.rpc_admin_save_push('{"service_account":"{\"type\":\"user\"}"}')$q$) = '22023');
  PERFORM public.rpc_admin_save_push(jsonb_build_object('enabled', true, 'api_key', 'anon', 'service_account',
    '{"type":"service_account","project_id":"test-project","client_email":"a@b.invalid","private_key":"-----BEGIN PRIVATE KEY-----x"}'));
  PERFORM pg_temp.ok('the key is saved and never shown',
    (public.rpc_admin_push() ->> 'has_key')::boolean AND public.rpc_admin_push()::text NOT LIKE '%PRIVATE%');
  PERFORM pg_temp.ok('and is not in the admin log',
    NOT EXISTS (SELECT 1 FROM public.admin_audit_log WHERE details::text LIKE '%PRIVATE%'));

  PERFORM pg_temp.act_as(2);
  PERFORM pg_temp.ok('only the admin reads the push settings', pg_temp.refusal('SELECT public.rpc_admin_push()') = '42501');

  DELETE FROM public.notifications;
  DELETE FROM net._sent WHERE true;
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_create_work_order(gen_random_uuid(), gen_random_uuid(), 'P fault', '', v_machine, 'breakdown', 'high',
                                       p_breakdown_type => 'mechanical');
  SELECT worker_key INTO v_key FROM private.push;
  PERFORM pg_temp.ok('a wrong key gets nothing', pg_temp.refusal($q$SELECT public.push_take('nope')$q$) = '42501');
  v_taken := public.push_take(v_key);
  SELECT i INTO v_item FROM jsonb_array_elements(v_taken -> 'items') i, public.notifications n
  WHERE n.id = (i ->> 'id')::uuid AND n.user_id = 'd0000000-0000-0000-0000-000000000002';
  PERFORM pg_temp.ok('only the phone signed in this shift is sent to', v_item -> 'tokens' = '["shared-phone-token"]');
  PERFORM pg_temp.ok('a notification being sent is not taken twice', jsonb_array_length(public.push_take(v_key) -> 'items') = 0);
  PERFORM public.push_done(v_key, ARRAY[(v_item ->> 'id')::uuid], ARRAY['shared-phone-token'], '');
  PERFORM pg_temp.ok('sent ones are marked and dead addresses dropped',
    (SELECT pushed_at IS NOT NULL FROM public.notifications WHERE id = (v_item ->> 'id')::uuid)
    AND NOT EXISTS (SELECT 1 FROM public.device_tokens WHERE fcm_token = 'shared-phone-token'));
END $$;
ROLLBACK;
