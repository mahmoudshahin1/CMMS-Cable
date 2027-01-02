-- Who reported a stop, who repaired it, who helped, and how long the repair itself took.
-- Run on a THROWAWAY database that has the migrations and the seed; everything is rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/stop_people_test.sql
BEGIN;
\ir inc/flow_people.sql
-- The orders go through the real calls. The clock stands still inside a test, so time passes by moving the order back.
CREATE FUNCTION pg_temp.passed(p_wo uuid, p_hours numeric) RETURNS void LANGUAGE plpgsql AS $$
DECLARE i interval := p_hours * interval '1 hour';
BEGIN
  PERFORM set_config('session_replication_role', 'replica', true);
  UPDATE public.work_orders SET created_at = created_at - i, down_since = down_since - i, partial_since = partial_since - i, started_at = started_at - i,
    completed_at = completed_at - i, closed_at = closed_at - i, hold_since = hold_since - i, updated_at = updated_at - i WHERE id = p_wo;
  UPDATE public.work_order_events SET received_at = received_at - i, occurred_at = occurred_at - i WHERE work_order_id = p_wo;
  UPDATE public.work_order_past_stops SET started_at = started_at - i, ended_at = ended_at - i WHERE work_order_id = p_wo;
  UPDATE public.work_order_helpers SET added_at = added_at - i WHERE work_order_id = p_wo;
  PERFORM set_config('session_replication_role', 'origin', true);
END $$;
-- One call on an order by one person, and then so many hours go by.
CREATE FUNCTION pg_temp.then(p_user int, p_call text, p_wo uuid, p_hours numeric) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v int := (SELECT version FROM public.work_orders WHERE id = p_wo);
  said text;
BEGIN
  PERFORM pg_temp.act_as(p_user);
  said := CASE WHEN p_call IN ('start', 'complete', 'close') THEN pg_temp.go(p_user, p_call, p_wo) ELSE pg_temp.refusal(CASE p_call
    WHEN 'wait' THEN format('SELECT public.rpc_set_pending_parts(gen_random_uuid(), %L, %s, ''a bearing'', p_reason => ''spare_part'')', p_wo, v)
    WHEN 'resume' THEN format('SELECT public.rpc_resume_work_order(gen_random_uuid(), %L, %s)', p_wo, v)
    WHEN 'reject' THEN format('SELECT public.rpc_reject_completion(gen_random_uuid(), %L, %s, ''still noisy'')', p_wo, v)
    WHEN 'reopen' THEN format('SELECT public.rpc_reopen_work_order(gen_random_uuid(), %L, %s, ''again'')', p_wo, v)
    WHEN 'transfer' THEN format('SELECT public.rpc_transfer_order_trade(gen_random_uuid(), %L, ''electrical'')', p_wo)
    WHEN 'partial' THEN format('SELECT public.rpc_set_running(gen_random_uuid(), %L, 50)', p_wo)
    WHEN 'stopped' THEN format('SELECT public.rpc_set_running(gen_random_uuid(), %L, NULL)', p_wo)
    WHEN 'take' THEN format('SELECT public.rpc_assign_work_order(gen_random_uuid(), %L, %s, auth.uid())', p_wo, v)
    WHEN 'helper7' THEN format('SELECT public.rpc_set_order_helpers(%L, ARRAY[pg_temp.u(7)])', p_wo)
    WHEN 'track' THEN format('SELECT public.rpc_start_specialty_track(gen_random_uuid(), %L, (SELECT specialty FROM public.user_profiles WHERE id = auth.uid()))', p_wo)
    WHEN 'half' THEN format('SELECT public.rpc_complete_specialty_track(gen_random_uuid(), %L, (SELECT specialty FROM public.user_profiles WHERE id = auth.uid()), ''fuse'', ''changed it'')', p_wo)
    WHEN 'admin inProgress' THEN format('SELECT public.rpc_admin_update_order(%L, ''{"status":"inProgress"}'', ''x'')', p_wo)
    WHEN 'admin pendingParts' THEN format('SELECT public.rpc_admin_update_order(%L, ''{"status":"pendingParts"}'', ''x'')', p_wo)
    WHEN 'admin completed' THEN format('SELECT public.rpc_admin_update_order(%L, ''{"status":"completed"}'', ''x'')', p_wo)
    WHEN 'admin completed before' THEN format('SELECT public.rpc_admin_update_order(%L, jsonb_build_object(''status'', ''completed'', ''completed_at'', now() - interval ''1 hour''), ''x'')', p_wo)
    WHEN 'admin title' THEN format('SELECT public.rpc_admin_update_order(%L, ''{"title":"T other"}'', ''x'')', p_wo)
    WHEN 'admin closed' THEN format('SELECT public.rpc_admin_update_order(%L, ''{"status":"verifiedClosed"}'', ''x'')', p_wo)
    WHEN 'admin times' THEN format('SELECT public.rpc_admin_update_order(%L, jsonb_build_object(''created_at'', now() - interval ''9 hours'', ''completed_at'', now() - interval ''6 hours''), ''x'')', p_wo)
    WHEN 'admin give2' THEN format('SELECT public.rpc_admin_update_order(%L, jsonb_build_object(''status'', ''assigned'', ''assigned_to_technician_id'', pg_temp.u(2)), ''x'')', p_wo)
    WHEN 'give7' THEN format('SELECT public.rpc_admin_update_order(%L, jsonb_build_object(''assigned_to_technician_id'', pg_temp.u(7)), ''shift change'')', p_wo) END) END;
  IF said <> 'accepted' THEN RAISE EXCEPTION 'FAIL: % by % was refused: %', p_call, p_user, said; END IF;
  PERFORM pg_temp.passed(p_wo, p_hours);
END $$;
-- The stops of one order as an engineer's report gets them, the oldest first.
CREATE FUNCTION pg_temp.stop(p_wo uuid, p_nth int DEFAULT 1, p_from timestamptz DEFAULT now() - interval '9 days')
RETURNS TABLE(reporter uuid, people uuid[], people_hours numeric[], helpers uuid[], hours numeric, repair_hours numeric, repair_started_at timestamptz, started_at timestamptz, ended_at timestamptz, repaired_at timestamptz)
LANGUAGE sql AS $$
  SELECT reporter, people, people_hours, helpers, hours, repair_hours, repair_started_at, started_at, ended_at, repaired_at
  FROM public.rpc_stop_events(p_from, now(), (SELECT machine_id FROM public.work_orders WHERE id = p_wo)) WHERE work_order_id = p_wo ORDER BY started_at OFFSET p_nth - 1 LIMIT 1
$$;

DO $$
DECLARE
  m text := (SELECT min(id) FROM public.machines WHERE department = 'drawing');
  w uuid;
  e record;
  v_all uuid[];
  v_from timestamptz := now() - interval '9 days';
  mech uuid := pg_temp.u(2);
  elec uuid := pg_temp.u(3);
  mech2 uuid := pg_temp.u(7);
BEGIN
  -- Reported, started an hour later, three hours' wait for a part, handed to the electricians, finished.
  w := pg_temp.report(1, m);
  PERFORM pg_temp.passed(w, 1);
  PERFORM pg_temp.then(2, 'start', w, 1);
  PERFORM pg_temp.then(2, 'wait', w, 3);
  PERFORM pg_temp.then(2, 'resume', w, 1);
  PERFORM pg_temp.then(2, 'transfer', w, 2);
  PERFORM pg_temp.then(3, 'start', w, 1.5);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('still going on: it counts up to now', e.ended_at IS NULL AND e.hours = 9.5 AND e.repair_hours = 3.5);
  PERFORM pg_temp.then(3, 'complete', w, 4);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('the one who reported it is named', e.reporter = pg_temp.u(1));
  PERFORM pg_temp.ok('a fault that was handed over names both who worked on it, each with his own hours', e.people = ARRAY[mech, elec] AND e.people_hours = ARRAY[2, 1.5]::numeric[]);
  PERFORM pg_temp.ok('the stop took nine hours and a half, the repair three and a half: not the wait for a part, nor for the second man',
    e.hours = 9.5 AND e.repair_hours = 3.5 AND e.repair_started_at = e.started_at + interval '1 hour');
  SELECT * INTO e FROM pg_temp.stop(w, 1, now() - interval '5 hours');
  PERFORM pg_temp.ok('a period that begins in the middle counts its own hours only', e.hours = 1 AND e.repair_hours = 1 AND e.people_hours = ARRAY[0, 1]::numeric[]);

  -- Finished, sent back, worked on again, then handed over: the first man's second turn is his.
  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'start', w, 1);
  PERFORM pg_temp.then(2, 'complete', w, 2);
  PERFORM pg_temp.then(1, 'reject', w, 1);
  PERFORM pg_temp.then(2, 'helper7', w, 1);
  SELECT * INTO e FROM pg_temp.stop(w, 1);
  PERFORM pg_temp.ok('the first stop of an order that came back', e.people = ARRAY[mech] AND e.people_hours = ARRAY[1.0]::numeric[] AND e.repair_hours = 1 AND e.repaired_at IS NULL);
  PERFORM pg_temp.ok('a helper who came after it was over is not on it', e.helpers = '{}');
  SELECT * INTO e FROM pg_temp.stop(w, 2);
  PERFORM pg_temp.ok('the second is his too, from the moment it was sent back, with the helper', e.people = ARRAY[mech] AND e.repair_hours = 2 AND e.repair_started_at = e.started_at AND e.helpers = ARRAY[mech2]);
  PERFORM pg_temp.then(2, 'transfer', w, 1);
  PERFORM pg_temp.then(3, 'start', w, 2);
  PERFORM pg_temp.then(3, 'complete', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w, 2);
  PERFORM pg_temp.ok('handed over after that: two hours each', e.people = ARRAY[mech, elec] AND e.people_hours = ARRAY[2, 2]::numeric[] AND e.repair_hours = 4 AND e.repaired_at = e.ended_at);

  -- The machine ran in part, stopped again, ran in part again: one man all along.
  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'start', w, 1);
  PERFORM pg_temp.then(2, 'partial', w, 1);
  PERFORM pg_temp.then(2, 'stopped', w, 2);
  PERFORM pg_temp.then(2, 'partial', w, 1);
  PERFORM pg_temp.then(2, 'complete', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w, 2);
  PERFORM pg_temp.ok('a stop that he worked through from before it began is his', e.people = ARRAY[mech] AND e.people_hours = ARRAY[2.0]::numeric[] AND e.repair_hours = 2);
  PERFORM pg_temp.ok('finished while it ran in part: the repair is counted once, on its last stop, when it was finished',
    e.repaired_at = e.ended_at + interval '1 hour' AND (SELECT s.repaired_at IS NULL FROM pg_temp.stop(w, 1) s));
  PERFORM pg_temp.ok('a period that began after the machine stood last, and in which its repair was finished, has the repair when asked for it, with no stopped hours',
    (SELECT count(*) = 1 AND bool_and(s.hours = 0 AND s.repaired_at = e.repaired_at AND s.people = ARRAY[mech]) FROM public.rpc_stop_events(e.ended_at + interval '30 minutes', now() + interval '1 second', m, NULL, true) s WHERE s.work_order_id = w)
    AND NOT EXISTS (SELECT 1 FROM public.rpc_stop_events(e.ended_at + interval '30 minutes', now(), m) s WHERE s.work_order_id = w)
    AND NOT EXISTS (SELECT 1 FROM public.rpc_stop_events(e.repaired_at + interval '1 minute', now() + interval '1 minute', m, NULL, true) s WHERE s.work_order_id = w));
  PERFORM pg_temp.ok('and there are two of them, not the time it ran', pg_temp.refusal(format('SELECT 1/(CASE WHEN (SELECT count(*) FROM public.rpc_stop_events(%L, now()) WHERE work_order_id = %L) = 2 THEN 1 ELSE 0 END)', v_from, w)) = 'accepted');

  -- It ran in part before anybody came, and was given out later.
  w := pg_temp.report(1, m);
  PERFORM pg_temp.passed(w, 1);
  PERFORM pg_temp.then(2, 'partial', w, 1);
  PERFORM pg_temp.then(2, 'take', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('nobody is named for a stop that was over before it was given out', e.people = '{}' AND e.repair_hours IS NULL AND e.hours = 1);
  PERFORM pg_temp.then(2, 'start', w, 1);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('nor once somebody has started', e.people = '{}' AND e.repair_hours IS NULL AND e.repaired_at IS NULL);
  PERFORM pg_temp.then(2, 'complete', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('until he finishes it: the repair is his, without hours of the stop', e.people = ARRAY[mech] AND e.people_hours = ARRAY[NULL]::numeric[] AND e.repaired_at IS NOT NULL);

  -- Given out and not started.
  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'take', w, 1);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('given out and not started: his, with no repair yet', e.people = ARRAY[mech] AND e.people_hours = ARRAY[NULL::numeric] AND e.repair_hours IS NULL AND e.repair_started_at IS NULL);

  -- A helper who is then given the order.
  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'start', w, 0);
  PERFORM pg_temp.then(2, 'helper7', w, 2);
  PERFORM pg_temp.then(5, 'give7', w, 1);
  PERFORM pg_temp.then(7, 'complete', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('the admin gave it to somebody else in the middle: each his own hours, and nobody twice',
    e.people = ARRAY[mech, mech2] AND e.people_hours = ARRAY[2, 1]::numeric[] AND e.helpers = '{}');

  -- Closed, and opened again.
  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'start', w, 1);
  PERFORM pg_temp.then(2, 'complete', w, 1);
  PERFORM pg_temp.then(1, 'close', w, 5);
  PERFORM pg_temp.then(1, 'reopen', w, 1);
  SELECT * INTO e FROM pg_temp.stop(w, 2);
  PERFORM pg_temp.ok('opened again: nobody has it until it is taken', e.people = '{}' AND e.repair_hours IS NULL AND e.ended_at IS NULL AND e.helpers = '{}');
  PERFORM pg_temp.then(7, 'start', w, 2);
  SELECT * INTO e FROM pg_temp.stop(w, 2);
  PERFORM pg_temp.ok('then it is the one who started it, from when he did', e.people = ARRAY[mech2] AND e.people_hours = ARRAY[2.0]::numeric[] AND e.repair_started_at = e.started_at + interval '1 hour');
  SELECT * INTO e FROM pg_temp.stop(w, 1);
  PERFORM pg_temp.ok('and the first stop stays the first man''s', e.people = ARRAY[mech] AND e.hours = 1);

  -- From before the history was kept.
  w := pg_temp.report(4, m);
  PERFORM pg_temp.passed(w, 1);
  PERFORM pg_temp.then(2, 'start', w, 2);
  PERFORM pg_temp.then(2, 'complete', w, 0);
  PERFORM set_config('session_replication_role', 'replica', true);
  DELETE FROM public.work_order_events WHERE work_order_id = w;
  PERFORM set_config('session_replication_role', 'origin', true);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('an order with no history goes by who has it and when it was started', e.people = ARRAY[mech] AND e.people_hours = ARRAY[2.0]::numeric[] AND e.repair_hours = 2 AND e.reporter = pg_temp.u(4));

  INSERT INTO public.machine_internal_stops (machine_id, started_at, ended_at, category, reason, created_by)
    VALUES (m, now() - interval '30 hours', now() - interval '29 hours', 'internal', 'T colour change', pg_temp.u(4));
  SELECT * INTO e FROM public.rpc_stop_events(v_from, now(), m) WHERE title = 'T colour change';
  PERFORM pg_temp.ok('an internal stop names who logged it and no repair', e.reporter = pg_temp.u(4) AND e.people = '{}' AND e.helpers = '{}' AND e.repair_hours IS NULL);

  SELECT array_agg(s.event_id) INTO v_all FROM public.rpc_stop_events(v_from, now(), m) s;
  PERFORM pg_temp.ok('each stop comes once', cardinality(v_all) = (SELECT count(DISTINCT x) FROM unnest(v_all) x) AND cardinality(v_all) = 12);
  SELECT * INTO e FROM public.rpc_stop_events(v_from, now(), m) ORDER BY started_at OFFSET 2 LIMIT 1;
  PERFORM pg_temp.ok('asked for what came before a moment: the stop that began then with all its hours, and nothing later',
    (SELECT count(*) = 3 AND max(s.started_at) = e.started_at AND max(s.hours) FILTER (WHERE s.event_id = e.event_id) = e.hours
       AND max(s.repair_hours) FILTER (WHERE s.event_id = e.event_id) IS NOT DISTINCT FROM e.repair_hours FROM public.rpc_stop_events(v_from, now(), m, e.started_at) s));
  PERFORM pg_temp.ok('a phone that asks as before is answered', (SELECT count(*) FROM public.rpc_stop_events(p_from => v_from, p_to => now(), p_machine_id => m)) = 12);
  PERFORM pg_temp.ok('an upside-down period is empty, not an error', NOT EXISTS (SELECT 1 FROM public.rpc_stop_events(now(), v_from) WHERE hours > 0));
  PERFORM pg_temp.ok('the nine o''clock report still reads the stops',
    (SELECT sum(jsonb_array_length(private.report_data(pg_temp.u(4), ((now() AT TIME ZONE 'Africa/Cairo')::date - n)) -> 'stops')) FROM generate_series(0, 2) n) >= 12);
  PERFORM pg_temp.ok('nobody who is not signed in may ask', NOT has_function_privilege('anon', 'public.rpc_stop_events(timestamptz, timestamptz, text, timestamptz, boolean)', 'EXECUTE'));
END $$;

-- The roads that go past the start button: the admin's corrections, and the two halves of an old two-trade order.
DO $$
DECLARE
  m text := (SELECT max(id) FROM public.machines WHERE department = 'drawing');
  mech uuid := pg_temp.u(2);
  elec uuid := pg_temp.u(3);
  mech2 uuid := pg_temp.u(7);
  w uuid;
  e record;
BEGIN
  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'take', w, 1);
  PERFORM pg_temp.then(5, 'admin inProgress', w, 2);
  PERFORM pg_temp.then(2, 'complete', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('the admin set it in work: still the work of the man who had it', e.people = ARRAY[mech] AND e.people_hours = ARRAY[2]::numeric[] AND e.repair_hours = 2);

  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'take', w, 1);
  PERFORM pg_temp.then(5, 'admin pendingParts', w, 2);
  PERFORM pg_temp.then(2, 'resume', w, 1);
  PERFORM pg_temp.then(2, 'partial', w, 1);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('or waiting, and the machine then ran in part', e.people = ARRAY[mech] AND e.people_hours = ARRAY[1]::numeric[] AND e.repair_hours = 1);

  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'take', w, 1);
  PERFORM pg_temp.then(5, 'admin completed', w, 1);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('the admin marked it finished: his, with no hours, as nobody wrote when he worked', e.people = ARRAY[mech] AND e.people_hours = ARRAY[NULL]::numeric[] AND e.repair_hours IS NULL);
  PERFORM pg_temp.then(1, 'reject', w, 2);
  PERFORM pg_temp.then(2, 'complete', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w, 1);
  PERFORM pg_temp.ok('and stays his when it is sent back', e.people = ARRAY[mech] AND e.people_hours = ARRAY[NULL]::numeric[]);
  SELECT * INTO e FROM pg_temp.stop(w, 2);
  PERFORM pg_temp.ok('with the second stop''s hours his too', e.people = ARRAY[mech] AND e.people_hours = ARRAY[2]::numeric[] AND e.repair_hours = 2);

  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'take', w, 1);
  PERFORM pg_temp.then(5, 'admin closed', w, 1);
  PERFORM pg_temp.then(1, 'reopen', w, 1);
  PERFORM pg_temp.then(7, 'take', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w, 1);
  PERFORM pg_temp.ok('a stop that was over is not given to the next man', e.people = ARRAY[mech]);

  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'start', w, 1);
  PERFORM pg_temp.then(2, 'complete', w, 0);
  PERFORM pg_temp.then(5, 'admin times', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('the admin corrected the times: he is still named, with no hours that could not be', e.hours = 3 AND e.people = ARRAY[mech] AND e.people_hours = ARRAY[NULL]::numeric[] AND e.repair_hours IS NULL);

  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'take', w, 3);
  PERFORM pg_temp.then(5, 'admin completed before', w, 1);
  PERFORM pg_temp.then(1, 'reject', w, 1);
  SELECT * INTO e FROM pg_temp.stop(w, 1);
  PERFORM pg_temp.ok('nor is he lost when it is then sent back', e.hours = 2 AND e.people = ARRAY[mech] AND e.people_hours = ARRAY[NULL]::numeric[]);

  w := pg_temp.report(1, m);
  PERFORM pg_temp.then(2, 'start', w, 1);
  PERFORM pg_temp.then(2, 'complete', w, 0);
  PERFORM pg_temp.then(5, 'give7', w, 1);
  PERFORM pg_temp.then(1, 'reject', w, 2);
  PERFORM pg_temp.then(7, 'complete', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w, 2);
  PERFORM pg_temp.ok('given to another after it was finished, then sent back: that one''s hours', e.people = ARRAY[mech2] AND e.people_hours = ARRAY[2]::numeric[]);

  -- Two trades on one order, as the older phones wrote them. New reports have one, so it is made two by hand.
  w := pg_temp.report(1, m);
  PERFORM set_config('session_replication_role', 'replica', true);
  UPDATE public.work_orders SET breakdown_type = 'mechanical_electrical', failure_categories = '{mechanical,electrical}' WHERE id = w;
  INSERT INTO public.work_order_specialty_tracks (work_order_id, specialty) VALUES (w, 'electrical');
  PERFORM set_config('session_replication_role', 'origin', true);
  PERFORM pg_temp.then(2, 'start', w, 1);
  PERFORM pg_temp.then(3, 'track', w, 1);
  PERFORM pg_temp.then(3, 'half', w, 3);
  PERFORM pg_temp.then(2, 'complete', w, 1);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('two trades: the electrician''s hours end with his half', e.people = ARRAY[mech, elec] AND e.people_hours = ARRAY[5, 1]::numeric[] AND e.repair_hours = 5);
  PERFORM pg_temp.then(1, 'close', w, 1);
  PERFORM pg_temp.then(1, 'reopen', w, 1);
  PERFORM pg_temp.then(7, 'start', w, 1);
  SELECT * INTO e FROM pg_temp.stop(w, 1);
  PERFORM pg_temp.ok('and opening it again changes nothing in what was', e.people = ARRAY[mech, elec] AND e.people_hours = ARRAY[5, 1]::numeric[]);
  SELECT * INTO e FROM pg_temp.stop(w, 2);
  PERFORM pg_temp.ok('the new stop is the new man''s', e.people = ARRAY[mech2] AND e.people_hours = ARRAY[1]::numeric[]);

  w := pg_temp.report(1, m);
  PERFORM set_config('session_replication_role', 'replica', true);
  UPDATE public.work_orders SET breakdown_type = 'mechanical_electrical', failure_categories = '{mechanical,electrical}' WHERE id = w;
  INSERT INTO public.work_order_specialty_tracks (work_order_id, specialty) VALUES (w, 'electrical');
  PERFORM set_config('session_replication_role', 'origin', true);
  PERFORM pg_temp.then(2, 'track', w, 1);
  PERFORM pg_temp.then(3, 'track', w, 1);
  PERFORM pg_temp.then(2, 'half', w, 3);
  PERFORM pg_temp.then(3, 'half', w, 1);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('two halves, each started on its own: each man his own half', e.people = ARRAY[mech, elec] AND e.people_hours = ARRAY[2, 4]::numeric[] AND e.repair_hours = 5);
END $$;

-- Who is shown what stays as it was.
UPDATE public.user_profiles SET department = 'stranding' WHERE id = pg_temp.u(1);
SELECT pg_temp.act_as(1);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM pg_temp.ok('production of another department is not shown this one''s internal stops',
    NOT EXISTS (SELECT 1 FROM public.rpc_stop_events(now() - interval '9 days', now()) WHERE title = 'T colour change'));
END $$;
RESET ROLE;
SELECT pg_temp.act_as(2);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM pg_temp.ok('maintenance supervisors see the faults and who repaired them, and no internal stops',
    (SELECT count(*) > 0 AND bool_and(kind <> 'internal') AND bool_or(cardinality(people) = 2) FROM public.rpc_stop_events(now() - interval '9 days', now())));
END $$;
RESET ROLE;

-- A flow that asks the manager before the repair, and production after it: a no sends it back, two lines of history at one moment.
DO $$
DECLARE
  f uuid := (SELECT id FROM public.flows WHERE key = 'maintenance');
  g jsonb := (SELECT draft FROM public.flows WHERE key = 'maintenance');
  w uuid;
  e record;
BEGIN
  g := pg_temp.plus(g, '{"id":"accept","kind":"approval","who":[{"who":"department_supervisors"}],"need":"any","text":{"ar":"","en":""},"note_required":false,"hours":null,"late":"remind","late_to":[],"next":{"yes":"verifiedClosed","no":"inProgress"}}');
  g := pg_temp.plus(pg_temp.plus(g, '{"id":"ask","kind":"approval","who":[{"who":"roles","roles":["PLANT_MANAGER"]}],"need":"any","text":{"ar":"","en":""},"note_required":false,"hours":null,"late":"remind","late_to":[],"next":{"yes":"inProgress","no":"bad"}}'),
    '{"id":"bad","kind":"end","result":"refused","next":{}}');
  g := pg_temp.patch(g, 'tell', '{"next":{"done":"ask"}}');
  g := jsonb_set(g, '{nodes}', (SELECT jsonb_agg(CASE WHEN n ->> 'id' NOT IN ('inProgress') AND n -> 'next' ->> 'done' = 'verifiedClosed' THEN jsonb_set(n, '{next,done}', '"accept"') ELSE n END) FROM jsonb_array_elements(g -> 'nodes') n));
  UPDATE public.user_profiles SET department = 'drawing' WHERE id = pg_temp.u(1);
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.save(f, g);
  PERFORM public.rpc_flow_trial_setup('drawing', ARRAY[pg_temp.u(1), pg_temp.u(2), pg_temp.u(6)]);
  PERFORM public.rpc_flow_trial(f, (SELECT draft_at FROM public.flows WHERE id = f));
  w := pg_temp.report(1, 'TRIAL-01');
  PERFORM pg_temp.act_as(6);
  PERFORM public.rpc_flow_answer(pg_temp.task(w), 'yes');
  PERFORM pg_temp.then(2, 'start', w, 1);
  PERFORM pg_temp.then(2, 'complete', w, 1);
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_flow_answer(pg_temp.task(w), 'no', 'still leaking');
  PERFORM pg_temp.passed(w, 3);
  SELECT * INTO e FROM pg_temp.stop(w, 2);
  PERFORM pg_temp.ok('sent back by a flow: the repair goes on from that moment, and it is his', e.repair_hours = 3 AND e.repair_started_at = e.started_at AND e.people = ARRAY[pg_temp.u(2)] AND e.people_hours = ARRAY[3.0]::numeric[]);
  SELECT count(*) AS n INTO e FROM public.rpc_stop_events(now() - interval '9 days', now()) WHERE work_order_id = w;
  PERFORM pg_temp.ok('and a trial machine is in no report but its own', e.n = 0);

  -- Refused before anybody worked on it.
  w := pg_temp.report(1, 'TRIAL-01');
  PERFORM pg_temp.then(5, 'admin give2', w, 1);
  PERFORM pg_temp.act_as(6);
  PERFORM public.rpc_flow_answer(pg_temp.task(w), 'no', 'not a fault');
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('a refused report is nobody''s repair', e.ended_at IS NOT NULL AND e.people = '{}' AND e.repair_hours IS NULL);
  PERFORM pg_temp.then(5, 'admin title', w, 0);
  SELECT * INTO e FROM pg_temp.stop(w);
  PERFORM pg_temp.ok('nor after the admin corrects its title', e.people = '{}');
END $$;
ROLLBACK;
