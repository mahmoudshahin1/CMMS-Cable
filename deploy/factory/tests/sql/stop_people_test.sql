-- Who reported a stop, who repaired it, who helped, and how long the repair itself took.
-- Run on a THROWAWAY database that has the migrations and the seed; everything is rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/stop_people_test.sql
BEGIN;
INSERT INTO auth.users (id, email)
  SELECT ('b0000000-0000-0000-0000-00000000000' || n)::uuid, 'people-' || n || '@test.local' FROM generate_series(1, 6) n;
INSERT INTO public.user_profiles (id, full_name, role, department) VALUES
  ('b0000000-0000-0000-0000-000000000001', 'P operator', 'OPERATOR', 'drawing'),
  ('b0000000-0000-0000-0000-000000000002', 'P ahmed', 'TECHNICIAN', NULL),
  ('b0000000-0000-0000-0000-000000000003', 'P sayed', 'TECHNICIAN', NULL),
  ('b0000000-0000-0000-0000-000000000004', 'P helper', 'TECHNICIAN', NULL),
  ('b0000000-0000-0000-0000-000000000005', 'P engineer', 'MAINTENANCE_ENGINEER', NULL),
  ('b0000000-0000-0000-0000-000000000006', 'P other department', 'PRODUCTION_SUPERVISOR', 'stranding')
ON CONFLICT (id) DO UPDATE SET full_name = EXCLUDED.full_name, role = EXCLUDED.role, department = EXCLUDED.department;

CREATE FUNCTION pg_temp.act_as(p_user int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', format('{"sub":"b0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p_user), true)
$$;
CREATE FUNCTION pg_temp.who(p_user int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('b0000000-0000-0000-0000-00000000000' || p_user)::uuid $$;
CREATE FUNCTION pg_temp.ok(p_what text, p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %', p_what; END IF;
  RAISE NOTICE 'ok: %', p_what;
END $$;
-- One line of an order's history, at an hour of the test's day.
CREATE FUNCTION pg_temp.happened(p_wo uuid, p_type text, p_by int, p_at timestamptz, p_old text, p_new text) RETURNS void LANGUAGE sql AS $$
  INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status)
  VALUES (gen_random_uuid(), p_wo, p_type, pg_temp.who(p_by), p_at, p_at, p_old, p_new)
$$;
GRANT ALL ON FUNCTION pg_temp.ok(text, boolean), pg_temp.who(int), pg_temp.act_as(int) TO authenticated;

-- The orders are written as they would stand after a day's work: the clock inside a test does not move.
SET LOCAL session_replication_role = replica;
DO $$
DECLARE
  m text := (SELECT min(id) FROM public.machines WHERE department = 'drawing');
  d timestamptz := ((now() AT TIME ZONE 'Africa/Cairo')::date - 3)::timestamp AT TIME ZONE 'Africa/Cairo';
  -- handed: Ahmed starts, waits for a part, hands over; Sayed finishes. back: finished, refused, finished again.
  handed uuid := 'b1000000-0000-0000-0000-000000000001';
  back uuid := 'b1000000-0000-0000-0000-000000000002';
  old uuid := 'b1000000-0000-0000-0000-000000000003';
  waiting uuid := 'b1000000-0000-0000-0000-000000000004';
  partial uuid := 'b1000000-0000-0000-0000-000000000005';
  h interval := '1 hour';
BEGIN
  INSERT INTO public.work_orders (id, code, title, machine_id, type, priority, breakdown_type, status, reported_by, assigned_to_technician_id, created_at, started_at, completed_at, closed_at, updated_at) VALUES
    (handed, 'PT-1', 'P handed', m, 'breakdown', 'high', 'mechanical', 'verifiedClosed', pg_temp.who(1), pg_temp.who(3), d + 8*h, d + 9*h, d + 18*h, d + 30*h, d + 30*h),
    (back, 'PT-2', 'P back', m, 'breakdown', 'high', 'electrical', 'completed', pg_temp.who(1), pg_temp.who(2), d + 20*h, d + 21*h, d + 27*h, NULL, d + 27*h),
    (old, 'PT-3', 'P old', m, 'breakdown', 'high', 'mechanical', 'verifiedClosed', pg_temp.who(5), pg_temp.who(3), d + 30*h, d + 31*h, d + 33*h, d + 34*h, d + 34*h),
    (waiting, 'PT-4', 'P waiting', m, 'breakdown', 'high', 'mechanical', 'assigned', pg_temp.who(1), pg_temp.who(2), d + 40*h, NULL, NULL, NULL, d + 41*h),
    (partial, 'PT-5', 'P partial', m, 'breakdown', 'high', 'mechanical', 'completed', pg_temp.who(1), pg_temp.who(3), d + 42*h, d + 43*h, d + 50*h, NULL, d + 50*h);
  PERFORM pg_temp.happened(handed, 'REPORTED', 1, d + 8*h, NULL, 'open');
  PERFORM pg_temp.happened(handed, 'ASSIGNED', 5, d + 8.5*h, 'open', 'assigned');
  PERFORM pg_temp.happened(handed, 'REPAIR_STARTED', 2, d + 9*h, 'assigned', 'inProgress');
  PERFORM pg_temp.happened(handed, 'PHOTO_ATTACHED', 2, d + 9.5*h, 'inProgress', 'inProgress');
  PERFORM pg_temp.happened(handed, 'WAITING_FOR_PARTS', 2, d + 10*h, 'inProgress', 'pendingParts');
  PERFORM pg_temp.happened(handed, 'PARTS_RECEIVED', 5, d + 13*h, 'pendingParts', 'inProgress');
  PERFORM pg_temp.happened(handed, 'ASSIGNED', 5, d + 14*h, 'inProgress', 'assigned');
  PERFORM pg_temp.happened(handed, 'REPAIR_STARTED', 3, d + 16*h, 'assigned', 'inProgress');
  PERFORM pg_temp.happened(handed, 'REPAIR_COMPLETED', 3, d + 18*h, 'inProgress', 'completed');
  PERFORM pg_temp.happened(handed, 'CLOSED', 5, d + 30*h, 'completed', 'verifiedClosed');
  INSERT INTO public.work_order_helpers (work_order_id, user_id) VALUES (handed, pg_temp.who(4));

  -- Sayed finished it the first time; production sent it back and Ahmed finished it.
  PERFORM pg_temp.happened(back, 'REPORTED', 1, d + 20*h, NULL, 'open');
  PERFORM pg_temp.happened(back, 'REPAIR_STARTED', 3, d + 21*h, 'open', 'inProgress');
  PERFORM pg_temp.happened(back, 'REPAIR_COMPLETED', 3, d + 22*h, 'inProgress', 'completed');
  PERFORM pg_temp.happened(back, 'COMPLETION_REJECTED', 1, d + 24*h, 'completed', 'inProgress');
  PERFORM pg_temp.happened(back, 'REPAIR_COMPLETED', 2, d + 27*h, 'inProgress', 'completed');
  INSERT INTO public.work_order_past_stops (work_order_id, machine_id, started_at, ended_at) VALUES (back, m, d + 20*h, d + 22*h);
  UPDATE public.work_orders SET down_since = d + 24*h WHERE id = back;

  -- The machine ran in part before anybody had started; the repair came later, while it ran.
  PERFORM pg_temp.happened(partial, 'REPORTED', 1, d + 42*h, NULL, 'open');
  PERFORM pg_temp.happened(partial, 'PARTIAL_RUN', 5, d + 42.5*h, 'open', 'open');
  PERFORM pg_temp.happened(partial, 'REPAIR_STARTED', 3, d + 43*h, 'open', 'inProgress');
  PERFORM pg_temp.happened(partial, 'REPAIR_COMPLETED', 3, d + 50*h, 'inProgress', 'completed');
  INSERT INTO public.work_order_past_stops (work_order_id, machine_id, started_at, ended_at) VALUES (partial, m, d + 42*h, d + 42.5*h);
  UPDATE public.work_orders SET partial_since = d + 42.5*h WHERE id = partial;

  INSERT INTO public.machine_internal_stops (machine_id, started_at, ended_at, category, reason, created_by) VALUES (m, d + 52*h, d + 53*h, 'internal', 'P colour change', pg_temp.who(1));
END $$;
SET LOCAL session_replication_role = origin;

SELECT pg_temp.act_as(5);
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  d timestamptz := ((now() AT TIME ZONE 'Africa/Cairo')::date - 3)::timestamp AT TIME ZONE 'Africa/Cairo';
  h interval := '1 hour';
  e record;
  v_all uuid[];
BEGIN
  SELECT * INTO e FROM public.rpc_stop_events(d, now()) WHERE title = 'P handed';
  PERFORM pg_temp.ok('the one who reported it is named', e.reporter = pg_temp.who(1));
  PERFORM pg_temp.ok('a repair that was handed over names both who worked on it, and who gave it out is not one of them', e.people = ARRAY[pg_temp.who(2), pg_temp.who(3)]);
  PERFORM pg_temp.ok('the helper is named apart', e.helpers = ARRAY[pg_temp.who(4)]);
  PERFORM pg_temp.ok('the stop took ten hours, the repair four: not the wait for a part, nor for the second man', e.hours = 10 AND e.repair_hours = 4 AND e.repair_started_at = d + 9*h);

  SELECT * INTO e FROM public.rpc_stop_events(d + 17*h, now()) WHERE title = 'P handed';
  PERFORM pg_temp.ok('a period that begins in the middle counts its own hours only', e.hours = 1 AND e.repair_hours = 1 AND e.repair_started_at = d + 9*h);

  SELECT * INTO e FROM public.rpc_stop_events(d, now()) WHERE title = 'P back' AND started_at = d + 20*h;
  PERFORM pg_temp.ok('the first stop of an order that came back is his who finished it then', e.people = ARRAY[pg_temp.who(3)] AND e.repair_hours = 1);
  SELECT * INTO e FROM public.rpc_stop_events(d, now()) WHERE title = 'P back' AND started_at = d + 24*h;
  PERFORM pg_temp.ok('the second is his who finished it after, from the moment it was sent back', e.people = ARRAY[pg_temp.who(2)] AND e.repair_hours = 3 AND e.repair_started_at = d + 24*h);

  SELECT * INTO e FROM public.rpc_stop_events(d, now()) WHERE title = 'P old';
  PERFORM pg_temp.ok('an order with no history goes by who has it and when it was started', e.people = ARRAY[pg_temp.who(3)] AND e.repair_hours = 2 AND e.repair_started_at = d + 31*h);

  SELECT * INTO e FROM public.rpc_stop_events(d, now()) WHERE title = 'P waiting';
  PERFORM pg_temp.ok('given out and not started: his, with no repair yet', e.people = ARRAY[pg_temp.who(2)] AND e.repair_hours IS NULL AND e.repair_started_at IS NULL AND e.ended_at IS NULL);

  SELECT * INTO e FROM public.rpc_stop_events(d, now()) WHERE title = 'P partial';
  PERFORM pg_temp.ok('nobody is named for a stop that was over before anybody started', e.people = '{}' AND e.repair_hours IS NULL AND e.hours = 0.5);

  SELECT * INTO e FROM public.rpc_stop_events(d, now()) WHERE title = 'P colour change';
  PERFORM pg_temp.ok('an internal stop names who logged it and no repair', e.reporter = pg_temp.who(1) AND e.people = '{}' AND e.helpers = '{}' AND e.repair_hours IS NULL);

  SELECT array_agg(s.event_id ORDER BY s.started_at DESC, s.event_id) INTO v_all FROM public.rpc_stop_events(d, now()) s;
  PERFORM pg_temp.ok('each stop comes once', cardinality(v_all) = (SELECT count(DISTINCT x) FROM unnest(v_all) x) AND cardinality(v_all) = 7);
  SELECT * INTO e FROM public.rpc_stop_events(d, now(), NULL, d + 20*h) s ORDER BY s.started_at DESC LIMIT 1;
  PERFORM pg_temp.ok('asked for what came before a moment, the stop that began then is still there, with all its hours', e.started_at = d + 20*h AND e.hours = 2);
  PERFORM pg_temp.ok('and nothing later is', (SELECT count(*) FROM public.rpc_stop_events(d, now(), NULL, d + 20*h)) = 2);
  PERFORM pg_temp.ok('a phone that asks as before is answered', (SELECT count(*) FROM public.rpc_stop_events(p_from => d, p_to => now(), p_machine_id => (SELECT min(id) FROM public.machines WHERE department = 'drawing'))) = 7);
END $$;

RESET ROLE;
SELECT pg_temp.act_as(6);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM pg_temp.ok('another department''s production supervisor is still not shown this one''s internal stop',
    NOT EXISTS (SELECT 1 FROM public.rpc_stop_events(now() - interval '5 days', now()) WHERE title = 'P colour change'));
END $$;
RESET ROLE;
SELECT pg_temp.act_as(2);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM pg_temp.ok('a technician is not shown the internal stops', NOT EXISTS (SELECT 1 FROM public.rpc_stop_events(now() - interval '5 days', now()) WHERE kind = 'internal'));
END $$;
RESET ROLE;
DO $$
BEGIN
  PERFORM pg_temp.ok('nobody who is not signed in may ask', NOT has_function_privilege('anon', 'public.rpc_stop_events(timestamptz, timestamptz, text, timestamptz)', 'EXECUTE'));
  PERFORM pg_temp.ok('the nine o''clock report still reads the stops', private.report_data(pg_temp.who(5), (now() AT TIME ZONE 'Africa/Cairo')::date - 3) ? 'stops');
END $$;
ROLLBACK;
