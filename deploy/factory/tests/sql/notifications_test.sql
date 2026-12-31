-- Who is told about what, and who may read it.
-- Run on a THROWAWAY database that has the migrations and the seed; everything is rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/notifications_test.sql
BEGIN;
INSERT INTO auth.users (id, email)
SELECT format('c0000000-0000-0000-0000-00000000000%s', n)::uuid, format('n%s@test.local', n) FROM generate_series(1, 6) n;
INSERT INTO public.user_profiles (id, full_name, role, department, specialty) VALUES
  ('c0000000-0000-0000-0000-000000000001', 'N production', 'PRODUCTION_SUPERVISOR', 'drawing', NULL),
  ('c0000000-0000-0000-0000-000000000002', 'N mechanical', 'MAINTENANCE_SUPERVISOR', NULL, 'mechanical'),
  ('c0000000-0000-0000-0000-000000000003', 'N electrical', 'MAINTENANCE_SUPERVISOR', NULL, 'electrical'),
  ('c0000000-0000-0000-0000-000000000004', 'N engineer', 'MAINTENANCE_ENGINEER', NULL, NULL),
  ('c0000000-0000-0000-0000-000000000005', 'N general', 'GENERAL_SUPERVISOR', 'drawing', NULL),
  ('c0000000-0000-0000-0000-000000000006', 'N other department', 'PRODUCTION_SUPERVISOR', 'stranding', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, department = EXCLUDED.department, specialty = EXCLUDED.specialty;

CREATE FUNCTION pg_temp.act_as(p_user int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', format('{"sub":"c0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p_user), true)
$$;
CREATE FUNCTION pg_temp.ok(p_what text, p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %', p_what; END IF;
  RAISE NOTICE 'ok: %', p_what;
END $$;
-- Which of the test people were told this about the order, as their numbers.
CREATE FUNCTION pg_temp.told(p_wo uuid, p_kind text) RETURNS int[] LANGUAGE sql AS $$
  SELECT coalesce(array_agg(right(user_id::text, 1)::int ORDER BY right(user_id::text, 1)), '{}') FROM public.notifications
  WHERE work_order_id = p_wo AND kind = p_kind AND user_id::text LIKE 'c0000000-%'
$$;

DO $$
DECLARE
  v_machine text := (SELECT min(id) FROM public.machines WHERE department = 'drawing');
  v_wo uuid := gen_random_uuid();
  v_w public.work_orders;
  v_count int;
BEGIN
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_create_work_order(gen_random_uuid(), v_wo, 'N fault', '', v_machine, 'breakdown', 'high',
                                       p_breakdown_type => 'mechanical');
  PERFORM pg_temp.ok('a new fault is told to that trade only', pg_temp.told(v_wo, 'new_order') = ARRAY[2]);
  PERFORM pg_temp.ok('with the machine and the fault',
    (SELECT title LIKE '% · %' AND body = 'N fault' FROM public.notifications WHERE work_order_id = v_wo LIMIT 1));

  PERFORM pg_temp.act_as(2);
  PERFORM public.rpc_transfer_order_trade(gen_random_uuid(), v_wo, 'electrical');
  PERFORM pg_temp.ok('a hand-over is told to the trade it went to', pg_temp.told(v_wo, 'transferred') = ARRAY[3]);

  PERFORM pg_temp.act_as(3);
  PERFORM public.rpc_start_work_order(gen_random_uuid(), v_wo, (SELECT version FROM public.work_orders WHERE id = v_wo));
  PERFORM public.rpc_complete_work_order(gen_random_uuid(), v_wo, (SELECT version FROM public.work_orders WHERE id = v_wo), NULL, NULL);
  PERFORM pg_temp.ok('a finished repair is told to the department and its general supervisor, once each',
                     pg_temp.told(v_wo, 'done') = ARRAY[1, 5]);

  PERFORM pg_temp.act_as(1);
  SELECT * INTO v_w FROM public.work_orders WHERE id = v_wo;
  PERFORM public.rpc_confirm_test_run(gen_random_uuid(), v_wo, v_w.version, 'not_fixed', 'back');
  PERFORM pg_temp.ok('a fault that is back is told to its trade', pg_temp.told(v_wo, 'came_back') = ARRAY[3]);

  -- A corrective order made without a trade: finishing it and handing it over are still told.
  v_wo := gen_random_uuid();
  PERFORM public.rpc_create_work_order(gen_random_uuid(), v_wo, 'N no trade', '', v_machine, 'corrective', 'medium');
  PERFORM pg_temp.act_as(4);
  PERFORM public.rpc_transfer_order_trade(gen_random_uuid(), v_wo, 'electrical');
  PERFORM pg_temp.ok('giving an order without a trade to one tells that trade', pg_temp.told(v_wo, 'transferred') = ARRAY[3]);
  v_wo := gen_random_uuid();
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_create_work_order(gen_random_uuid(), v_wo, 'N no trade 2', '', v_machine, 'corrective', 'medium');
  PERFORM pg_temp.act_as(2);
  PERFORM public.rpc_start_work_order(gen_random_uuid(), v_wo, (SELECT version FROM public.work_orders WHERE id = v_wo));
  PERFORM public.rpc_complete_work_order(gen_random_uuid(), v_wo, (SELECT version FROM public.work_orders WHERE id = v_wo), NULL, NULL);
  PERFORM pg_temp.ok('and finishing one tells the department', pg_temp.told(v_wo, 'done') = ARRAY[1, 5]);
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_confirm_test_run(gen_random_uuid(), v_wo, (SELECT version FROM public.work_orders WHERE id = v_wo), 'not_fixed', 'back');
  PERFORM pg_temp.ok('and coming back without a trade tells both trades', pg_temp.told(v_wo, 'came_back') = ARRAY[2, 3]);

  v_wo := gen_random_uuid();
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_create_work_order(gen_random_uuid(), v_wo, 'N no trade 3', '', v_machine, 'corrective', 'medium');
  PERFORM pg_temp.ok('a new order without a trade is told to both trades', pg_temp.told(v_wo, 'new_order') = ARRAY[2, 3]);

  -- A supervisor with no speciality leads both trades.
  UPDATE public.user_profiles SET specialty = NULL WHERE id = 'c0000000-0000-0000-0000-000000000002';
  PERFORM pg_temp.act_as(1);
  v_wo := gen_random_uuid();
  PERFORM public.rpc_create_work_order(gen_random_uuid(), v_wo, 'N blank', '', v_machine, 'breakdown', 'high',
                                       p_breakdown_type => 'electrical');
  PERFORM pg_temp.ok('a supervisor with no speciality hears of both trades', pg_temp.told(v_wo, 'new_order') = ARRAY[2, 3]);
  UPDATE public.user_profiles SET specialty = 'mechanical' WHERE id = 'c0000000-0000-0000-0000-000000000002';

  -- Nobody in the trade: the engineers are told.
  UPDATE public.user_profiles SET is_active = false WHERE role = 'MAINTENANCE_SUPERVISOR' AND specialty = 'mechanical';
  v_wo := gen_random_uuid();
  PERFORM public.rpc_create_work_order(gen_random_uuid(), v_wo, 'N nobody', '', v_machine, 'breakdown', 'high',
                                       p_breakdown_type => 'mechanical');
  PERFORM pg_temp.ok('with nobody in the trade the engineers are told', pg_temp.told(v_wo, 'new_order') = ARRAY[4]);

  UPDATE public.user_profiles SET must_change_password = true WHERE id = 'c0000000-0000-0000-0000-000000000003';
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.act_as(3);
  PERFORM pg_temp.ok('nothing is read before the first password is changed',
    (SELECT count(*) FROM public.notifications) = 0);
  RESET ROLE;
  UPDATE public.user_profiles SET must_change_password = false WHERE id = 'c0000000-0000-0000-0000-000000000003';

  -- Each sees their own only, and marks their own only.
  SELECT count(*) INTO v_count FROM public.notifications WHERE user_id = 'c0000000-0000-0000-0000-000000000003';
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.act_as(3);
  PERFORM pg_temp.ok('a person reads their own notifications only',
    (SELECT count(*) FROM public.notifications) = v_count AND v_count > 2);
  PERFORM pg_temp.ok('and marks only their own as read', public.rpc_mark_notifications_read() = v_count);
  RESET ROLE;
  PERFORM pg_temp.ok('the others stay unread',
    EXISTS (SELECT 1 FROM public.notifications WHERE user_id <> 'c0000000-0000-0000-0000-000000000003' AND read_at IS NULL));
  BEGIN
    SET LOCAL ROLE authenticated;
    INSERT INTO public.notifications (user_id, kind, work_order_id, title)
    VALUES ('c0000000-0000-0000-0000-000000000001', 'done', v_wo, 'fake');
    RAISE EXCEPTION 'FAIL: a client wrote a notification';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'ok: a client cannot write notifications';
  END;
  RESET ROLE;
END $$;
ROLLBACK;
