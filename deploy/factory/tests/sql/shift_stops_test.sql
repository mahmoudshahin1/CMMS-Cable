-- Internal stops logged by shift and length, without clock times.
-- Run on a THROWAWAY database that has the migrations and the seed; everything is rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/shift_stops_test.sql
BEGIN;
INSERT INTO auth.users (id, email) VALUES
  ('a0000000-0000-0000-0000-000000000001', 't-prod@test.local'),
  ('a0000000-0000-0000-0000-000000000002', 't-other@test.local'),
  ('a0000000-0000-0000-0000-000000000003', 't-tech@test.local'),
  ('a0000000-0000-0000-0000-000000000004', 't-eng@test.local'),
  ('a0000000-0000-0000-0000-000000000005', 't-admin@test.local'),
  ('a0000000-0000-0000-0000-000000000006', 't-meng@test.local');
INSERT INTO public.user_profiles (id, full_name, role, department) VALUES
  ('a0000000-0000-0000-0000-000000000001', 'T production', 'PRODUCTION_SUPERVISOR', 'drawing'),
  ('a0000000-0000-0000-0000-000000000002', 'T other department', 'PRODUCTION_SUPERVISOR', 'stranding'),
  ('a0000000-0000-0000-0000-000000000003', 'T technician', 'TECHNICIAN', NULL),
  ('a0000000-0000-0000-0000-000000000004', 'T engineer', 'PRODUCTION_ENGINEER', 'drawing'),
  ('a0000000-0000-0000-0000-000000000005', 'T admin', 'ADMIN', NULL),
  ('a0000000-0000-0000-0000-000000000006', 'T maintenance engineer', 'MAINTENANCE_ENGINEER', NULL)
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
  PERFORM pg_temp.ok('the night starts at eleven, and two in the morning is still that night',
    private.cairo_shift_at('2027-01-02 14:00+02') = 'shift1' AND private.cairo_shift_at('2027-01-02 22:59+02') = 'shift2'
    AND private.cairo_shift_at('2027-01-02 23:00+02') = 'shift3' AND private.cairo_shift_at('2027-01-03 02:00+02') = 'shift3'
    AND private.shift_day('2027-01-03 02:00+02') = '2027-01-02' AND private.shift_day('2027-01-02 23:10+02') = '2027-01-02');
  PERFORM pg_temp.act_as(1);
  PERFORM pg_temp.ok('the afternoon holds seven and a half hours, the night eight and a half',
    pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 451, 'x')) = 'VALIDATION: shift_full 450'
    AND pg_temp.refusal(format(v_call, v_machine, v_day, 'shift3', 511, 'x')) = 'VALIDATION: shift_full 510');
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
  PERFORM pg_temp.ok('it may be filled, over a breakdown only when there is no other place',
    pg_temp.refusal(format(v_call, v_machine, v_day, 'shift1', 220, 'x')) = 'accepted');
  PERFORM pg_temp.ok('to the last minute', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift1', 21, 'x')) = 'VALIDATION: shift_full 20'
    AND pg_temp.refusal(format(v_call, v_machine, v_day, 'shift1', 20, 'x')) = 'accepted'
    AND pg_temp.refusal(format(v_call, v_machine, v_day, 'shift1', 1, 'x')) = 'VALIDATION: shift_full 0');
  PERFORM pg_temp.ok('eight hours logged are eight hours in the report',
    (SELECT internal_stop_hours FROM public.rpc_machine_report(lower(v_span), upper(v_span)) WHERE machine_id = v_machine) = 8);
  PERFORM pg_temp.ok('the other machine is not touched by any of it',
    pg_temp.refusal(format(v_call, v_other, v_day, 'shift1', 480, 'x')) = 'accepted');

  -- Exact times and shift stops on one machine: the exact ones stay, the others make room.
  v_span := private.shift_span(v_day - 1, 'shift1');
  PERFORM public.rpc_log_shift_stop(gen_random_uuid(), v_machine, v_day - 1, 'shift1', 120, 'a');
  v_id := public.rpc_log_internal_stop(gen_random_uuid(), v_machine, upper(v_span) - interval '90 minutes', upper(v_span) - interval '30 minutes', 'internal', 'exact');
  PERFORM public.rpc_log_shift_stop(gen_random_uuid(), v_machine, v_day - 1, 'shift1', 30, 'b');
  PERFORM pg_temp.ok('an exact stop logged after a shift stop: both count in full',
    (SELECT internal_stop_hours FROM public.rpc_machine_report(lower(v_span), upper(v_span)) WHERE machine_id = v_machine) = 3.5
    AND (SELECT started_at = upper(v_span) - interval '90 minutes' FROM public.machine_internal_stops WHERE id = v_id));
  PERFORM pg_temp.ok('what is left is one stretch, not the sum of the pieces',
    pg_temp.refusal(format(v_call, v_machine, v_day - 1, 'shift1', 271, 'x')) = 'VALIDATION: shift_full 270');

  -- A breakdown logged later does not make the stops hide each other, nor open up a full shift.
  v_span := private.shift_span(v_day - 2, 'shift1');
  PERFORM public.rpc_log_shift_stop(gen_random_uuid(), v_machine, v_day - 2, 'shift1', 240, 'f1');
  PERFORM public.rpc_log_shift_stop(gen_random_uuid(), v_machine, v_day - 2, 'shift1', 240, 'f2');
  INSERT INTO public.downtime_logs (id, machine_id, category, reason, is_maintenance_requested, started_at, ended_at)
  VALUES (gen_random_uuid(), v_machine, 'mechanicalBreakdown', 't', true, lower(v_span) + interval '330 minutes', upper(v_span));
  PERFORM pg_temp.ok('a full shift stays full when a breakdown is logged over it',
    pg_temp.refusal(format(v_call, v_machine, v_day - 2, 'shift1', 150, 'x')) = 'VALIDATION: shift_full 0');
  v_span := private.shift_span(v_day - 2, 'shift2');
  INSERT INTO public.downtime_logs (id, machine_id, category, reason, is_maintenance_requested, started_at, ended_at)
  VALUES (gen_random_uuid(), v_machine, 'mechanicalBreakdown', 't', true, lower(v_span) + interval '210 minutes', lower(v_span) + interval '240 minutes');
  PERFORM pg_temp.ok('an hour and five hours fit in a shift with a short breakdown in the middle',
    pg_temp.refusal(format(v_call, v_machine, v_day - 2, 'shift2', 60, 'm1')) = 'accepted'
    AND pg_temp.refusal(format(v_call, v_machine, v_day - 2, 'shift2', 300, 'm2')) = 'accepted');
  PERFORM pg_temp.ok('and are six hours together',
    (SELECT public.span_hours(range_agg(tstzrange(started_at, ended_at))) FROM public.machine_internal_stops WHERE reason IN ('m1', 'm2')) = 6);

  v_id := public.rpc_log_shift_stop(gen_random_uuid(), v_machine, v_day, 'shift3', 480, 'تنظيف');
  PERFORM pg_temp.ok('the night shift runs past midnight and belongs to the day it began', EXISTS (
    SELECT 1 FROM public.machine_internal_stops WHERE id = v_id AND tstzrange(started_at, ended_at) <@ private.shift_span(v_day, 'shift3') AND shift_day = v_day));

  PERFORM pg_temp.ok('a shift that has not begun is refused',
    pg_temp.refusal(format(v_call, v_machine, v_day + 5, 'shift1', 30, 'x')) = 'VALIDATION: shift_not_started');
  PERFORM pg_temp.ok('no cause, no stop', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 30, E' \n\u00A0')) = 'VALIDATION: reason');
  PERFORM pg_temp.ok('no length, no stop', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 0, 'x')) = 'VALIDATION: minutes'
    AND pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 'NULL', 'x')) = 'VALIDATION: minutes');
  PERFORM pg_temp.ok('no such shift', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift4', 30, 'x')) = 'VALIDATION: shift');
  PERFORM pg_temp.ok('a mistyped year is refused', pg_temp.refusal(format(v_call, v_machine, v_day - 400, 'shift2', 30, 'x')) = 'VALIDATION: shift_day');

  -- Five hours by shift, then an exact half hour in the middle: the five hours have no place left.
  -- What is still free in the shift can be used all the same.
  v_span := private.shift_span(v_day - 3, 'shift1');
  PERFORM public.rpc_log_shift_stop(gen_random_uuid(), v_machine, v_day - 3, 'shift1', 300, 'stuck');
  PERFORM public.rpc_log_internal_stop(gen_random_uuid(), v_machine, lower(v_span) + interval '210 minutes', lower(v_span) + interval '240 minutes', 'internal', 'between');
  PERFORM pg_temp.ok('a stop with no place left does not lock the rest of its shift',
    pg_temp.refusal(format(v_call, v_machine, v_day - 3, 'shift1', 30, 'gap')) = 'accepted');
  PERFORM pg_temp.ok('the new one overlaps nothing', NOT EXISTS (
    SELECT 1 FROM public.machine_internal_stops a JOIN public.machine_internal_stops b ON b.machine_id = a.machine_id AND b.id <> a.id
      AND tstzrange(a.started_at, a.ended_at) && tstzrange(b.started_at, b.ended_at) WHERE a.reason = 'gap'));
  PERFORM pg_temp.ok('a longer one is told what is left',
    pg_temp.refusal(format(v_call, v_machine, v_day - 3, 'shift1', 200, 'x')) = 'VALIDATION: shift_full 150');
  PERFORM pg_temp.ok('and that much is accepted', pg_temp.refusal(format(v_call, v_machine, v_day - 3, 'shift1', 150, 'gap2')) = 'accepted');

  PERFORM pg_temp.act_as(2);
  PERFORM pg_temp.ok('another department cannot log on it', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 30, 'x')) LIKE 'FORBIDDEN%');
  PERFORM pg_temp.act_as(3);
  PERFORM pg_temp.ok('a technician cannot log at all', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 30, 'x')) LIKE 'FORBIDDEN%');

  UPDATE public.user_profiles SET is_active = false WHERE id = 'a0000000-0000-0000-0000-000000000001';
  PERFORM pg_temp.act_as(1);
  PERFORM pg_temp.ok('nor an account that is switched off', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 30, 'x')) LIKE 'FORBIDDEN%');
  UPDATE public.user_profiles SET is_active = true, must_change_password = true WHERE id = 'a0000000-0000-0000-0000-000000000001';
  PERFORM pg_temp.ok('nor one that must change its password', pg_temp.refusal(format(v_call, v_machine, v_day, 'shift2', 30, 'x')) = 'PASSWORD_CHANGE_REQUIRED');
  UPDATE public.user_profiles SET must_change_password = false WHERE id = 'a0000000-0000-0000-0000-000000000001';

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
  v_from timestamptz := now() - interval '6 days';
BEGIN
  PERFORM pg_temp.act_as(4);
  SELECT min(id) INTO v_machine FROM public.machines WHERE department = 'drawing';
  PERFORM pg_temp.ok('the engineer pulls up this machine only', (
    SELECT count(*) FILTER (WHERE shift = 'shift1') = 12 AND count(DISTINCT shift_day) FILTER (WHERE shift = 'shift3') = 1 AND bool_and(machine_id = v_machine)
    FROM public.rpc_stop_events(v_from, now(), v_machine) WHERE kind = 'internal'));
  PERFORM pg_temp.ok('asked without a machine it answers for all, as older phones ask',
    (SELECT count(DISTINCT machine_id) FROM public.rpc_stop_events(v_from, now()) WHERE kind = 'internal') = 2);
  PERFORM pg_temp.act_as(6);
  PERFORM pg_temp.ok('the maintenance engineer sees them on any machine of the factory',
    (SELECT count(*) FILTER (WHERE shift = 'shift1') > 0 FROM public.rpc_stop_events(v_from, now(), v_machine) WHERE kind = 'internal'));
  PERFORM pg_temp.act_as(2);
  PERFORM pg_temp.ok('production of another department does not',
    NOT EXISTS (SELECT 1 FROM public.rpc_stop_events(v_from, now(), v_machine) WHERE kind = 'internal' AND shift IS NOT NULL));
  PERFORM pg_temp.act_as(3);
  PERFORM pg_temp.ok('the technician sees no internal stop',
    NOT EXISTS (SELECT 1 FROM public.rpc_stop_events(v_from, now()) WHERE kind = 'internal' AND shift IS NOT NULL));

  PERFORM pg_temp.ok('nobody corrects a stop but the admin', pg_temp.refusal(
    'SELECT public.rpc_admin_update_stop(gen_random_uuid(), ''internal'', ''x'')') LIKE 'FORBIDDEN%');

  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('and not past the function either',
    pg_temp.refusal('UPDATE public.machine_internal_stops SET reason = ''x'' WHERE true') LIKE 'permission denied%');
  PERFORM public.rpc_admin_update_stop(id, 'internal', 'راحة غدا') FROM public.machine_internal_stops WHERE reason = 'راحة';
  PERFORM pg_temp.ok('the admin corrects a cause: the shift and the length stay',
    (SELECT shift = 'shift1' AND ended_at - started_at = interval '30 minutes' FROM public.machine_internal_stops WHERE reason = 'راحة غدا'));
  PERFORM public.rpc_admin_update_stop(id, 'internal', reason, 25) FROM public.machine_internal_stops WHERE reason = 'راحة غدا';
  PERFORM pg_temp.ok('the admin corrects the length',
    (SELECT shift = 'shift1' AND ended_at - started_at = interval '25 minutes' FROM public.machine_internal_stops WHERE reason = 'راحة غدا'));
  PERFORM public.rpc_admin_update_stop(id, 'internal', reason, 180) FROM public.machine_internal_stops WHERE reason = 'a';
  PERFORM pg_temp.ok('a longer stop pushes the others aside',
    (SELECT public.span_hours(range_agg(tstzrange(started_at, ended_at))) FROM public.machine_internal_stops WHERE reason IN ('a', 'b', 'exact')) = 4.5);
  PERFORM pg_temp.ok('but not past what the shift holds', pg_temp.refusal(
    'SELECT public.rpc_admin_update_stop(id, ''internal'', reason, 241) FROM public.machine_internal_stops WHERE reason = ''f1''') = 'VALIDATION: shift_full 240');
  PERFORM public.rpc_admin_update_stop(id, 'internal', reason, NULL, started_at - interval '3 hours', ended_at - interval '3 hours') FROM public.machine_internal_stops WHERE reason = 'exact';
  PERFORM pg_temp.ok('an exact stop is corrected by its times, and the others make room again',
    (SELECT public.span_hours(range_agg(tstzrange(started_at, ended_at))) FROM public.machine_internal_stops WHERE reason IN ('a', 'b', 'exact')) = 4.5);
  PERFORM pg_temp.ok('the log has the corrections of the admin, not the stops that made room',
    (SELECT count(*) FROM public.admin_audit_log WHERE action = 'machine_internal_stops.update' AND actor_id = auth.uid()) = 4);
END $$;
ROLLBACK;
