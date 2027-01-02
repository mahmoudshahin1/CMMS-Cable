-- People and helpers for the flow tests; included inside their transaction.
INSERT INTO auth.users (id, email) SELECT ('a0000000-0000-0000-0000-00000000000' || i)::uuid, 't' || i || '@test.local' FROM generate_series(1, 7) i;
INSERT INTO public.user_profiles (id, full_name, role, department, specialty) VALUES
  ('a0000000-0000-0000-0000-000000000001', 'T production', 'PRODUCTION_SUPERVISOR', 'drawing', NULL),
  ('a0000000-0000-0000-0000-000000000002', 'T mechanical', 'MAINTENANCE_SUPERVISOR', NULL, 'mechanical'),
  ('a0000000-0000-0000-0000-000000000003', 'T electrical', 'MAINTENANCE_SUPERVISOR', NULL, 'electrical'),
  ('a0000000-0000-0000-0000-000000000004', 'T engineer', 'MAINTENANCE_ENGINEER', NULL, NULL),
  ('a0000000-0000-0000-0000-000000000005', 'T admin', 'ADMIN', NULL, NULL),
  ('a0000000-0000-0000-0000-000000000006', 'T manager', 'PLANT_MANAGER', NULL, NULL),
  ('a0000000-0000-0000-0000-000000000007', 'T mechanical 2', 'MAINTENANCE_SUPERVISOR', NULL, 'mechanical')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, department = EXCLUDED.department, specialty = EXCLUDED.specialty, full_name = EXCLUDED.full_name;

CREATE FUNCTION pg_temp.act_as(p_user int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p_user), true)
$$;
CREATE FUNCTION pg_temp.u(p_user int) RETURNS uuid LANGUAGE sql AS $$ SELECT ('a0000000-0000-0000-0000-00000000000' || p_user)::uuid $$;
CREATE FUNCTION pg_temp.ok(p_what text, p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %', p_what; END IF;
  RAISE NOTICE 'ok: %', p_what;
END $$;
CREATE FUNCTION pg_temp.refusal(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'accepted';
EXCEPTION WHEN others THEN RETURN SQLERRM;
END $$;
CREATE FUNCTION pg_temp.report(p_user int, p_machine text, p_priority text DEFAULT 'high', p_trade text DEFAULT 'mechanical') RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v uuid := gen_random_uuid();
BEGIN
  PERFORM pg_temp.act_as(p_user);
  PERFORM public.rpc_create_work_order(gen_random_uuid(), v, 'T fault', '', p_machine, 'breakdown', p_priority, p_breakdown_type => p_trade);
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.go(p_user int, p_what text, p_wo uuid) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v int := (SELECT version FROM public.work_orders WHERE id = p_wo);
BEGIN
  PERFORM pg_temp.act_as(p_user);
  RETURN pg_temp.refusal(CASE p_what WHEN 'start' THEN format('SELECT public.rpc_start_work_order(gen_random_uuid(), %L, %s)', p_wo, v)
    WHEN 'complete' THEN format('SELECT public.rpc_complete_work_order(gen_random_uuid(), %L, %s, NULL, NULL)', p_wo, v)
    WHEN 'close' THEN format('SELECT public.rpc_close_work_order(gen_random_uuid(), %L, %s)', p_wo, v) END);
END $$;
CREATE FUNCTION pg_temp.status(p_wo uuid) RETURNS text LANGUAGE sql AS $$ SELECT status FROM public.work_orders WHERE id = p_wo $$;
CREATE FUNCTION pg_temp.task(p_subject uuid) RETURNS uuid LANGUAGE sql AS $$
  SELECT t.id FROM public.flow_tasks t JOIN public.flow_runs r ON r.id = t.run_id WHERE r.subject_id = p_subject AND t.status = 'waiting' ORDER BY t.created_at DESC LIMIT 1
$$;
CREATE FUNCTION pg_temp.told(p_wo uuid, p_kind text) RETURNS uuid[] LANGUAGE sql AS $$
  SELECT coalesce(array_agg(DISTINCT user_id ORDER BY user_id), '{}') FROM public.notifications n LEFT JOIN public.flow_runs r ON r.id = n.flow_run_id
  WHERE (n.work_order_id = p_wo OR r.subject_id = p_wo) AND n.kind = p_kind AND n.user_id::text LIKE 'a0000000-%'
$$;
CREATE FUNCTION pg_temp.stops(p_main boolean, p_subject text, g jsonb) RETURNS int LANGUAGE sql AS $$
  SELECT count(*)::int FROM jsonb_array_elements(private.flow_problems(p_subject, p_main, g)) x WHERE (x ->> 'stops')::boolean
$$;
-- g with one node changed by a patch, or with a node added.
CREATE FUNCTION pg_temp.patch(g jsonb, p_id text, p jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_set(g, '{nodes}', (SELECT jsonb_agg(CASE WHEN n ->> 'id' = p_id THEN n || p ELSE n END) FROM jsonb_array_elements(g -> 'nodes') n))
$$;
CREATE FUNCTION pg_temp.plus(g jsonb, n jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_set(g, '{nodes}', (g -> 'nodes') || jsonb_build_array('{"x":0,"y":0,"title":{"ar":"","en":""}}'::jsonb || n)) $$;
CREATE FUNCTION pg_temp.save(p_id uuid, g jsonb) RETURNS void LANGUAGE sql AS $$
  SELECT public.rpc_flow_save(id, name_ar, name_en, g, draft_at) FROM public.flows WHERE id = p_id
$$;
CREATE FUNCTION pg_temp.confirm(p_id uuid) RETURNS void LANGUAGE sql AS $$ SELECT public.rpc_flow_confirm(id, trial_version) FROM public.flows WHERE id = p_id $$;
