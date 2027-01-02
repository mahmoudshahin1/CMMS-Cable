-- One trade per report and handing a fault to the other trade.
-- Run on a THROWAWAY database that has the migrations and the seed; everything is rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/one_trade_test.sql
BEGIN;
INSERT INTO auth.users (id, email) VALUES
  ('a0000000-0000-0000-0000-000000000001', 't-prod@test.local'),
  ('a0000000-0000-0000-0000-000000000002', 't-mech@test.local'),
  ('a0000000-0000-0000-0000-000000000003', 't-elec@test.local'),
  ('a0000000-0000-0000-0000-000000000004', 't-eng@test.local');
INSERT INTO public.user_profiles (id, full_name, role, department, specialty) VALUES
  ('a0000000-0000-0000-0000-000000000001', 'T production', 'PRODUCTION_SUPERVISOR', 'drawing', NULL),
  ('a0000000-0000-0000-0000-000000000002', 'T mechanical', 'MAINTENANCE_SUPERVISOR', NULL, 'mechanical'),
  ('a0000000-0000-0000-0000-000000000003', 'T electrical', 'MAINTENANCE_SUPERVISOR', NULL, 'electrical'),
  ('a0000000-0000-0000-0000-000000000004', 'T engineer', 'MAINTENANCE_ENGINEER', NULL, NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, department = EXCLUDED.department, specialty = EXCLUDED.specialty;

CREATE FUNCTION pg_temp.act_as(p_user int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p_user), true)
$$;
CREATE FUNCTION pg_temp.ok(p_what text, p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %', p_what; END IF;
  RAISE NOTICE 'ok: %', p_what;
END $$;
-- The sqlstate a call is refused with, or 'accepted'.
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
  v_wo uuid := gen_random_uuid();
  v_w public.work_orders;
  v_created timestamptz;
BEGIN
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_create_work_order(gen_random_uuid(), v_wo, 'T fault', '', v_machine, 'breakdown', 'high',
                                       p_breakdown_type => 'mechanical_electrical');
  SELECT * INTO v_w FROM public.work_orders WHERE id = v_wo;
  v_created := v_w.created_at;
  PERFORM pg_temp.ok('a "both" report from an older phone is recorded as mechanical',
                     v_w.breakdown_type = 'mechanical' AND v_w.failure_categories = ARRAY['mechanical']);
  PERFORM pg_temp.ok('with one track only',
                     (SELECT array_agg(specialty) FROM public.work_order_specialty_tracks WHERE work_order_id = v_wo) = ARRAY['mechanical']);

  PERFORM pg_temp.ok('production cannot hand it over',
    pg_temp.refusal(format('SELECT public.rpc_transfer_order_trade(gen_random_uuid(), %L, %L)', v_wo, 'electrical')) IN ('42501', 'P0002'));
  PERFORM pg_temp.act_as(3);
  PERFORM pg_temp.ok('the other trade cannot pull it over',
    pg_temp.refusal(format('SELECT public.rpc_transfer_order_trade(gen_random_uuid(), %L, %L)', v_wo, 'electrical')) = '42501');

  PERFORM pg_temp.ok('an older phone of the other trade cannot take it, so it does not stay in the wrong name',
    pg_temp.refusal(format('SELECT public.rpc_assign_work_order(gen_random_uuid(), %L::uuid, %s, auth.uid())', v_wo, v_w.version)) = '42501'
    AND (SELECT status FROM public.work_orders WHERE id = v_wo) = 'open');

  PERFORM pg_temp.act_as(2);
  PERFORM public.rpc_assign_work_order(gen_random_uuid(), v_wo, v_w.version, auth.uid());
  PERFORM pg_temp.act_as(3);
  PERFORM pg_temp.ok('nor take it from the supervisor who has it',
    pg_temp.refusal(format('SELECT public.rpc_assign_work_order(gen_random_uuid(), %L::uuid, %s, auth.uid())', v_wo, (SELECT version FROM public.work_orders WHERE id = v_wo))) = '42501');
  PERFORM pg_temp.act_as(2);
  PERFORM public.rpc_start_work_order(gen_random_uuid(), v_wo, (SELECT version FROM public.work_orders WHERE id = v_wo));
  PERFORM public.rpc_transfer_order_trade(gen_random_uuid(), v_wo, 'electrical', 'looks electrical');
  SELECT * INTO v_w FROM public.work_orders WHERE id = v_wo;
  PERFORM pg_temp.ok('after the hand-over it is new again, with the electricians',
                     v_w.status = 'open' AND v_w.breakdown_type = 'electrical' AND v_w.assigned_to_technician_id IS NULL AND v_w.started_at IS NULL);
  PERFORM pg_temp.ok('the stop still counts from the first report', v_w.created_at = v_created AND v_w.completed_at IS NULL);
  PERFORM pg_temp.ok('the track moved', (SELECT array_agg(specialty) FROM public.work_order_specialty_tracks WHERE work_order_id = v_wo) = ARRAY['electrical']);
  PERFORM pg_temp.act_as(2);
  PERFORM pg_temp.ok('the old trade cannot start it any more',
    pg_temp.refusal(format('SELECT public.rpc_start_work_order(gen_random_uuid(), %L, %s)', v_wo, v_w.version)) = '42501');
  PERFORM pg_temp.act_as(4);
  PERFORM pg_temp.ok('the hand-over is in the history',
    EXISTS (SELECT 1 FROM public.work_order_events WHERE work_order_id = v_wo AND event_type = 'TRADE_CHANGED' AND payload ->> 'from' = 'mechanical'));
  PERFORM pg_temp.act_as(4);
  PERFORM pg_temp.ok('handing it to where it already is is refused',
    pg_temp.refusal(format('SELECT public.rpc_transfer_order_trade(gen_random_uuid(), %L, %L)', v_wo, 'electrical')) = 'P0001');

  PERFORM pg_temp.act_as(3);
  PERFORM public.rpc_start_work_order(gen_random_uuid(), v_wo, (SELECT version FROM public.work_orders WHERE id = v_wo));
  PERFORM public.rpc_complete_work_order(gen_random_uuid(), v_wo, (SELECT version FROM public.work_orders WHERE id = v_wo), NULL, NULL);
  SELECT * INTO v_w FROM public.work_orders WHERE id = v_wo;
  PERFORM pg_temp.ok('the electrician finishes without writing anything', v_w.status = 'completed');
  PERFORM pg_temp.ok('a finished order cannot change trade',
    pg_temp.refusal(format('SELECT public.rpc_transfer_order_trade(gen_random_uuid(), %L, %L)', v_wo, 'mechanical')) = '42501'
    OR pg_temp.refusal(format('SELECT public.rpc_transfer_order_trade(gen_random_uuid(), %L, %L)', v_wo, 'mechanical')) = 'P0001');

  -- The fault came back: production says so in one step.
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_confirm_test_run(gen_random_uuid(), v_wo, v_w.version, 'not_fixed', 'العطل رجع');
  PERFORM pg_temp.ok('"the fault is back" reopens the repair', (SELECT status FROM public.work_orders WHERE id = v_wo) = 'inProgress');

  -- A technician cannot hand over, even their own order.
  UPDATE public.user_profiles SET role = 'MAINTENANCE_TECH' WHERE id = 'a0000000-0000-0000-0000-000000000003';
  PERFORM pg_temp.act_as(3);
  PERFORM pg_temp.ok('a technician cannot hand it over',
    pg_temp.refusal(format('SELECT public.rpc_transfer_order_trade(gen_random_uuid(), %L, %L)', v_wo, 'mechanical')) = '42501');

  -- The engineer moves it either way. A partial run ends with the hand-over.
  PERFORM pg_temp.act_as(4);
  PERFORM public.rpc_set_running(gen_random_uuid(), v_wo, 50);
  PERFORM public.rpc_transfer_order_trade(gen_random_uuid(), v_wo, 'mechanical');
  PERFORM pg_temp.ok('the machine counts as stopped again',
    (SELECT running_percent IS NULL AND partial_since IS NULL FROM public.work_orders WHERE id = v_wo)
    AND (SELECT status FROM public.machines WHERE id = v_machine) = 'downtimeMaintenance');

  -- A corrective order handed over leaves the machine running again.
  DECLARE
    v_other text := (SELECT max(id) FROM public.machines WHERE department = 'drawing' AND id <> v_machine);
    v_fix uuid := gen_random_uuid();
  BEGIN
    UPDATE public.machines SET status = 'running' WHERE id = v_other;
    PERFORM public.rpc_create_work_order(gen_random_uuid(), v_fix, 'T corrective', '', v_other, 'corrective', 'medium',
                                         p_breakdown_type => 'mechanical');
    PERFORM public.rpc_start_work_order(gen_random_uuid(), v_fix, (SELECT version FROM public.work_orders WHERE id = v_fix));
    PERFORM public.rpc_transfer_order_trade(gen_random_uuid(), v_fix, 'electrical');
    PERFORM pg_temp.ok('a handed-over corrective order leaves the machine running',
                       (SELECT status FROM public.machines WHERE id = v_other) = 'running');

    -- The same when it was only running in part and nobody had started it.
    v_fix := gen_random_uuid();
    PERFORM public.rpc_create_work_order(gen_random_uuid(), v_fix,
      (SELECT code FROM public.machines WHERE id = v_other) || ': ميكانيكي', '', v_other, 'corrective', 'medium',
      p_breakdown_type => 'mechanical');
    PERFORM public.rpc_set_running(gen_random_uuid(), v_fix, 60);
    PERFORM public.rpc_transfer_order_trade(gen_random_uuid(), v_fix, 'electrical');
    PERFORM pg_temp.ok('so does one that was running in part and not started',
                       (SELECT status FROM public.machines WHERE id = v_other) = 'running');
    PERFORM pg_temp.ok('a title written for the old trade follows the new one',
                       (SELECT title FROM public.work_orders WHERE id = v_fix) LIKE '%: كهربائي');
    -- Another order on the machine, being worked on and running in part, keeps it that way.
    DECLARE
      v_busy uuid := gen_random_uuid();
    BEGIN
      v_fix := gen_random_uuid();
      PERFORM public.rpc_create_work_order(gen_random_uuid(), v_busy, 'T other', '', v_other, 'corrective', 'medium',
                                           p_breakdown_type => 'mechanical');
      PERFORM public.rpc_start_work_order(gen_random_uuid(), v_busy, (SELECT version FROM public.work_orders WHERE id = v_busy));
      PERFORM public.rpc_set_running(gen_random_uuid(), v_busy, 50);
      PERFORM public.rpc_create_work_order(gen_random_uuid(), v_fix, 'T second', '', v_other, 'corrective', 'medium',
                                           p_breakdown_type => 'mechanical');
      PERFORM public.rpc_set_running(gen_random_uuid(), v_fix, 60);
      PERFORM public.rpc_transfer_order_trade(gen_random_uuid(), v_fix, 'electrical');
      PERFORM pg_temp.ok('a machine running in part for another order stays that way',
                         (SELECT status FROM public.machines WHERE id = v_other) = 'partial');
    END;
    PERFORM pg_temp.ok('a typed title is left alone',
                       (SELECT title FROM public.work_orders WHERE id = v_wo) = 'T fault');
  END;
  PERFORM pg_temp.ok('the engineer hands it back', (SELECT breakdown_type FROM public.work_orders WHERE id = v_wo) = 'mechanical');
END $$;
ROLLBACK;
