-- Does a confirmed flow really decide what the next report does, on THIS database?
-- It makes its own people, machines and reports, draws an approval into the flows, tries it, confirms it,
-- and looks at which version every report followed. All of it in one transaction that is taken back at the end:
-- no report, notice, message, account or version of it stays. Used by update.ps1, and may be run again at any time:
--   docker exec -i supabase-db psql -U postgres -d postgres -X -q -t -A -v ON_ERROR_STOP=1 -f - < flow-check.sql
-- Prints one line for each check, then "FLOW CHECK OK". The first thing that is wrong stops it with an error.
BEGIN;
SET LOCAL lock_timeout = '20s';
SET LOCAL statement_timeout = '180s';
CREATE TEMP TABLE chk_said (n serial, what text, note boolean NOT NULL DEFAULT false) ON COMMIT DROP;
CREATE FUNCTION pg_temp.chk(p_what text, p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'FLOW CHECK FAILED: %', p_what; END IF;
  INSERT INTO chk_said (what) VALUES (p_what);
END $$;
CREATE FUNCTION pg_temp.chk_u(p_user int) RETURNS uuid LANGUAGE sql AS $$ SELECT ('f10c0000-0000-4000-8000-00000000000' || p_user)::uuid $$;
CREATE FUNCTION pg_temp.chk_as(p_user int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object('sub', pg_temp.chk_u(p_user), 'role', 'authenticated')::text, true)
$$;
-- The way the phone app 1.5 sends a report.
CREATE FUNCTION pg_temp.chk_report(p_machine text, p_at timestamptz DEFAULT now()) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v uuid := gen_random_uuid();
BEGIN
  PERFORM pg_temp.chk_as(1);
  PERFORM public.rpc_create_work_order(p_command_id => gen_random_uuid(), p_wo_id => v, p_title => 'flow check', p_description => '', p_machine_id => p_machine, p_type => 'breakdown',
    p_priority => 'high', p_failure_categories => ARRAY['mechanical'], p_voice_note_url => NULL, p_occurred_at => p_at);
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.chk_start(p_wo uuid) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.chk_as(3);
  PERFORM public.rpc_start_work_order(gen_random_uuid(), p_wo, (SELECT version FROM public.work_orders WHERE id = p_wo));
  RETURN 'started';
EXCEPTION WHEN others THEN RETURN SQLERRM;
END $$;
CREATE FUNCTION pg_temp.chk_version(p_id uuid, p_flow uuid) RETURNS int LANGUAGE sql AS $$ SELECT version FROM public.flow_runs WHERE subject_id = p_id AND flow_id = p_flow ORDER BY started_at DESC LIMIT 1 $$;
CREATE FUNCTION pg_temp.chk_task(p_id uuid, p_node text) RETURNS uuid LANGUAGE sql AS $$
  SELECT t.id FROM public.flow_tasks t JOIN public.flow_runs r ON r.id = t.run_id WHERE r.subject_id = p_id AND t.status = 'waiting' AND (p_node IS NULL OR t.node = p_node) LIMIT 1
$$;
-- Answers what the factory's own flow may ask before a repair starts, so that only this check's own question is left.
CREATE FUNCTION pg_temp.chk_clear(p_id uuid) RETURNS void LANGUAGE plpgsql AS $$
DECLARE t uuid;
BEGIN
  PERFORM pg_temp.chk_as(1);
  FOR i IN 1..10 LOOP
    SELECT k.id INTO t FROM public.flow_tasks k JOIN public.flow_runs r ON r.id = k.run_id WHERE r.subject_id = p_id AND k.status = 'waiting' AND k.node <> 'chkask' LIMIT 1;
    EXIT WHEN t IS NULL;
    PERFORM public.rpc_flow_answer(t, (SELECT CASE WHEN private.flow_node(v.graph, k.node) ->> 'kind' = 'task' THEN 'done' ELSE 'yes' END FROM public.flow_tasks k JOIN public.flow_runs r ON r.id = k.run_id
      JOIN public.flow_versions v ON v.flow_id = r.flow_id AND v.number = r.version WHERE k.id = t), 'flow check');
  END LOOP;
END $$;
-- The same drawing with one approval of the plant manager in front of everything.
CREATE FUNCTION pg_temp.chk_with_approval(g jsonb, p_refused text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT g || jsonb_build_object('first', 'chkask', 'nodes', (g -> 'nodes') || jsonb_build_array(
    jsonb_build_object('id', 'chkask', 'kind', 'approval', 'x', 0, 'y', 0, 'title', '{"ar":"موافقة التجربة","en":"flow check"}'::jsonb, 'who', '[{"who":"roles","roles":["PLANT_MANAGER"]}]'::jsonb, 'need', 'any',
      'text', '{"ar":"","en":""}'::jsonb, 'note_required', false, 'hours', NULL, 'late', 'remind', 'late_to', '[]'::jsonb, 'next', jsonb_build_object('yes', g -> 'first', 'no', 'chkno')),
    jsonb_build_object('id', 'chkno', 'kind', 'end', 'x', 0, 'y', 200, 'title', '{"ar":"","en":""}'::jsonb, 'result', p_refused, 'next', '{}'::jsonb)))
$$;
CREATE FUNCTION pg_temp.chk_save(p_flow uuid, g jsonb) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.chk_as(1);
  PERFORM public.rpc_flow_save(id, name_ar, name_en, g, draft_at) FROM public.flows WHERE id = p_flow;
END $$;

-- Puts the saved drawing on trial and confirms it; says in words what is wrong with it if it cannot be.
CREATE FUNCTION pg_temp.chk_problems(p_flow uuid, g jsonb) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(x ->> 'en', '; ') FROM public.flows f, jsonb_array_elements(private.flow_problems(f.subject, f.key IS NOT NULL, g)) x WHERE f.id = p_flow AND (x ->> 'stops')::boolean
$$;
CREATE FUNCTION pg_temp.chk_trial(p_flow uuid) RETURNS int LANGUAGE plpgsql AS $$
DECLARE wrong text := pg_temp.chk_problems(p_flow, (SELECT draft FROM public.flows WHERE id = p_flow));
BEGIN
  IF wrong IS NOT NULL THEN RAISE EXCEPTION 'FLOW CHECK FAILED: the drawing of % cannot be tried: %', (SELECT name_en FROM public.flows WHERE id = p_flow), wrong; END IF;
  PERFORM pg_temp.chk_as(1);
  PERFORM public.rpc_flow_trial(p_flow);
  RETURN (SELECT trial_version FROM public.flows WHERE id = p_flow);
END $$;
-- The version that runs now. Should it ask for a role or a person that is gone, that is said, and the check goes on
-- with the same drawing where the plant manager is asked and told instead.
CREATE FUNCTION pg_temp.chk_base(p_flow uuid) RETURNS int LANGUAGE plpgsql AS $$
DECLARE
  v int := (SELECT live_version FROM public.flows WHERE id = p_flow);
  g jsonb := (SELECT graph FROM public.flow_versions WHERE flow_id = p_flow AND number = v);
  wrong text := pg_temp.chk_problems(p_flow, g);
  pm jsonb := '[{"who":"roles","roles":["PLANT_MANAGER"]}]';
BEGIN
  IF wrong IS NULL THEN RETURN v; END IF;
  INSERT INTO chk_said (what, note) VALUES ('the running flow "' || (SELECT name_ar FROM public.flows WHERE id = p_flow) || '" needs a look by the admin: ' || wrong, true);
  PERFORM pg_temp.chk_save(p_flow, jsonb_set(g, '{nodes}', (SELECT jsonb_agg(n || CASE WHEN n ? 'who' THEN jsonb_build_object('who', pm) ELSE '{}' END || CASE WHEN n ? 'late_to' AND n ->> 'late' = 'escalate' THEN jsonb_build_object('late_to', pm) ELSE '{}' END
    || CASE WHEN n -> 'act' ? 'to' THEN jsonb_build_object('act', n -> 'act' || jsonb_build_object('to', pm)) ELSE '{}' END) FROM jsonb_array_elements(g -> 'nodes') n)));
  v := pg_temp.chk_trial(p_flow);
  PERFORM public.rpc_flow_confirm(p_flow, v);
  RETURN v;
END $$;

DO $$
DECLARE
  m uuid := (SELECT id FROM public.flows WHERE key = 'maintenance');
  s uuid := (SELECT id FROM public.flows WHERE key = 'internal_stop');
  own uuid;
  dep text := (SELECT department FROM public.machines WHERE NOT is_trial AND department IN (SELECT code FROM public.factory_departments) GROUP BY 1 ORDER BY count(*) DESC LIMIT 1);
  old_m int; old_s int; new_m int; new_s int;
  before uuid; real uuid; tried uuid; after uuid; back uuid; w uuid; st uuid; t uuid;
  note text;
BEGIN
  PERFORM pg_temp.chk('the two flows are there and running', m IS NOT NULL AND s IS NOT NULL AND dep IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM public.flows f LEFT JOIN public.flow_versions v ON v.flow_id = f.id AND v.number = f.live_version WHERE f.key IS NOT NULL AND v.number IS NULL));
  INSERT INTO auth.users (id, email) VALUES (pg_temp.chk_u(1), 'flow-check-1@check.invalid'), (pg_temp.chk_u(2), 'flow-check-2@check.invalid'), (pg_temp.chk_u(3), 'flow-check-3@check.invalid');
  INSERT INTO public.user_profiles (id, email, full_name, role, is_active, must_change_password) VALUES
    (pg_temp.chk_u(1), 'flow-check-1@check.invalid', 'Flow check admin', 'ADMIN', true, false), (pg_temp.chk_u(2), 'flow-check-2@check.invalid', 'Flow check manager', 'PLANT_MANAGER', true, false),
    (pg_temp.chk_u(3), 'flow-check-3@check.invalid', 'Flow check maintenance', 'MAINTENANCE_SUPERVISOR', true, false)
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, is_active = true, must_change_password = false;
  INSERT INTO public.machines (id, code, name, department) SELECT 'FLOWCHK-' || i, 'FLOWCHK-' || i, 'flow check ' || i, dep FROM generate_series(1, 9) i;

  -- What the factory lets a maintenance supervisor do is its own choice; here they may do everything.
  INSERT INTO public.role_permissions (role_code, action) SELECT 'MAINTENANCE_SUPERVISOR', code FROM public.permission_actions ON CONFLICT DO NOTHING;
  PERFORM pg_temp.chk_as(1);
  PERFORM public.rpc_flow_trial_setup(dep, ARRAY[pg_temp.chk_u(2), pg_temp.chk_u(3)]);
  old_m := pg_temp.chk_base(m);
  old_s := pg_temp.chk_base(s);

  before := pg_temp.chk_report('FLOWCHK-1');
  PERFORM pg_temp.chk('a report follows the version that runs now (' || old_m || ')', pg_temp.chk_version(before, m) = old_m);

  PERFORM pg_temp.chk_save(m, pg_temp.chk_with_approval((SELECT graph FROM public.flow_versions WHERE flow_id = m AND number = old_m), 'refused'));
  w := pg_temp.chk_report('FLOWCHK-2');
  PERFORM pg_temp.chk('a drawing that is only saved changes nothing', pg_temp.chk_version(w, m) = old_m);

  new_m := pg_temp.chk_trial(m);
  tried := pg_temp.chk_report((SELECT id FROM public.machines WHERE is_trial LIMIT 1));
  real := pg_temp.chk_report('FLOWCHK-3');
  PERFORM pg_temp.chk('on trial: the trial machine follows the new version, a real report the old one', pg_temp.chk_version(tried, m) = new_m AND pg_temp.chk_version(real, m) = old_m);

  PERFORM pg_temp.chk_as(1);
  PERFORM public.rpc_flow_confirm(m, new_m);
  after := pg_temp.chk_report('FLOWCHK-4');
  PERFORM pg_temp.chk('confirmed: the next report follows the new version', pg_temp.chk_version(after, m) = new_m AND pg_temp.chk_task(after, 'chkask') IS NOT NULL);
  note := pg_temp.chk_start(after);
  PERFORM pg_temp.chk('the repair cannot start before the approval', note <> 'started');
  PERFORM pg_temp.chk_as(2);
  PERFORM pg_temp.chk('the old phone app sees the question', (SELECT count(*) FROM public.rpc_order_approvals(after) a WHERE a.step_id::text = pg_temp.chk_task(after, 'chkask')::text) = 1);
  PERFORM public.rpc_approve_order_step(after, pg_temp.chk_task(after, 'chkask'), '');
  PERFORM pg_temp.chk_clear(after);
  note := pg_temp.chk_start(after);
  PERFORM pg_temp.chk('and starts after it, approved from the old phone app (' || note || ')', note = 'started');
  PERFORM pg_temp.chk_clear(before);
  note := pg_temp.chk_start(before);
  PERFORM pg_temp.chk('a report opened before goes on without the new approval (' || note || ')', note = 'started' AND pg_temp.chk_version(before, m) = old_m);
  w := pg_temp.chk_report('FLOWCHK-5', now() - interval '3 hours');
  PERFORM pg_temp.chk('a report written without network three hours ago follows what runs when it arrives', pg_temp.chk_version(w, m) = new_m);
  PERFORM pg_temp.chk_as(2);
  PERFORM public.rpc_flow_answer(pg_temp.chk_task(w, 'chkask'), 'no', 'flow check');
  PERFORM pg_temp.chk('a refused report is closed and does not start', pg_temp.chk_start(w) <> 'started' AND (SELECT status NOT IN ('open', 'assigned', 'inProgress') FROM public.work_orders WHERE id = w));

  PERFORM pg_temp.chk_as(1);
  PERFORM public.rpc_flow_restore(m, old_m);
  back := pg_temp.chk_report('FLOWCHK-6');
  PERFORM pg_temp.chk('back on the earlier version: the next report follows that one', pg_temp.chk_version(back, m) = old_m AND pg_temp.chk_task(back, 'chkask') IS NULL);

  -- Internal stops: written straight into their table, so this also holds where the page is switched off.
  INSERT INTO public.machine_internal_stops (machine_id, started_at, ended_at, category, reason, created_by) VALUES ('FLOWCHK-7', now() - interval '2 hours', now() - interval '90 minutes', 'internal', 'flow check', pg_temp.chk_u(1)) RETURNING id INTO st;
  PERFORM pg_temp.chk('an internal stop follows the version that runs now (' || old_s || ')', pg_temp.chk_version(st, s) = old_s);
  PERFORM pg_temp.chk_save(s, pg_temp.chk_with_approval((SELECT graph FROM public.flow_versions WHERE flow_id = s AND number = old_s), 'refused'));
  new_s := pg_temp.chk_trial(s);
  PERFORM public.rpc_flow_confirm(s, new_s);
  INSERT INTO public.machine_internal_stops (machine_id, started_at, ended_at, category, reason, created_by) VALUES ('FLOWCHK-8', now() - interval '2 hours', now() - interval '90 minutes', 'internal', 'flow check', pg_temp.chk_u(1)) RETURNING id INTO st;
  PERFORM pg_temp.chk('confirmed: the next internal stop follows the new version and waits for the approval', pg_temp.chk_version(st, s) = new_s AND pg_temp.chk_task(st, 'chkask') IS NOT NULL);

  -- A flow of its own, with its own trigger.
  PERFORM pg_temp.chk_as(1);
  own := public.rpc_flow_create('تجربة الفلو', 'flow check', 'order', jsonb_build_object('start', '{"event":"order_started","title":{"ar":"","en":""},"x":0,"y":0}'::jsonb, 'first', 'chkask', 'nodes',
    (SELECT jsonb_agg(CASE WHEN n ->> 'id' = 'chkask' THEN n || '{"next":{"yes":"chkno","no":"chkno"}}'::jsonb ELSE n || '{"result":"none"}'::jsonb END)
     FROM jsonb_array_elements(pg_temp.chk_with_approval('{"first":"chkno","nodes":[]}'::jsonb, 'none') -> 'nodes') n)));
  PERFORM pg_temp.chk_clear(back);
  note := pg_temp.chk_start(back);
  PERFORM pg_temp.chk('a new flow that is not confirmed does not start (' || note || ')', note = 'started' AND pg_temp.chk_version(back, own) IS NULL);
  PERFORM public.rpc_flow_confirm(own, pg_temp.chk_trial(own));
  w := pg_temp.chk_report('FLOWCHK-9');
  PERFORM pg_temp.chk('confirmed: it waits for its own trigger', pg_temp.chk_version(w, own) IS NULL);
  PERFORM pg_temp.chk_clear(w);
  note := pg_temp.chk_start(w);
  PERFORM pg_temp.chk('and starts when the repair starts', note = 'started' AND pg_temp.chk_version(w, own) = 1);
END $$;
SELECT CASE WHEN note THEN 'note' ELSE 'ok ' END || ' ' || what FROM chk_said ORDER BY n;
SELECT 'FLOW CHECK OK';
ROLLBACK;
