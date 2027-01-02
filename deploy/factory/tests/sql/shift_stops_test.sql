-- Internal stops logged by shift and length, without clock times.
-- Run on a THROWAWAY database that has the migrations and the seed; everything is rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/shift_stops_test.sql
BEGIN;
INSERT INTO auth.users (id, email) VALUES
  ('a0000000-0000-0000-0000-000000000001', 't-prod@test.local'),
  ('a0000000-0000-0000-0000-000000000002', 't-other@test.local'),
  ('a0000000-0000-0000-0000-000000000003', 't-tech@test.local'),
  ('a0000000-0000-0000-0000-000000000004', 't-eng@test.local'),
  ('a0000000-0000-0000-0000-000000000005', 't-admin@test.local');
INSERT INTO public.user_profiles (id, full_name, role, department) VALUES
  ('a0000000-0000-0000-0000-000000000001', 'T production', 'PRODUCTION_SUPERVISOR', 'drawing'),
  ('a0000000-0000-0000-0000-000000000002', 'T other department', 'PRODUCTION_SUPERVISOR', 'stranding'),
  ('a0000000-0000-0000-0000-000000000003', 'T technician', 'TECHNICIAN', NULL),
  ('a0000000-0000-0000-0000-000000000004', 'T engineer', 'PRODUCTION_ENGINEER', 'drawing'),
  ('a0000000-0000-0000-0000-000000000005', 'T admin', 'ADMIN', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, department = EXCLUDED.department;

CREATE FUNCTION pg_temp.act_as(p_user int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p_user), true)
$$;
CREATE FUNCTION pg_temp.ok(p_what text, p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %', p_what; END IF;
  RAISE NOTICE 'ok: %', p_what;
END $$;
-- The message a call is refused with, or 'accepted'.
CREATE FUNCTION pg_temp.refusal(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'accepted';
EXCEPTION WHEN others THEN
  RETURN SQLERRM;
END $$;

DO $$
DECLARE
  v_machine text := (SELECT min(id) FROM public.machines WHERE department = 'drawing');
  v_other text := (SELECT max(id) FROM public.machines WHERE department = 'drawing');
  v_day date := (now() AT TIME ZONE 'Africa/Cairo')::date - 2;
  v_span tstzrange := private.shift_span(v_day, 'shift1');
  v_cmd uuid := gen_random_uuid();
  v_orders bigint := (SELECT count(*) FROM public.work_orders);
  v_notices bigint := (SELECT count(*) FROM public.notifications);
  v_call text := 'SELECT public.rpc_log_shift_stop(gen_random_uuid(), %L, %L, %L, %s, %L)';
  v_id uuid;
  v_s public.machine_internal_stops;
  v_n bigint;
  v_h numeric;
BEGIN
  PERFORM pg_temp.act_as(1);
  v_id := public.rpc_log_shift_stop(v_cmd, v_machine, v_day, 'shift1', 120, ' تغيير مقاس ');
  SELECT * INTO v_s FROM public.machine_internal_stops WHERE id = v_id;
  PERFORM pg_temp.ok('two hours in the day shift are two hours inside it',
    v_s.ended_at - v_s.started_at = interval '2 hours' AND tstzrange(v_s.started_at, v_s.ended_at) <@ v_span);
  PERFORM pg_temp.ok('with the cause, the shift, and never a maintenance kind',
    v_s.reason = 'تغيير مقاس' AND v_s.shift = 'shift1' AND v_s.category = 'internal' AND v_s.created_by = auth.uid());
  PERFORM pg_temp.ok('the same press sent twice is one stop',
    public.rpc_log_shift_stop(v_cmd, v_machine, v_day, 'shift1', 120, 'تغيير مقاس') = v_id);

  PERFORM public.rpc_log_shift_stop(gen_random_uuid(), v_machine, v_day, 'shift1', 30, 'راحة');
  SELECT count(*), public.span_hours(range_agg(tstzrange(started_at, ended_at))) INTO v_n, v_h
  FROM public.machine_internal_stops WHERE machine_id = v_machine AND tstzrange(started_at, ended_at) && v_span;
  PERFORM pg_temp.ok('a second stop does not lie on the first: two and a half hours in all', v_n = 2 AND v_h = 2.5);

  -- A breakdown in the same shift keeps its own hours.
  INSERT INTO public.downtime_logs (id, machine_id, category, reason, is_maintenance_requested, started_at, ended_at)
  VALUES (gen_random_uuid(), v_machine, 'mechanicalBreakdown', 't', true, lower(v_span) + interval '2 hours', lower(v_span) + interval '5 hours 30 minutes');
  v_id := public.rpc_log_shift_stop(gen_random_uuid(), v_machine, v_day, 'shift1', 90, 'انتظار خامة');
  PERFORM pg_temp.ok('nor on a breakdown while there is another place', NOT EXISTS (
    SELECT 1 FROM public.machine_internal_stops s, public.downtime_logs d
    WHERE s.id = v_id AND d.machine_id = v_machine AND tstzrange(s.started_at, s.ended_at) && tstzrange(d.started_at, d.ended_at)));

  PERFORM pg_temp.ok('a shift cannot hold more than its own hours, and says what is left',
    pg_temp.refusal(format(v_call, v_machine, v_day, 'shift1', 241, 'x')) = 'VALIDATION: shift_full 240');
  PERFORM pg_temp.ok('but may be filled, in one piece or over a breakdown',
    pg_temp.refusal(format(v_call, v_machine, v_day, 'shift1', 240, 'x')) = 'accepted');
  PERFORM pg_temp.ok('the other machine is not touched by any of it',
    pg_temp.refusal(format(v_call, v_other, v_day, 'shift1', 480, 'x')) = 'accepted');

  v_id := public.rpc_log_shift_stop(gen_random_uuid(), v_machine, v_day, 'shift3', 480, 'تنظيف');
  PERFORM pg_temp.ok('the night shift runs past midnight and belongs to the day it began', EXISTS (
    SELECT 1 FROM public.machine_internal_stops WHERE id = v_id AND tstzrange(started_at, ended_at) <@ private.shift_span(v_day, 'shift3') AND private.shift_day(started_at) = v_day));

  PERFORM pg_temp.ok('a shift that has not begun is refused',
    pg_temp.refusal(format(v_call, v_machine, v_day + 5, 'shift1', 30, 'x')) = 'VALIDATION: shift_not_started');
  PERFORM pg_temp.ok('no cause, no stop', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 30, '  ')) = 'VALIDATION: reason');
  PERFORM pg_temp.ok('no length, no stop', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 0, 'x')) = 'VALIDATION: minutes'
    AND pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 'NULL', 'x')) = 'VALIDATION: minutes');
  PERFORM pg_temp.ok('no such shift', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift4', 30, 'x')) = 'VALIDATION: shift');

  PERFORM pg_temp.act_as(2);
  PERFORM pg_temp.ok('another department cannot log on it', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 30, 'x')) LIKE 'FORBIDDEN%');
  PERFORM pg_temp.act_as(3);
  PERFORM pg_temp.ok('a technician cannot log at all', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 30, 'x')) LIKE 'FORBIDDEN%');

  PERFORM pg_temp.ok('nothing went to maintenance: no order, no notification',
    (SELECT count(*) FROM public.work_orders) = v_orders AND (SELECT count(*) FROM public.notifications) = v_notices);

  -- The older phone: exact times, its own function, two arguments for the report.
  PERFORM pg_temp.act_as(1);
  v_id := public.rpc_log_internal_stop(gen_random_uuid(), v_machine, now() - interval '2 hours', now() - interval '1 hour', 'mechanical', '');
  PERFORM pg_temp.ok('an older phone still logs with exact times and no cause',
    (SELECT shift IS NULL AND category = 'mechanical' FROM public.machine_internal_stops WHERE id = v_id));
  PERFORM pg_temp.act_as(2);
  PERFORM pg_temp.ok('and is held to the same rule', pg_temp.refusal(format(
    'SELECT public.rpc_log_internal_stop(gen_random_uuid(), %L, now() - interval ''2 hours'', now(), ''internal'', '''')', v_machine)) LIKE 'FORBIDDEN%');

  PERFORM pg_temp.ok('a break is on the list, once, and the list keeps the rest', (
    SELECT (SELECT count(*) FROM jsonb_array_elements_text(value::jsonb) r WHERE r = 'راحة') = 1 AND value::jsonb ? 'تغيير مقاس'
    FROM public.app_settings WHERE key = 'internal_stop_reasons'));
END $$;

-- What each person sees, with their own rights.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  v_machine text;
  v_from timestamptz := now() - interval '4 days';
BEGIN
  PERFORM pg_temp.act_as(4);
  SELECT min(id) INTO v_machine FROM public.machines WHERE department = 'drawing';
  PERFORM pg_temp.ok('the engineer pulls up this machine only', (
    SELECT count(*) FILTER (WHERE shift = 'shift1') = 4 AND count(*) FILTER (WHERE shift = 'shift3') = 1 AND bool_and(machine_id = v_machine)
    FROM public.rpc_stop_events(v_from, now(), v_machine) WHERE kind = 'internal'));
  PERFORM pg_temp.ok('asked without a machine it answers for all, as older phones ask',
    (SELECT count(DISTINCT machine_id) FROM public.rpc_stop_events(v_from, now()) WHERE kind = 'internal') = 2);
  PERFORM pg_temp.act_as(3);
  PERFORM pg_temp.ok('the technician sees no internal stop',
    NOT EXISTS (SELECT 1 FROM public.rpc_stop_events(v_from, now()) WHERE kind = 'internal' AND shift IS NOT NULL));

  PERFORM pg_temp.act_as(5);
  UPDATE public.machine_internal_stops SET reason = 'راحة غدا' WHERE reason = 'راحة';
  PERFORM pg_temp.ok('the admin corrects a cause and the shift stays',
    (SELECT shift FROM public.machine_internal_stops WHERE reason = 'راحة غدا') = 'shift1');
  UPDATE public.machine_internal_stops SET ended_at = ended_at - interval '5 minutes' WHERE reason = 'راحة غدا';
  PERFORM pg_temp.ok('the admin corrects the time and it is now the real one',
    (SELECT shift IS NULL FROM public.machine_internal_stops WHERE reason = 'راحة غدا'));
END $$;
ROLLBACK;
