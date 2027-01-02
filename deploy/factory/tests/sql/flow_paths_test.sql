-- Flows: the corners. Events on a fresh connection, answers after a stage that may be skipped, questions that
-- come up later, circles, two factories, people who are gone, late "everyone", and the lock-step with the repair.
-- Run on a THROWAWAY database that has the migrations and the seed; everything is rolled back.
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/flow_paths_test.sql
BEGIN;
\ir inc/flow_people.sql
CREATE TEMP TABLE kept (k text PRIMARY KEY, v text);
INSERT INTO kept SELECT 'machine', min(id) FROM public.machines WHERE department = 'drawing';
INSERT INTO kept SELECT 'm', id::text FROM public.flows WHERE key = 'maintenance';
INSERT INTO kept SELECT 'g', draft::text FROM public.flows WHERE key = 'maintenance';
CREATE FUNCTION pg_temp.machine() RETURNS text LANGUAGE sql AS $$ SELECT v FROM kept WHERE k = 'machine' $$;
CREATE FUNCTION pg_temp.question(p_id text, p_next jsonb, p_more jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('id', p_id, 'kind', 'approval', 'title', jsonb_build_object('ar', p_id, 'en', ''), 'who', '[{"who":"roles","roles":["PLANT_MANAGER"]}]'::jsonb, 'need', 'any', 'text', '{"ar":"","en":""}'::jsonb,
    'note_required', false, 'hours', NULL, 'late', 'remind', 'late_to', '[]'::jsonb, 'next', p_next) || p_more
$$;
CREATE FUNCTION pg_temp.tell(p_id text, p_who jsonb, p_next text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('id', p_id, 'kind', 'action', 'act', jsonb_build_object('do', 'notify', 'to', jsonb_build_array(p_who), 'msg', 'text', 'text', jsonb_build_object('ar', p_id, 'en', ''), 'whatsapp', false), 'next', jsonb_build_object('done', p_next))
$$;
CREATE FUNCTION pg_temp.stage(p_stage text, p_next text) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('id', p_stage, 'kind', 'stage', 'stage', p_stage, 'rules', '{}'::jsonb, 'next', jsonb_build_object('done', p_next)) $$;
-- Makes this the confirmed path of fault reports.
CREATE FUNCTION pg_temp.live(g jsonb) RETURNS void LANGUAGE plpgsql AS $$
DECLARE m uuid := (SELECT v::uuid FROM kept WHERE k = 'm');
BEGIN
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('the drawing is sound ' || (SELECT coalesce(string_agg(x ->> 'en', '; '), '') FROM jsonb_array_elements(private.flow_problems('order', true, g)) x WHERE (x ->> 'stops')::boolean), pg_temp.stops(true, 'order', g) = 0);
  PERFORM pg_temp.save(m, g);
  IF NOT EXISTS (SELECT 1 FROM public.machines WHERE is_trial) THEN PERFORM public.rpc_flow_trial_setup('drawing', '{}'); END IF;
  PERFORM public.rpc_flow_trial(m);
  PERFORM pg_temp.confirm(m);
END $$;
CREATE FUNCTION pg_temp.answer(p_user int, p_wo uuid, p_answer text, p_note text DEFAULT '') RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.act_as(p_user);
  RETURN pg_temp.refusal(format('SELECT public.rpc_flow_answer(%L, %L, %L)', pg_temp.task(p_wo), p_answer, p_note));
END $$;
CREATE FUNCTION pg_temp.heard(p_wo uuid, p_body text) RETURNS int LANGUAGE sql AS $$ SELECT count(*)::int FROM public.notifications n LEFT JOIN public.flow_runs r ON r.id = n.flow_run_id WHERE (n.work_order_id = p_wo OR r.subject_id = p_wo) AND n.body LIKE p_body $$;

-- ---------------------------------------------------------------- every event, before anything else on this connection
DO $$
DECLARE
  w uuid;
  e text;
BEGIN
  INSERT INTO public.flows (subject, name_ar, draft, live_version) SELECT 'order', x, jsonb_build_object('start', jsonb_build_object('event', x), 'first', 'e', 'nodes', '[{"id":"e","kind":"end","result":"none","next":{}}]'::jsonb), 1
  FROM unnest(ARRAY['order_new', 'order_started', 'order_hold', 'order_transferred', 'order_done', 'order_closed', 'order_back']) x;
  INSERT INTO public.flow_versions (flow_id, number, graph, confirmed_at) SELECT id, 1, draft, now() FROM public.flows WHERE key IS NULL;
  w := pg_temp.report(1, pg_temp.machine());
  PERFORM pg_temp.act_as(4);
  PERFORM public.rpc_transfer_order_trade(gen_random_uuid(), w, 'electrical', 'x');
  PERFORM public.rpc_transfer_order_trade(gen_random_uuid(), w, 'mechanical', 'x');
  PERFORM pg_temp.go(2, 'start', w);
  UPDATE public.work_orders SET status = 'pendingParts' WHERE id = w;
  UPDATE public.work_orders SET status = 'inProgress' WHERE id = w;
  PERFORM pg_temp.go(2, 'complete', w);
  PERFORM pg_temp.act_as(4);
  PERFORM public.rpc_reject_completion(gen_random_uuid(), w, (SELECT version FROM public.work_orders WHERE id = w), 'no');
  PERFORM pg_temp.go(2, 'complete', w);
  PERFORM pg_temp.go(4, 'close', w);
  FOREACH e IN ARRAY ARRAY['order_new=1', 'order_started=1', 'order_hold=1', 'order_transferred=2', 'order_done=2', 'order_closed=1', 'order_back=1'] LOOP
    PERFORM pg_temp.ok('a flow starts on ' || e, (SELECT count(*) FROM public.flow_runs r JOIN public.flows l ON l.id = r.flow_id WHERE r.subject_id = w AND l.name_ar = split_part(e, '=', 1)) = split_part(e, '=', 2)::int);
  END LOOP;
  DELETE FROM public.flows WHERE key IS NULL;
END $$;

-- ---------------------------------------------------------------- refused, then a task and a condition, and only then back to work
DO $$
DECLARE
  w uuid;
BEGIN
  PERFORM pg_temp.live(jsonb_build_object('start', (SELECT v::jsonb -> 'start' FROM kept WHERE k = 'g'), 'first', 'say', 'nodes', jsonb_build_array(
    pg_temp.tell('say', '{"who":"trade_supervisors"}', 'inProgress'), pg_temp.stage('inProgress', 'completed'), pg_temp.stage('completed', 'accept'),
    pg_temp.question('accept', '{"yes":"verifiedClosed","no":"fix"}'), pg_temp.question('fix', '{"done":"again"}', '{"kind":"task","who":[{"who":"trade_supervisors"}]}'),
    '{"id":"again","kind":"condition","title":{"ar":"","en":""},"test":{"field":"trade","op":"in","value":["mechanical"]},"next":{"yes":"inProgress","no":"inProgress"}}'::jsonb,
    pg_temp.stage('verifiedClosed', 'end'), '{"id":"end","kind":"end","result":"ok","next":{}}'::jsonb)));
  w := pg_temp.report(1, pg_temp.machine());
  PERFORM pg_temp.go(2, 'start', w);
  PERFORM pg_temp.go(2, 'complete', w);
  PERFORM pg_temp.ok('refused', pg_temp.answer(6, w, 'no', 'it leaks') = 'accepted' AND pg_temp.status(w) = 'completed');
  PERFORM pg_temp.ok('back to work once the task is done', pg_temp.answer(2, w, 'done') = 'accepted' AND pg_temp.status(w) = 'inProgress');
  PERFORM pg_temp.go(2, 'complete', w);
  PERFORM pg_temp.ok('asked once more', pg_temp.answer(6, w, 'yes') = 'accepted' AND pg_temp.status(w) = 'completed');
  PERFORM pg_temp.ok('closed', pg_temp.go(4, 'close', w) = 'accepted');
  PERFORM pg_temp.ok('its flow is over', (SELECT status || result FROM public.flow_runs WHERE subject_id = w) = 'doneok');
END $$;

-- ---------------------------------------------------------------- after "assigned", which a repair may skip
DO $$
DECLARE w uuid;
BEGIN
  PERFORM pg_temp.live(jsonb_build_object('start', (SELECT v::jsonb -> 'start' FROM kept WHERE k = 'g'), 'first', 'assigned', 'nodes', jsonb_build_array(
    pg_temp.stage('assigned', 'say'), pg_temp.tell('say', '{"who":"trade_supervisors"}', 'ask'), pg_temp.question('ask', '{"yes":"inProgress","no":"bad"}'), '{"id":"bad","kind":"end","result":"refused","next":{}}'::jsonb,
    pg_temp.stage('inProgress', 'completed'), pg_temp.stage('completed', 'verified'), pg_temp.stage('verified', 'accept'), pg_temp.question('accept', '{"yes":"verifiedClosed","no":"why"}'), pg_temp.tell('why', '{"who":"trade_supervisors"}', 'inProgress'),
    pg_temp.stage('verifiedClosed', 'end'), '{"id":"end","kind":"end","result":"ok","next":{}}'::jsonb)));
  w := pg_temp.report(1, pg_temp.machine());
  PERFORM pg_temp.ok('asked already, and what comes before it is not told yet', pg_temp.told(w, 'flow_task') = ARRAY[pg_temp.u(6)] AND pg_temp.heard(w, 'say') = 0);
  PERFORM pg_temp.ok('refused', pg_temp.answer(6, w, 'no', 'not now') = 'accepted');
  PERFORM pg_temp.ok('the report is closed', pg_temp.status(w) = 'verifiedClosed' AND pg_temp.go(2, 'start', w) <> 'accepted');
  PERFORM pg_temp.ok('and whoever made it is told', pg_temp.heard(w, 'البلاغ اترفض: not now') = 1 AND pg_temp.heard(w, 'say') = 2);

  w := pg_temp.report(1, pg_temp.machine());
  PERFORM pg_temp.answer(6, w, 'yes');
  PERFORM pg_temp.ok('agreed: it starts', pg_temp.go(2, 'start', w) = 'accepted');
  PERFORM pg_temp.go(2, 'complete', w);
  PERFORM pg_temp.ok('a refusal after the skipped test tells the supervisors on the way back', pg_temp.answer(6, w, 'no', 'again') = 'accepted');
  PERFORM pg_temp.ok('they were told', pg_temp.heard(w, 'why') = 2 AND pg_temp.status(w) = 'inProgress');
  PERFORM pg_temp.go(2, 'complete', w);
  PERFORM pg_temp.ok('asked again', pg_temp.go(4, 'close', w) LIKE 'FLOW_APPROVAL_REQUIRED%');
  PERFORM pg_temp.answer(6, w, 'yes');
  PERFORM pg_temp.ok('closed', pg_temp.go(4, 'close', w) = 'accepted');
  PERFORM pg_temp.ok('and its flow with it', (SELECT status || result FROM public.flow_runs WHERE subject_id = w) = 'doneok');
END $$;

-- ---------------------------------------------------------------- a question that comes up while the report waits
DO $$
DECLARE w uuid;
BEGIN
  PERFORM pg_temp.live(jsonb_build_object('start', (SELECT v::jsonb -> 'start' FROM kept WHERE k = 'g'), 'first', 'tell', 'nodes', jsonb_build_array(
    '{"id":"tell","kind":"action","act":{"do":"notify","to":[{"who":"trade_supervisors"}],"msg":"new_order","text":{"ar":"","en":""},"whatsapp":true},"next":{"done":"assigned"}}'::jsonb,
    pg_temp.stage('assigned', 'urgent'), '{"id":"urgent","kind":"condition","test":{"field":"priority","op":"in","value":["critical"]},"next":{"yes":"ask","no":"inProgress"}}'::jsonb, pg_temp.question('ask', '{"yes":"inProgress","no":"again"}'),
    pg_temp.tell('again', '{"who":"requester"}', 'ask'),
    pg_temp.stage('inProgress', 'first'), pg_temp.question('first', '{"yes":"second","no":null}', '{"who":[{"who":"trade_supervisors"}]}'), pg_temp.question('second', '{"yes":"completed","no":"inProgress"}'), pg_temp.stage('completed', 'verifiedClosed'),
    pg_temp.stage('verifiedClosed', 'end'), '{"id":"end","kind":"end","result":"ok","next":{}}'::jsonb)));
  w := pg_temp.report(1, pg_temp.machine(), 'high');
  PERFORM pg_temp.ok('not asked', pg_temp.task(w) IS NULL);
  UPDATE public.work_orders SET priority = 'critical' WHERE id = w;
  PERFORM private.flow_tick();
  PERFORM pg_temp.ok('asked once it became urgent', pg_temp.task(w) IS NOT NULL AND pg_temp.go(2, 'start', w) LIKE 'FLOW_APPROVAL_REQUIRED%');
  UPDATE public.work_orders SET priority = 'low' WHERE id = w;
  PERFORM private.flow_tick();
  PERFORM pg_temp.ok('and taken back when it is not', pg_temp.task(w) IS NULL);
  UPDATE public.work_orders SET priority = 'critical' WHERE id = w;
  PERFORM pg_temp.ok('a question nobody has been asked yet holds nothing', pg_temp.go(2, 'start', w) = 'accepted');

  w := pg_temp.report(1, pg_temp.machine(), 'critical');
  PERFORM pg_temp.answer(6, w, 'no', 'say more');
  PERFORM pg_temp.ok('told once and asked again', pg_temp.heard(w, 'again') = 1);
  PERFORM pg_temp.ok('one question is waiting', (SELECT count(*) FROM public.flow_tasks t JOIN public.flow_runs r ON r.id = t.run_id WHERE r.subject_id = w AND t.status = 'waiting') = 1 AND pg_temp.go(2, 'start', w) LIKE 'FLOW_APPROVAL_REQUIRED%');
  PERFORM pg_temp.answer(6, w, 'no', 'still');
  PERFORM pg_temp.answer(6, w, 'yes');
  PERFORM pg_temp.ok('then yes', pg_temp.go(2, 'start', w) = 'accepted');

  -- The second refuses while the repair is at it: both are asked again, and told.
  PERFORM pg_temp.answer(7, w, 'yes');
  UPDATE public.notifications SET body = '-' WHERE work_order_id = w;
  PERFORM pg_temp.answer(6, w, 'no', 'dirty');
  PERFORM pg_temp.ok('whoever repairs hears why', pg_temp.heard(w, 'اترفض: second: dirty') >= 1);
  PERFORM pg_temp.ok('and the first is asked again', pg_temp.heard(w, 'first%') = 2 AND pg_temp.go(2, 'complete', w) LIKE 'FLOW_APPROVAL_REQUIRED%');

  -- A step that failed on the way is put right.
  w := pg_temp.report(1, pg_temp.machine(), 'low');
  ALTER TABLE public.flow_log ADD CONSTRAINT always_fails CHECK (false) NOT VALID;
  PERFORM pg_temp.go(2, 'start', w);
  ALTER TABLE public.flow_log DROP CONSTRAINT always_fails;
  PERFORM pg_temp.ok('it went on without its flow', pg_temp.status(w) = 'inProgress' AND pg_temp.task(w) IS NULL);
  PERFORM private.flow_tick();
  PERFORM pg_temp.ok('and is back on it a minute later', pg_temp.task(w) IS NOT NULL AND pg_temp.go(2, 'complete', w) LIKE 'FLOW_APPROVAL_REQUIRED%');
END $$;

-- ---------------------------------------------------------------- a technician's question, a way that changes, a priority set on the way
DO $$
DECLARE
  g jsonb := (SELECT v::jsonb FROM kept WHERE k = 'g');
  w uuid;
  v_first uuid;
BEGIN
  UPDATE public.user_profiles SET role = 'TECHNICIAN' WHERE id = pg_temp.u(3);
  INSERT INTO auth.users (id, email) VALUES ('a0000000-0000-0000-0000-000000000008', 't8@test.local');
  INSERT INTO public.user_profiles (id, full_name, role, specialty) VALUES (pg_temp.u(8), 'T tech 2', 'TECHNICIAN', 'mechanical') ON CONFLICT (id) DO UPDATE SET role = 'TECHNICIAN', specialty = 'mechanical';
  PERFORM pg_temp.live(pg_temp.patch(pg_temp.plus(pg_temp.plus(pg_temp.plus(g, pg_temp.question('ask', '{"yes":"assigned","no":null}', '{"who":[{"who":"technician"}]}')), pg_temp.stage('assigned', 'hello')), pg_temp.tell('hello', '{"who":"trade_supervisors"}', 'inProgress')), 'tell', '{"next":{"done":"ask"}}'));
  w := pg_temp.report(1, pg_temp.machine());
  PERFORM pg_temp.ok('no technician yet: not asked', pg_temp.task(w) IS NULL);
  UPDATE public.work_orders SET status = 'assigned', assigned_to_technician_id = pg_temp.u(3) WHERE id = w;
  PERFORM private.flow_tick();
  PERFORM pg_temp.ok('asked once there is one', pg_temp.u(3) = ANY (pg_temp.told(w, 'flow_task')));
  UPDATE public.work_orders SET assigned_to_technician_id = pg_temp.u(8) WHERE id = w;
  PERFORM pg_temp.ok('a new technician is asked', pg_temp.u(8) = ANY (pg_temp.told(w, 'flow_task')));
  PERFORM pg_temp.answer(8, w, 'yes');
  PERFORM pg_temp.ok('the stage it is at already is no refusal', pg_temp.heard(w, 'اترفض%') = 0 AND pg_temp.heard(w, 'hello') = 2);

  PERFORM pg_temp.live(pg_temp.patch(pg_temp.plus(pg_temp.plus(pg_temp.plus(pg_temp.plus(pg_temp.plus(g, '{"id":"urgent","kind":"condition","test":{"field":"priority","op":"in","value":["critical"]},"next":{"yes":"ask1","no":"ask2"}}'),
    pg_temp.question('ask1', '{"yes":"inProgress","no":"bad"}')), pg_temp.question('ask2', '{"yes":"inProgress","no":"bad"}')), '{"id":"bad","kind":"end","result":"refused","next":{}}'), pg_temp.stage('assigned', 'urgent')), 'tell', '{"next":{"done":"assigned"}}'));
  w := pg_temp.report(1, pg_temp.machine(), 'critical');
  v_first := pg_temp.task(w);
  UPDATE public.work_orders SET priority = 'low' WHERE id = w;
  PERFORM private.flow_tick();
  PERFORM pg_temp.act_as(6);
  PERFORM pg_temp.ok('the question of the way it left is taken back', pg_temp.refusal(format('SELECT public.rpc_flow_answer(%L, ''no'', ''x'')', v_first)) LIKE '%already_answered%' AND pg_temp.task(w) <> v_first);
  PERFORM pg_temp.answer(6, w, 'no', 'x');
  PERFORM pg_temp.ok('and the new one counts', pg_temp.status(w) = 'verifiedClosed');

  PERFORM pg_temp.live(pg_temp.patch(pg_temp.plus(pg_temp.plus(pg_temp.plus(g, '{"id":"up","kind":"action","act":{"do":"priority","value":"critical"},"next":{"done":"urgent"}}'),
    '{"id":"urgent","kind":"condition","test":{"field":"priority","op":"in","value":["critical"]},"next":{"yes":"ask1","no":"inProgress"}}'), pg_temp.question('ask1', '{"yes":"inProgress","no":null}')), 'tell', '{"next":{"done":"up"}}'));
  w := pg_temp.report(1, pg_temp.machine(), 'low');
  PERFORM pg_temp.ok('a question after the priority sees the new one', (SELECT priority FROM public.work_orders WHERE id = w) = 'critical' AND pg_temp.task(w) IS NOT NULL);
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('on paper too', public.rpc_flow_rehearse((SELECT draft FROM public.flows WHERE key = 'maintenance'), '{"priority":"low"}', '[]') ->> 'waits' = 'ask1');
  UPDATE public.work_orders SET priority = 'low' WHERE id = w;
  PERFORM pg_temp.act_as(4);
  PERFORM public.rpc_transfer_order_trade(gen_random_uuid(), w, 'electrical', 'x');
  PERFORM pg_temp.ok('handed over, the priority stays as it was set by hand', (SELECT priority FROM public.work_orders WHERE id = w) = 'low');
END $$;

-- ---------------------------------------------------------------- factories, people who are gone, everyone and late
DO $$
DECLARE
  g jsonb := (SELECT v::jsonb FROM kept WHERE k = 'g');
  w uuid;
  v_other text := (SELECT f.code FROM public.factories f WHERE f.code <> (SELECT factory_code FROM public.machines WHERE id = pg_temp.machine()) ORDER BY 1 LIMIT 1);
BEGIN
  PERFORM pg_temp.live(pg_temp.patch(pg_temp.plus(g, pg_temp.question('ask', '{"yes":"inProgress","no":null}', '{"who":[{"who":"roles","roles":["PLANT_MANAGER"]},{"who":"trade_supervisors"}],"need":"all","hours":1}')), 'tell', '{"next":{"done":"ask"}}'));
  w := pg_temp.report(1, pg_temp.machine());
  UPDATE public.flow_tasks SET due_at = now() - interval '1 minute' WHERE id = pg_temp.task(w);
  PERFORM private.flow_tick();
  PERFORM pg_temp.answer(7, w, 'yes');
  PERFORM pg_temp.ok('late: it is still everyone', pg_temp.go(2, 'start', w) LIKE 'FLOW_APPROVAL_REQUIRED%');
  PERFORM pg_temp.answer(6, w, 'yes');
  PERFORM pg_temp.ok('both', pg_temp.go(2, 'start', w) = 'accepted');

  INSERT INTO public.user_factory_access (user_id, factory_code) VALUES (pg_temp.u(6), v_other);
  w := pg_temp.report(1, pg_temp.machine());
  PERFORM pg_temp.ok('the other factory''s manager is not asked', NOT pg_temp.u(6) = ANY (pg_temp.told(w, 'flow_task')) AND pg_temp.answer(6, w, 'yes') LIKE 'FORBIDDEN%');
  DELETE FROM public.user_factory_access WHERE user_id = pg_temp.u(6);

  PERFORM pg_temp.live(pg_temp.patch(g, 'tell', jsonb_build_object('act', '{"do":"notify","to":[{"who":"people","people":["a0000000-0000-0000-0000-000000000007"]}],"msg":"new_order","text":{"ar":"","en":""},"whatsapp":true}'::jsonb)));
  UPDATE public.user_profiles SET is_active = false WHERE id = pg_temp.u(7);
  w := pg_temp.report(1, pg_temp.machine());
  PERFORM pg_temp.ok('the one it was for is gone: the supervisors are told', pg_temp.told(w, 'new_order') = ARRAY[pg_temp.u(2)]);
  UPDATE public.user_profiles SET is_active = true WHERE id = pg_temp.u(7);

  INSERT INTO public.factory_roles (code, name_ar, name_en, acts_as) VALUES ('T_LEAD', 'ت', 'T', 'MAINTENANCE_SUPERVISOR');
  PERFORM pg_temp.live(pg_temp.patch(g, 'tell', jsonb_build_object('act', '{"do":"notify","to":[{"who":"roles","roles":["T_LEAD"]}],"msg":"new_order","text":{"ar":"","en":""},"whatsapp":true}'::jsonb)));
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('a role in a flow is not deleted', pg_temp.refusal('DELETE FROM public.factory_roles WHERE code = ''T_LEAD''') LIKE '%role_in_flow%');
END $$;

-- ---------------------------------------------------------------- the test, when the flow changes under a report
DO $$
DECLARE
  g jsonb := (SELECT v::jsonb FROM kept WHERE k = 'g');
  w uuid;
  w2 uuid;
  off jsonb;
BEGIN
  PERFORM pg_temp.live(pg_temp.patch(g, 'verified', '{"rules":{"required":true}}'));
  w := pg_temp.report(1, pg_temp.machine());
  PERFORM pg_temp.go(2, 'start', w); PERFORM pg_temp.go(2, 'complete', w);
  PERFORM pg_temp.ok('the test is required', pg_temp.go(4, 'close', w) LIKE '%test_run_required%');
  off := jsonb_set(pg_temp.patch(g, 'told', '{"next":{"done":"verifiedClosed"}}'), '{nodes}', (SELECT jsonb_agg(n) FROM jsonb_array_elements(pg_temp.patch(g, 'told', '{"next":{"done":"verifiedClosed"}}') -> 'nodes') n WHERE n ->> 'id' <> 'verified'));
  PERFORM pg_temp.live(off);
  PERFORM pg_temp.ok('once no app offers it, it is not waited for', pg_temp.go(4, 'close', w) = 'accepted');
  w2 := pg_temp.report(1, pg_temp.machine());
  PERFORM pg_temp.go(2, 'start', w2); PERFORM pg_temp.go(2, 'complete', w2);
  PERFORM pg_temp.live(pg_temp.patch(g, 'verified', '{"rules":{"required":true}}'));
  PERFORM pg_temp.act_as(1);
  PERFORM pg_temp.ok('and the other way round the test is taken', pg_temp.refusal(format('SELECT public.rpc_confirm_test_run(gen_random_uuid(), %L, %s)', w2, (SELECT version FROM public.work_orders WHERE id = w2))) = 'accepted');
  PERFORM pg_temp.ok('and it closes', pg_temp.go(4, 'close', w2) = 'accepted');
END $$;

-- ---------------------------------------------------------------- the trial machine in no figures
DO $$
DECLARE
  w uuid;
  v text;
  n int;
BEGIN
  PERFORM pg_temp.act_as(5);
  PERFORM public.rpc_flow_trial_setup('drawing', ARRAY[pg_temp.u(1), pg_temp.u(2), pg_temp.u(6)]);
  CREATE TEMP TABLE before AS SELECT 0::bigint AS h WHERE false;
  INSERT INTO before SELECT hashtext((SELECT to_jsonb(k)::text FROM public.v_dashboard_kpis k));
  w := pg_temp.report(1, 'TRIAL-01');
  PERFORM pg_temp.act_as(6);
  SET LOCAL ROLE authenticated;
  FOREACH v IN ARRAY ARRAY['v_reliability_machine_90d', 'v_assets_in_downtime', 'v_machine_stops', 'v_bad_actors_30d'] LOOP
    EXECUTE format('SELECT count(*) FROM public.%I x WHERE to_jsonb(x)::text LIKE ''%%TRIAL-01%%''', v) INTO n;
    PERFORM pg_temp.ok('the trial machine is not in ' || v, n = 0);
  END LOOP;
  RESET ROLE;
  PERFORM pg_temp.ok('and its reports are not counted', hashtext((SELECT to_jsonb(k)::text FROM public.v_dashboard_kpis k)) = (SELECT h FROM before));
END $$;

-- ---------------------------------------------------------------- somebody outside the report who is asked about it; an answer sent twice
DO $$
DECLARE
  w uuid;
  t uuid;
  n int;
BEGIN
  INSERT INTO auth.users (id, email) VALUES (pg_temp.u(9), 't9@test.local');
  INSERT INTO public.user_profiles (id, full_name, role, specialty) VALUES (pg_temp.u(9), 'T asked', 'TECHNICIAN', 'mechanical')
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name, is_active = true;
  UPDATE public.user_profiles SET must_change_password = false WHERE id = pg_temp.u(9);
  PERFORM pg_temp.live(jsonb_build_object('start', (SELECT v::jsonb -> 'start' FROM kept WHERE k = 'g'), 'first', 'ask', 'nodes', jsonb_build_array(
    pg_temp.question('ask', '{"yes":"inProgress","no":"bad"}', jsonb_build_object('who', jsonb_build_array(jsonb_build_object('who', 'people', 'people', jsonb_build_array(pg_temp.u(9))), jsonb_build_object('who', 'people', 'people', jsonb_build_array(pg_temp.u(6)))), 'need', 'all')),
    '{"id":"bad","kind":"end","result":"refused","next":{}}'::jsonb, pg_temp.stage('inProgress', 'completed'), pg_temp.stage('completed', 'verifiedClosed'), pg_temp.stage('verifiedClosed', 'end'), '{"id":"end","kind":"end","result":"ok","next":{}}'::jsonb)));
  w := pg_temp.report(1, pg_temp.machine());
  t := pg_temp.task(w);
  PERFORM pg_temp.act_as(9);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.work_orders WHERE id = w;
  RESET ROLE;
  PERFORM pg_temp.ok('whoever is asked can open the report', n = 1 AND private.can_view_work_order(w));
  PERFORM pg_temp.ok('and has it in the list, as asked', (SELECT bool_and((x ->> 'asked')::boolean) AND count(*) = 1 FROM jsonb_array_elements(public.rpc_my_flow_tasks()) x));
  PERFORM public.rpc_flow_answer(t, 'yes');
  PERFORM public.rpc_flow_answer(t, 'yes');
  PERFORM pg_temp.ok('the same yes twice is one yes', (SELECT status = 'waiting' AND jsonb_array_length(votes) = 1 FROM public.flow_tasks WHERE id = t));
  PERFORM pg_temp.ok('they can still open it', private.can_view_work_order(w));
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.ok('the admin sees it as a question to others', (SELECT NOT (x ->> 'asked')::boolean FROM jsonb_array_elements(public.rpc_my_flow_tasks()) x WHERE x ->> 'id' = t::text));
  PERFORM pg_temp.act_as(6);
  PERFORM public.rpc_flow_answer(t, 'yes');
  PERFORM public.rpc_flow_answer(t, 'yes');
  PERFORM pg_temp.ok('the last yes twice is no mistake', (SELECT status = 'answered' FROM public.flow_tasks WHERE id = t));
  PERFORM pg_temp.ok('a no after the yes is refused', pg_temp.refusal(format('SELECT public.rpc_flow_answer(%L, ''no'', ''x'')', t)) LIKE '%already_answered%');
  PERFORM pg_temp.ok('an answered question is read', NOT EXISTS (SELECT 1 FROM public.notifications WHERE flow_task_id = t AND read_at IS NULL));
  UPDATE public.user_profiles SET is_active = false WHERE id = pg_temp.u(9);
  PERFORM pg_temp.act_as(9);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.work_orders WHERE id = w;
  RESET ROLE;
  PERFORM pg_temp.ok('an account that is switched off opens nothing it was asked about', n = 0 AND NOT private.was_asked('order', w));
  w := pg_temp.report(2, (SELECT max(id) FROM public.machines WHERE department = 'drawing' AND NOT is_trial));
  PERFORM pg_temp.act_as(8);
  PERFORM pg_temp.ok('somebody who is not asked cannot', NOT private.was_asked('order', w));
END $$;

-- ---------------------------------------------------------------- a flow beside a request
DO $$
DECLARE
  k uuid := (SELECT id FROM public.request_flows WHERE code = 'WR');
  f uuid;
  q uuid := gen_random_uuid();
  q2 uuid := gen_random_uuid();
  q3 uuid := gen_random_uuid();
  g jsonb := jsonb_build_object('start', '{"event":"request_new","departments":["drawing"],"title":{"ar":"","en":""},"x":0,"y":0}'::jsonb, 'first', 'hot', 'nodes', jsonb_build_array(
    '{"id":"hot","kind":"condition","x":0,"y":0,"title":{"ar":"","en":""},"test":{"field":"urgent","op":"in","value":["yes"]},"next":{"yes":"ask","no":"end"}}'::jsonb,
    pg_temp.question('ask', '{"yes":"tell","no":"end"}'), pg_temp.tell('tell', '{"who":"requester"}', 'end'), '{"id":"end","kind":"end","result":"none","next":{}}'::jsonb));
BEGIN
  PERFORM pg_temp.act_as(5);
  UPDATE public.request_flows SET status = 'active', fields = '[]' WHERE id = k;
  f := public.rpc_flow_create('طلب مستعجل', '', 'request', g);
  PERFORM pg_temp.ok('the drawing is sound: ' || coalesce((SELECT string_agg(x ->> 'en', '; ') FROM jsonb_array_elements(private.flow_problems('request', false, g)) x WHERE (x ->> 'stops')::boolean), ''), pg_temp.stops(false, 'request', g) = 0);
  PERFORM public.rpc_request_create(q, k, 'before', '', 'drawing', NULL, NULL, NULL, true);
  PERFORM pg_temp.ok('a flow that is not confirmed does not start', NOT EXISTS (SELECT 1 FROM public.flow_runs WHERE subject_id = q));
  PERFORM public.rpc_flow_trial(f);
  INSERT INTO public.flow_testers VALUES (pg_temp.u(6)) ON CONFLICT DO NOTHING;
  PERFORM public.rpc_request_create(q2, k, 'on trial', '', 'drawing', 'TRIAL-01', NULL, NULL, true);
  PERFORM pg_temp.ok('on trial it starts on the trial machine only', (SELECT is_trial FROM public.flow_runs WHERE subject_id = q2));
  PERFORM pg_temp.act_as(6);
  PERFORM pg_temp.ok('a tester sees it', (SELECT private.can_see_request(r) FROM public.requests r WHERE id = q2));
  DELETE FROM public.flow_testers;
  PERFORM pg_temp.ok('and nobody else sees that request', (SELECT private.can_see_request(r) FROM public.requests r WHERE id = q2) IS NOT TRUE AND (SELECT private.can_see_request(r) FROM public.requests r WHERE id = q));
  PERFORM pg_temp.act_as(5);
  PERFORM pg_temp.confirm(f);
  PERFORM public.rpc_request_create(q3, k, 'after', '', 'drawing', NULL, NULL, NULL, true);
  PERFORM pg_temp.ok('confirmed: it starts with the next request', (SELECT version = 1 AND NOT is_trial AND status = 'open' FROM public.flow_runs WHERE subject_id = q3));
  PERFORM pg_temp.ok('the plant manager is told, and where it is', EXISTS (SELECT 1 FROM public.notifications WHERE subject = 'request' AND subject_id = q3 AND work_order_id IS NULL AND kind = 'flow_task' AND user_id = pg_temp.u(6)));
  PERFORM pg_temp.ok('answered', pg_temp.answer(6, q3, 'yes') = 'accepted');
  PERFORM pg_temp.ok('and over', (SELECT status = 'done' FROM public.flow_runs WHERE subject_id = q3));
  PERFORM pg_temp.act_as(5);
  q := gen_random_uuid();
  PERFORM public.rpc_request_create(q, k, 'called off', '', 'drawing', NULL, NULL, NULL, true);
  PERFORM public.rpc_request_act(q, 'cancel');
  PERFORM pg_temp.ok('a request that is called off asks nothing more', (SELECT r.status = 'done' FROM public.flow_runs r WHERE subject_id = q) AND NOT EXISTS (SELECT 1 FROM public.flow_tasks t JOIN public.flow_runs r ON r.id = t.run_id WHERE r.subject_id = q AND t.status = 'waiting'));
  PERFORM pg_temp.ok('and its notice is read', EXISTS (SELECT 1 FROM public.notifications WHERE subject_id = q AND flow_task_id IS NOT NULL) AND NOT EXISTS (SELECT 1 FROM public.notifications WHERE subject_id = q AND flow_task_id IS NOT NULL AND read_at IS NULL));
  PERFORM pg_temp.act_as(6);
  UPDATE public.user_profiles SET is_active = false WHERE id = pg_temp.u(6);
  PERFORM pg_temp.ok('a switched-off account does not see the request it was asked about', NOT coalesce((SELECT private.can_see_request(r) FROM public.requests r WHERE id = q3), false) AND jsonb_array_length(public.rpc_flow_of('request', q3)) = 0);
  UPDATE public.user_profiles SET is_active = true WHERE id = pg_temp.u(6);
  PERFORM pg_temp.act_as(5);
  PERFORM public.rpc_flow_trial_clear();
  PERFORM pg_temp.ok('the trial request goes with the trial reports, real ones stay', NOT EXISTS (SELECT 1 FROM public.requests WHERE id = q2) AND EXISTS (SELECT 1 FROM public.requests WHERE id = q3));
  PERFORM public.rpc_flow_switch(f, false);
END $$;

ROLLBACK;
