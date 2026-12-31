-- Who gets the 9 o'clock report, where to, and what it says about a stop.
-- Run on a THROWAWAY database (nothing is sent: the sender is only woken); rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/daily_report_test.sql
BEGIN;
INSERT INTO auth.users (id, email)
SELECT format('ab000000-0000-0000-0000-00000000000%s', n)::uuid, format('%s@energya.local', 9000 + n) FROM generate_series(1, 5) n;
INSERT INTO public.user_profiles (id, full_name, role, department, email) VALUES
  ('ab000000-0000-0000-0000-000000000001', 'R drawing engineer', 'PRODUCTION_ENGINEER', 'drawing', '9001@energya.local'),
  ('ab000000-0000-0000-0000-000000000002', 'R stranding engineer', 'PRODUCTION_ENGINEER', 'stranding', '9002@energya.local'),
  ('ab000000-0000-0000-0000-000000000003', 'R no mail', 'MAINTENANCE_ENGINEER', NULL, '9003@energya.local'),
  ('ab000000-0000-0000-0000-000000000004', 'R switched off', 'PRODUCTION_ENGINEER', 'drawing', '9004@energya.local'),
  ('ab000000-0000-0000-0000-000000000005', 'R admin', 'ADMIN', NULL, '9005@energya.local')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, department = EXCLUDED.department, full_name = EXCLUDED.full_name, email = EXCLUDED.email;
INSERT INTO public.user_contacts (user_id, contact_email) VALUES
  ('ab000000-0000-0000-0000-000000000001', 'drawing@test.example'),
  ('ab000000-0000-0000-0000-000000000002', 'stranding@test.example'),
  ('ab000000-0000-0000-0000-000000000004', 'off@test.example')
ON CONFLICT (user_id) DO UPDATE SET contact_email = EXCLUDED.contact_email;
INSERT INTO public.report_recipients (user_id, is_active) VALUES ('ab000000-0000-0000-0000-000000000004', false);

CREATE FUNCTION pg_temp.ok(p_what text, p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %', p_what; END IF;
  RAISE NOTICE 'ok: %', p_what;
END $$;
CREATE FUNCTION pg_temp.queued() RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(to_email, ' ' ORDER BY to_email), '') FROM public.report_mails WHERE user_id::text LIKE 'ab000000-%'
$$;

DO $$
DECLARE
  v_data jsonb;
BEGIN
  UPDATE public.user_profiles SET must_change_password = false WHERE id::text LIKE 'ab000000-%';
  PERFORM pg_temp.ok('the report goes every day, Friday too',
    (SELECT (value::jsonb -> 'days') @> '[5]' AND value::jsonb ->> 'time' = '09:00' FROM public.app_settings WHERE key = 'daily_report'));
  DELETE FROM public.report_mails;
  UPDATE public.app_settings SET value = '{"enabled":true,"time":"00:00","days":[0,1,2,3,4,5,6],"auto_engineers":false}' WHERE key = 'daily_report';
  PERFORM private.queue_daily_reports();
  PERFORM pg_temp.ok('with the switch off only the list gets it', pg_temp.queued() = '');

  UPDATE public.app_settings SET value = '{"enabled":true,"time":"00:00","days":[0,1,2,3,4,5,6],"auto_engineers":true}' WHERE key = 'daily_report';
  PERFORM private.queue_daily_reports();
  PERFORM pg_temp.ok('with it on each engineer with an e-mail gets one, not those switched off',
    pg_temp.queued() = 'drawing@test.example stranding@test.example');
  PERFORM private.queue_daily_reports();
  PERFORM pg_temp.ok('once a day', pg_temp.queued() = 'drawing@test.example stranding@test.example');

  v_data := private.report_data('ab000000-0000-0000-0000-000000000001', current_date);
  PERFORM pg_temp.ok('each gets their own department''s machines only',
    NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_data -> 'machines') x JOIN public.machines m ON m.code = x ->> 'code' WHERE m.department <> 'drawing')
    AND jsonb_array_length(v_data -> 'machines') > 0);

  BEGIN
    UPDATE public.app_settings SET value = '{"enabled":true,"time":"00:00","days":[0],"auto_engineers":"yes"}' WHERE key = 'daily_report';
    RAISE EXCEPTION 'FAIL: a wrong switch value was saved';
  EXCEPTION WHEN invalid_parameter_value THEN RAISE NOTICE 'ok: a wrong switch value is refused';
  END;

  INSERT INTO public.machine_internal_stops (machine_id, reason, category, started_at, ended_at)
  SELECT m.id, 'R stop', 'internal', y + interval '10 hours', y + interval '11 hours'
  FROM public.machines m, LATERAL (SELECT ((now() AT TIME ZONE 'Africa/Cairo')::date - 1)::timestamp AT TIME ZONE 'Africa/Cairo' y) d WHERE m.department = 'drawing' LIMIT 1;
  v_data := private.report_data('ab000000-0000-0000-0000-000000000001', (now() AT TIME ZONE 'Africa/Cairo')::date - 1);
  PERFORM pg_temp.ok('an internal stop prints no code word as its cause',
    EXISTS (SELECT 1 FROM jsonb_array_elements(v_data -> 'stops') x WHERE x ->> 'kind' = 'internal')
    AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_data -> 'stops') x WHERE x ->> 'kind' = 'internal' AND x ->> 'cause' <> ''));

  -- On the list with a real sign-in address and no other: the report reaches them, so they are not "without".
  UPDATE public.user_profiles SET email = 'real@test.example' WHERE id = 'ab000000-0000-0000-0000-000000000003';
  INSERT INTO public.report_recipients (user_id) VALUES ('ab000000-0000-0000-0000-000000000003');
  PERFORM set_config('request.jwt.claims', '{"sub":"ab000000-0000-0000-0000-000000000005","role":"authenticated"}', true);
  PERFORM pg_temp.ok('a real sign-in address counts for those on the list', NOT public.rpc_admin_engineers_without_email() @> '["R no mail"]');
  DELETE FROM public.report_recipients WHERE user_id = 'ab000000-0000-0000-0000-000000000003';
  UPDATE public.user_profiles SET email = '9003@energya.local' WHERE id = 'ab000000-0000-0000-0000-000000000003';
  PERFORM pg_temp.ok('the admin sees who has no e-mail',
    public.rpc_admin_engineers_without_email() @> '["R no mail"]'
    AND NOT public.rpc_admin_engineers_without_email() @> '["R drawing engineer"]');
END $$;
ROLLBACK;
