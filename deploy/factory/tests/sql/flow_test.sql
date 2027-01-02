-- Flows: today's paths, what is refused in a drawing, trial, confirm, going back, answers, late answers,
-- flows beside a report, internal stops, and that a broken drawing never stops a report.
-- Run on a THROWAWAY database that has the migrations and the seed; everything is rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/flow_test.sql
BEGIN;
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

CREATE TEMP TABLE kept (k text PRIMARY KEY, v text);

-- ---------------------------------------------------------------- today's path
DO $$
DECLARE
  v_machine text := (SELECT min(id) FROM public.machines WHERE department = 'drawing');
  m uuid := (SELECT id FROM public.flows WHERE key = 'maintenance');
  s uuid := (SELECT id FROM public.flows WHERE key = 'internal_stop');
  g jsonb := (SELECT draft FROM public.flows WHERE key = 'maintenance');
  w uuid;
BEGIN
  INSERT INTO kept VALUES ('machine', v_machine), ('m', m::text), ('s', s::text), ('g', g::text);
  PERFORM pg_temp.ok('today''s two paths are drawn and sound', pg_temp.stops(true, 'order', g) = 0 AND private.flow_problems('order', true, g) = '[]'
    AND private.flow_problems('internal_stop', true, (SELECT draft FROM public.flows WHERE id = s)) = '[]');
  w := pg_temp.report(1, v_machine);
  PERFORM pg_temp.ok('a new report tells the mechanical supervisors only', pg_temp.told(w, 'new_order') = ARRAY[pg_temp.u(2), pg_temp.u(7)]);
  PERFORM pg_temp.ok('start', pg_temp.go(2, 'start', w) = 'accepted');
  PERFORM pg_temp.ok('complete', pg_temp.go(2, 'complete', w) = 'accepted');
  PERFORM pg_temp.ok('production is told it is done', pg_temp.u(1) = ANY (pg_temp.told(w, 'done')));
  PERFORM pg_temp.ok('close', pg_temp.go(4, 'close', w) = 'accepted');
  PERFORM pg_temp.ok('its flow ended well', (SELECT status || result FROM public.flow_runs WHERE subject_id = w) = 'donenone');
END $$;

-- ---------------------------------------------------------------- what is refused in a drawing
DO $$
DECLARE
  g jsonb := (SELECT v::jsonb FROM kept WHERE k = 'g');
  a jsonb := '{"id":"ok1","kind":"approval","who":[{"who":"roles","roles":["PLANT_MANAGER"]}],"need":"any","text":{"ar":"","en":""},"note_required":false,"hours":null,"late":"remind","late_to":[],"next":{"yes":"inProgress","no":null}}';
  stop jsonb := '{"start":{"event":"stop_new"},"first":"e","nodes":[{"id":"e","kind":"end","result":"none","next":{}}]}';
BEGIN
  PERFORM pg_temp.ok('an approval before the repair is fine', pg_temp.stops(true, 'order', pg_temp.patch(pg_temp.plus(g, a), 'tell', '{"next":{"done":"ok1"}}')) = 0);
  PERFORM pg_temp.ok('nobody to approve', pg_temp.stops(true, 'order', pg_temp.patch(pg_temp.plus(g, a || '{"who":[]}'), 'tell', '{"next":{"done":"ok1"}}')) = 1);
  PERFORM pg_temp.ok('an unknown role', pg_temp.stops(true, 'order', pg_temp.patch(pg_temp.plus(g, a || '{"who":[{"who":"roles","roles":["NOBODY"]}]}'), 'tell', '{"next":{"done":"ok1"}}')) = 1);
  PERFORM pg_temp.ok('a stage missing', pg_temp.stops(true, 'order', jsonb_set(pg_temp.patch(g, 'inProgress', '{"next":{"done":"told"}}'), '{nodes}', (SELECT jsonb_agg(n) FROM jsonb_array_elements(pg_temp.patch(g, 'inProgress', '{"next":{"done":"told"}}') -> 'nodes') n WHERE n ->> 'id' <> 'completed'))) >= 1);
  PERFORM pg_temp.ok('a way past the repair', pg_temp.stops(true, 'order', pg_temp.patch(g, 'tell', '{"next":{"done":"completed"}}')) >= 1);
  PERFORM pg_temp.ok('a way to the end before it is closed', pg_temp.stops(true, 'order', pg_temp.patch(g, 'tell', '{"next":{"done":"end"}}')) >= 1);
  PERFORM pg_temp.ok('back with no refusal', pg_temp.stops(true, 'order', pg_temp.patch(g, 'completed', '{"next":{"done":"inProgress"}}')) >= 1);
  PERFORM pg_temp.ok('an arrow to nowhere', pg_temp.stops(true, 'order', pg_temp.patch(g, 'completed', '{"next":{"done":"gone"}}')) >= 1);
  PERFORM pg_temp.ok('nobody told of a new report is a warning only', (SELECT count(*) FILTER (WHERE NOT (x ->> 'stops')::boolean) >= 1 AND count(*) FILTER (WHERE (x ->> 'stops')::boolean) = 0
    FROM jsonb_array_elements(private.flow_problems('order', true, jsonb_set(g, '{first}', '"inProgress"'))) x));
  PERFORM pg_temp.ok('a refusal to an end before the repair is fine', pg_temp.stops(true, 'order',
    pg_temp.patch(pg_temp.plus(pg_temp.plus(g, a || '{"next":{"yes":"inProgress","no":"bad"}}'), '{"id":"bad","kind":"end","result":"refused","next":{}}'), 'tell', '{"next":{"done":"ok1"}}')) = 0);
  PERFORM pg_temp.ok('a circle with nobody in it', pg_temp.stops(false, 'order', '{"start":{"event":"order_new"},"first":"a","nodes":[
    {"id":"a","kind":"action","act":{"do":"priority","value":"high"},"next":{"done":"b"}},{"id":"b","kind":"action","act":{"do":"priority","value":"low"},"next":{"done":"a"}},{"id":"e","kind":"end","result":"none","next":{}}]}') = 2);
  PERFORM pg_temp.ok('a stage in another flow', pg_temp.stops(true, 'internal_stop', jsonb_set(pg_temp.plus(stop, '{"id":"s","kind":"stage","stage":"completed","next":{"done":"e"}}'), '{first}', '"s"')) = 1);
  PERFORM pg_temp.ok('a question this subject has no answer for', pg_temp.stops(true, 'internal_stop', jsonb_set(pg_temp.plus(stop, '{"id":"c","kind":"condition","test":{"field":"trade","op":"in","value":["mechanical"]},"next":{"yes":"e","no":"e"}}'), '{first}', '"c"')) = 1);
  PERFORM pg_temp.ok('not a drawing', pg_temp.stops(true, 'order', '{"nodes":"x"}') = 1 AND pg_temp.stops(true, 'order', '{"start":{},"nodes":[{"id":"../x","kind":"end"}]}') = 1);
END $$;

-- ---------------------------------------------------------------- who may
DO $$
DECLARE m uuid := (SELECT v::uuid FROM kept WHERE k = 'm');
BEGIN
  FOR i IN 1..4 LOOP
    PERFORM pg_temp.act_as(i);
    PERFORM pg_temp.ok('only the admin reads and changes flows (' || i || ')', pg_temp.refusal('SELECT public.rpc_flows()') LIKE 'FORBIDDEN%'
      AND pg_temp.refusal(format('SELECT public.rpc_flow_trial(%L)', m)) LIKE 'FORBIDDEN%' AND pg_temp.refusal(format('SELECT public.rpc_flow_confirm(%L, 1)', m)) LIKE 'FORBIDDEN%'
      AND pg_temp.refusal(format('SELECT public.rpc_flow_restore(%L, 1)', m)) LIKE 'FORBIDDEN%' AND pg_temp.refusal('SELECT public.rpc_flow_trial_clear()') LIKE 'FORBIDDEN%'
      AND pg_temp.refusal(format('SELECT public.rpc_flow_save(%L, ''xx'', '''', ''{}'', now())', m)) LIKE 'FORBIDDEN%');
  END LOOP;
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('the old switches are locked', pg_temp.refusal($q$UPDATE public.app_settings SET value = '{"test_run":"required"}' WHERE key = 'order_flow'$q$) LIKE '%set_in_flow%'
    AND pg_temp.refusal($q$UPDATE public.app_settings SET value = '{"critical":1,"high":1,"medium":1,"low":1}' WHERE key = 'due_hours'$q$) LIKE '%set_in_flow%');
  PERFORM pg_temp.refusal($q$UPDATE public.app_settings SET value = (value::jsonb || '{"technician_assign":"on"}')::text WHERE key = 'features'$q$);
  PERFORM pg_temp.ok('and technician_assign does not change beside the flow', (SELECT value::jsonb ->> 'technician_assign' FROM public.app_settings WHERE key = 'features') = 'off');
END $$;

-- ---------------------------------------------------------------- trial
DO $$
DECLARE
  m uuid := (SELECT v::uuid FROM kept WHERE k = 'm');
  g jsonb := (SELECT v::jsonb FROM kept WHERE k = 'g');
  v_real text := (SELECT v FROM kept WHERE k = 'machine');
  t jsonb;
  w uuid;
  old uuid;
  x uuid;
BEGIN
  old := pg_temp.report(1, v_real);
  INSERT INTO kept VALUES ('old', old::text);
  -- The manager and the mechanical supervisors both agree before the repair; refused = closed. Production's supervisor accepts the repair; refused = back.
  t := pg_temp.plus(pg_temp.plus(pg_temp.plus(g,
      '{"id":"both","kind":"approval","who":[{"who":"roles","roles":["PLANT_MANAGER"]},{"who":"trade_supervisors"}],"need":"all","text":{"ar":"راجعوا {title}","en":""},"note_required":false,"hours":2,"late":"escalate","late_to":[{"who":"roles","roles":["MAINTENANCE_ENGINEER"]}],"next":{"yes":"inProgress","no":"bad"}}'),
      '{"id":"bad","kind":"end","result":"refused","next":{}}'),
      '{"id":"accept","kind":"approval","who":[{"who":"department_supervisors"}],"need":"any","text":{"ar":"","en":""},"note_required":false,"hours":null,"late":"remind","late_to":[],"next":{"yes":"verifiedClosed","no":"inProgress"}}');
  t := pg_temp.patch(t, 'tell', '{"next":{"done":"both"}}');
  t := jsonb_set(t, '{nodes}', (SELECT jsonb_agg(CASE WHEN n ->> 'id' NOT IN ('inProgress') AND n -> 'next' ->> 'done' = 'verifiedClosed' THEN jsonb_set(n, '{next,done}', '"accept"') ELSE n END) FROM jsonb_array_elements(t -> 'nodes') n));
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.save(m, t);
  PERFORM pg_temp.ok('saving changes nothing that runs', (SELECT trial_version IS NULL AND live_version = 1 FROM public.flows WHERE id = m));
  PERFORM pg_temp.ok('an older window does not write over it', pg_temp.refusal(format('SELECT public.rpc_flow_save(%L, ''xx'', '''', %L, now() - interval ''1 hour'')', m, t)) LIKE 'CONFLICT%');
  PERFORM pg_temp.ok('no trial without a trial machine', pg_temp.refusal(format('SELECT public.rpc_flow_trial(%L)', m)) LIKE '%trial_machine%');
  PERFORM public.rpc_flow_trial_setup('drawing', ARRAY[pg_temp.u(1), pg_temp.u(2), pg_temp.u(6)]);
  PERFORM public.rpc_flow_trial(m);
  PERFORM pg_temp.ok('on trial, not confirmed', (SELECT trial_version = 2 AND live_version = 1 FROM public.flows WHERE id = m));
  PERFORM pg_temp.ok('the same drawing is not put on trial twice', pg_temp.refusal(format('SELECT public.rpc_flow_trial(%L)', m)) LIKE '%flow_same%');

  PERFORM pg_temp.act_as(7);
  SET LOCAL ROLE authenticated;
  PERFORM pg_temp.ok('the trial machine is not there for anyone else', NOT EXISTS (SELECT 1 FROM public.machines WHERE is_trial) AND EXISTS (SELECT 1 FROM public.machines));
  PERFORM pg_temp.act_as(2);
  PERFORM pg_temp.ok('a tester sees it', EXISTS (SELECT 1 FROM public.machines WHERE is_trial));
  RESET ROLE;

  -- A real report meanwhile.
  w := pg_temp.report(1, v_real);
  PERFORM pg_temp.ok('real reports go on as they were', pg_temp.go(2, 'start', w) = 'accepted');

  w := pg_temp.report(1, 'TRIAL-01');
  PERFORM pg_temp.ok('a trial report tells testers only', pg_temp.told(w, 'new_order') = ARRAY[pg_temp.u(2)] AND pg_temp.told(w, 'flow_task') = ARRAY[pg_temp.u(2), pg_temp.u(6)]);
  PERFORM pg_temp.ok('and says so', (SELECT bool_and(title LIKE 'تجربة%') FROM public.notifications WHERE work_order_id = w));
  PERFORM pg_temp.ok('and nothing by WhatsApp', NOT EXISTS (SELECT 1 FROM public.notifications WHERE work_order_id = w AND whatsapp));
  PERFORM pg_temp.ok('it does not start before they agree', pg_temp.go(2, 'start', w) LIKE 'FLOW_APPROVAL_REQUIRED%');
  x := pg_temp.task(w);
  PERFORM pg_temp.act_as(1);
  PERFORM pg_temp.ok('not everybody answers', pg_temp.refusal(format('SELECT public.rpc_flow_answer(%L, ''yes'')', x)) LIKE 'FORBIDDEN%');
  PERFORM pg_temp.act_as(2);
  PERFORM public.rpc_flow_answer(x, 'yes');
  PERFORM pg_temp.ok('one yes of two is not enough', pg_temp.go(2, 'start', w) LIKE 'FLOW_APPROVAL_REQUIRED%');
  PERFORM pg_temp.act_as(6);
  PERFORM pg_temp.ok('it waits in the manager''s list', jsonb_array_length(public.rpc_my_flow_tasks()) = 1 AND public.rpc_my_flow_tasks() -> 0 ->> 'text_ar' = 'راجعوا T fault');
  PERFORM public.rpc_flow_answer(x, 'yes');
  PERFORM pg_temp.ok('and then it starts', pg_temp.go(2, 'start', w) = 'accepted');
  PERFORM pg_temp.ok('repaired', pg_temp.go(2, 'complete', w) = 'accepted');
  PERFORM pg_temp.ok('closing waits for production', pg_temp.go(6, 'close', w) LIKE 'FLOW_APPROVAL_REQUIRED%');
  PERFORM pg_temp.act_as(1);
  PERFORM pg_temp.ok('a refusal says why', pg_temp.refusal(format('SELECT public.rpc_flow_answer(%L, ''no'')', pg_temp.task(w))) LIKE '%note_required%');
  PERFORM public.rpc_flow_answer(pg_temp.task(w), 'no', 'still leaking');
  PERFORM pg_temp.ok('refused: back in work, with the reason', pg_temp.status(w) = 'inProgress' AND (SELECT review_note FROM public.work_orders WHERE id = w) = 'still leaking');
  PERFORM pg_temp.ok('repaired again', pg_temp.go(2, 'complete', w) = 'accepted');
  PERFORM pg_temp.ok('asked again', pg_temp.task(w) IS NOT NULL AND pg_temp.go(6, 'close', w) LIKE 'FLOW_APPROVAL_REQUIRED%');
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_approve_order_step(w, (SELECT step_id FROM public.rpc_order_approvals(w) WHERE can_approve), '');
  PERFORM pg_temp.ok('approved the way the older phone app does it, and closed', pg_temp.go(6, 'close', w) = 'accepted');
  PERFORM pg_temp.ok('and its flow ended', (SELECT result FROM public.flow_runs WHERE subject_id = w AND main) = 'none');

  w := pg_temp.report(1, 'TRIAL-01');
  PERFORM pg_temp.act_as(6);
  PERFORM public.rpc_flow_answer(pg_temp.task(w), 'no', 'not a fault');
  PERFORM pg_temp.ok('refused before the repair: closed', pg_temp.status(w) = 'verifiedClosed' AND (SELECT result FROM public.flow_runs WHERE subject_id = w AND main) = 'refused');

  -- Late.
  w := pg_temp.report(1, 'TRIAL-01');
  UPDATE public.flow_tasks SET due_at = now() - interval '1 minute' WHERE id = pg_temp.task(w);
  PERFORM private.flow_tick();
  PERFORM pg_temp.ok('late: it is marked once', (SELECT late FROM public.flow_tasks WHERE id = pg_temp.task(w)));
  PERFORM pg_temp.act_as(5);
  PERFORM public.rpc_flow_answer(pg_temp.task(w), 'yes');
  PERFORM pg_temp.ok('the admin''s yes is enough', pg_temp.go(2, 'start', w) = 'accepted');

  -- In no report.
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('the trial machine is in no report', position('TRIAL-01' IN coalesce(public.rpc_breakdown_report(current_date - 1, current_date + 1)::text, '')) = 0);
END $$;

-- ---------------------------------------------------------------- confirm, and back
DO $$
DECLARE
  m uuid := (SELECT v::uuid FROM kept WHERE k = 'm');
  old uuid := (SELECT v::uuid FROM kept WHERE k = 'old');
  v_real text := (SELECT v FROM kept WHERE k = 'machine');
  g jsonb;
  w uuid;
BEGIN
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('another version than the one on the button', pg_temp.refusal(format('SELECT public.rpc_flow_confirm(%L, 1)', m)) LIKE 'CONFLICT%');
  PERFORM pg_temp.confirm(m);
  PERFORM pg_temp.ok('confirmed', (SELECT live_version = 2 AND trial_version IS NULL FROM public.flows WHERE id = m));
  PERFORM pg_temp.ok('an open report finishes the way it started', pg_temp.go(2, 'start', old) = 'accepted');
  w := pg_temp.report(1, v_real);
  PERFORM pg_temp.ok('a new one follows the new flow', pg_temp.go(2, 'start', w) LIKE 'FLOW_APPROVAL_REQUIRED%');
  PERFORM pg_temp.ok('and everybody it is for hears of it', pg_temp.told(w, 'new_order') = ARRAY[pg_temp.u(2), pg_temp.u(7)]);

  -- The rules of the stages reach the apps.
  PERFORM pg_temp.act_as(5);
  g := (SELECT draft FROM public.flows WHERE id = m);
  g := pg_temp.patch(g, 'completed', '{"rules":{"require_root_cause":true}}');
  g := jsonb_set(g, '{start,due,high}', '5');
  PERFORM pg_temp.save(m, g);
  PERFORM public.rpc_flow_trial(m);
  PERFORM pg_temp.ok('not before it is confirmed', (SELECT (value::jsonb ->> 'require_root_cause')::boolean FROM public.app_settings WHERE key = 'order_flow') = false);
  PERFORM pg_temp.confirm(m);
  PERFORM pg_temp.ok('and after', (SELECT (value::jsonb ->> 'require_root_cause')::boolean FROM public.app_settings WHERE key = 'order_flow') AND (SELECT (value::jsonb ->> 'high')::int FROM public.app_settings WHERE key = 'due_hours') = 5);
  w := pg_temp.report(1, v_real);
  PERFORM pg_temp.ok('the time allowed is the drawing''s', (SELECT due_at - created_at FROM public.work_orders WHERE id = w) = interval '5 hours');
  PERFORM pg_temp.act_as(5);
  PERFORM public.rpc_flow_restore(m, 1);
  PERFORM pg_temp.ok('back to the first one', (SELECT (value::jsonb ->> 'require_root_cause')::boolean FROM public.app_settings WHERE key = 'order_flow') = false);
  w := pg_temp.report(1, v_real);
  PERFORM pg_temp.ok('and reports follow it', pg_temp.go(2, 'start', w) = 'accepted');
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('every step is in the log', (SELECT count(*) FROM public.admin_audit_log WHERE action IN ('flow.save', 'flow.trial', 'flow.confirm', 'flow.restore', 'flow.trial_setup')) >= 7);
  PERFORM pg_temp.ok('the built-in flow is not deleted or switched off', pg_temp.refusal(format('SELECT public.rpc_flow_delete(%L)', m)) LIKE '%flow_built_in%' AND pg_temp.refusal(format('SELECT public.rpc_flow_switch(%L, false)', m)) LIKE '%flow_built_in%');
END $$;

-- ---------------------------------------------------------------- a flow beside it, and internal stops
DO $$
DECLARE
  v_real text := (SELECT v FROM kept WHERE k = 'machine');
  s uuid := (SELECT v::uuid FROM kept WHERE k = 's');
  f uuid;
  w uuid;
  x uuid;
  r jsonb;
BEGIN
  PERFORM pg_temp.act_as(5);
  f := public.rpc_flow_create('بلاغ محدش بدأه', 'Nobody started it', 'order', '{"start":{"event":"order_waiting","hours":2,"departments":[],"title":{"ar":"","en":""},"x":0,"y":0},"first":"c","nodes":[
    {"id":"c","kind":"condition","x":0,"y":0,"title":{"ar":"","en":""},"test":{"field":"priority","op":"in","value":["critical","high"]},"next":{"yes":"n","no":"e"}},
    {"id":"n","kind":"action","x":0,"y":0,"title":{"ar":"","en":""},"act":{"do":"notify","to":[{"who":"roles","roles":["PLANT_MANAGER"]}],"msg":"text","text":{"ar":"{machine} واقفة ومحدش بدأ","en":""},"whatsapp":false},"next":{"done":"w"}},
    {"id":"w","kind":"wait","x":0,"y":0,"title":{"ar":"","en":""},"hours":1,"next":{"done":"p"}},
    {"id":"p","kind":"action","x":0,"y":0,"title":{"ar":"","en":""},"act":{"do":"priority","value":"critical"},"next":{"done":"e"}},
    {"id":"e","kind":"end","x":0,"y":0,"title":{"ar":"","en":""},"result":"none","next":{}}]}');
  r := public.rpc_flow_rehearse((SELECT draft FROM public.flows WHERE id = f), '{"priority":"high","department":"drawing"}', '[]');
  PERFORM pg_temp.ok('a dry run on paper', r ->> 'ended' = 'none' AND jsonb_array_length(r -> 'steps') = 5 AND (r -> 'steps' -> 1 -> 'people') ? 'T manager');
  PERFORM public.rpc_flow_trial(f);
  PERFORM pg_temp.confirm(f);
  w := pg_temp.report(1, v_real);
  UPDATE public.flow_versions SET confirmed_at = now() - interval '5 hours', created_at = now() - interval '5 hours' WHERE flow_id = f;
  UPDATE public.work_orders SET created_at = now() - interval '3 hours', down_since = NULL WHERE id = w;
  PERFORM private.flow_tick();
  PERFORM private.flow_tick();
  PERFORM pg_temp.ok('nobody started it: the manager is told, once', (SELECT count(*) FROM public.notifications WHERE work_order_id = w AND kind = 'flow' AND user_id = pg_temp.u(6)) = 1
    AND (SELECT body FROM public.notifications WHERE work_order_id = w AND kind = 'flow' AND user_id = pg_temp.u(6)) LIKE '%واقفة ومحدش بدأ');
  PERFORM pg_temp.ok('and it holds nothing up', pg_temp.go(2, 'start', w) = 'accepted');
  UPDATE public.flow_runs SET wait_until = now() - interval '1 minute' WHERE flow_id = f AND subject_id = w;
  PERFORM private.flow_tick();
  PERFORM pg_temp.ok('after the wait it goes on', (SELECT priority FROM public.work_orders WHERE id = w) = 'critical' AND (SELECT status FROM public.flow_runs WHERE flow_id = f AND subject_id = w) = 'done');
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('one that has run is switched off, not deleted', pg_temp.refusal(format('SELECT public.rpc_flow_delete(%L)', f)) LIKE '%flow_used%');
  PERFORM public.rpc_flow_switch(f, false);

  PERFORM pg_temp.save(s, '{"start":{"event":"stop_new","departments":[],"title":{"ar":"","en":""},"x":0,"y":0},"first":"c","nodes":[
    {"id":"c","kind":"condition","x":0,"y":0,"title":{"ar":"","en":""},"test":{"field":"minutes","op":">=","value":60},"next":{"yes":"a","no":"e"}},
    {"id":"a","kind":"approval","x":0,"y":0,"title":{"ar":"اعتماد التوقف","en":""},"who":[{"who":"roles","roles":["PLANT_MANAGER"]}],"need":"any","text":{"ar":"{reason} {minutes} دقيقة","en":""},"note_required":false,"hours":1,"late":"yes","late_to":[],"next":{"yes":"e","no":"x"}},
    {"id":"e","kind":"end","x":0,"y":0,"title":{"ar":"","en":""},"result":"ok","next":{}},{"id":"x","kind":"end","x":0,"y":0,"title":{"ar":"","en":""},"result":"refused","next":{}}]}');
  PERFORM public.rpc_flow_trial(s);
  PERFORM pg_temp.confirm(s);
  PERFORM pg_temp.act_as(1);
  x := public.rpc_log_internal_stop(gen_random_uuid(), v_real, now() - interval '40 minutes', now() - interval '20 minutes', 'internal', 'cleaning');
  PERFORM pg_temp.ok('a short stop passes', (SELECT result FROM public.flow_runs WHERE subject_id = x) = 'ok');
  x := public.rpc_log_internal_stop(gen_random_uuid(), v_real, now() - interval '5 hours', now() - interval '3 hours', 'internal', 'no material');
  PERFORM pg_temp.act_as(6);
  PERFORM pg_temp.ok('a long one is the manager''s', (SELECT t ->> 'text_ar' FROM jsonb_array_elements(public.rpc_my_flow_tasks()) t WHERE t ->> 'subject_id' = x::text) = 'no material 120 دقيقة');
  UPDATE public.flow_tasks SET due_at = now() - interval '1 minute' WHERE id = pg_temp.task(x);
  PERFORM private.flow_tick();
  PERFORM pg_temp.ok('and passes by itself when the time is up', (SELECT result FROM public.flow_runs WHERE subject_id = x) = 'ok');
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('the admin follows the reports of a flow', jsonb_array_length(public.rpc_flow_runs(s, false)) = 2
    AND jsonb_array_length(public.rpc_flow_run((SELECT id FROM public.flow_runs WHERE subject_id = x)) -> 'log') >= 4 AND jsonb_array_length(public.rpc_flows()) = 3
    AND jsonb_array_length(public.rpc_flow(s) -> 'versions') = 2);
  PERFORM pg_temp.ok('the trial reports are cleared', public.rpc_flow_trial_clear() = 3);
  PERFORM pg_temp.ok('with their runs', NOT EXISTS (SELECT 1 FROM public.flow_runs WHERE is_trial));
END $$;

-- ---------------------------------------------------------------- a broken drawing never stops a report
DO $$
DECLARE
  v_real text := (SELECT v FROM kept WHERE k = 'machine');
  m uuid := (SELECT v::uuid FROM kept WHERE k = 'm');
  w uuid;
BEGIN
  UPDATE public.flow_versions SET graph = '{"start":{},"first":"a","nodes":[{"id":"a","kind":"approval","who":"broken","hours":"x","next":{}}]}' WHERE flow_id = m AND number = 1;
  w := pg_temp.report(1, v_real);
  PERFORM pg_temp.ok('the report is made, and the supervisors are told', pg_temp.told(w, 'new_order') = ARRAY[pg_temp.u(2), pg_temp.u(7)]);
  PERFORM pg_temp.ok('and repaired and closed', pg_temp.go(2, 'start', w) = 'accepted' AND pg_temp.go(2, 'complete', w) = 'accepted' AND pg_temp.go(4, 'close', w) = 'accepted');
END $$;
ROLLBACK;
