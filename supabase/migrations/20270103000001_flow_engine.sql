-- =============================================================================
-- Flows the admin draws: what happens to a fault report, to an internal stop, and
-- to whatever else is added, step by step.
--
--   flows           one row per flow; `draft` is the drawing being edited
--   flow_versions   every drawing that was put on trial or confirmed; never changed
--   flow_runs       one report going through one version
--   flow_tasks      who was asked for an answer on the way, and what they said
--   flow_log        what happened on the way
--
-- A drawing is {start, first, nodes}. Each node has a kind:
--   stage      a stage of the repair itself (only in the fault report's flow)
--   approval   people who agree or refuse      task       somebody does something
--   condition  a yes/no question the system answers
--   wait       some hours                      action     a notice, or a priority
--   end
-- and `next`, which names the node after each outcome.
--
-- A report stays on the version it started with. The repair's own functions do not
-- change, so an older phone app keeps working; the drawing decides what must come
-- before each stage. An error inside a flow never stops a report: it is logged, and
-- the people who were told before flows existed are told.
-- =============================================================================

CREATE TABLE public.flows (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  key text UNIQUE,                                    -- 'maintenance', 'internal_stop': the built-in ones
  subject text NOT NULL CHECK (subject IN ('order', 'internal_stop', 'request')),
  name_ar text NOT NULL CHECK (char_length(btrim(name_ar)) BETWEEN 2 AND 80),
  name_en text NOT NULL DEFAULT '',
  draft jsonb NOT NULL,
  draft_at timestamptz NOT NULL DEFAULT now(),
  draft_by uuid REFERENCES public.user_profiles(id) ON DELETE SET NULL,
  live_version int,                                   -- what new reports follow
  trial_version int,                                  -- what reports on the trial machine follow
  is_on boolean NOT NULL DEFAULT true,
  live_since timestamptz NOT NULL DEFAULT now(),      -- what was already late before this is left alone
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.flow_versions (
  flow_id uuid NOT NULL REFERENCES public.flows(id) ON DELETE CASCADE,
  number int NOT NULL,
  graph jsonb NOT NULL,
  rules jsonb NOT NULL DEFAULT '{}',                  -- of a fault report's flow: what its stages insist on
  created_by uuid REFERENCES public.user_profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  confirmed_by uuid REFERENCES public.user_profiles(id) ON DELETE SET NULL,
  confirmed_at timestamptz,
  PRIMARY KEY (flow_id, number)
);
CREATE TABLE public.flow_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  flow_id uuid NOT NULL,
  version int NOT NULL,
  main boolean NOT NULL,                              -- the report's own path; false = a flow beside it
  subject text NOT NULL,
  subject_id uuid NOT NULL,
  is_trial boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'done')),
  result text CHECK (result IN ('ok', 'refused', 'none')),
  node text,                                          -- the last step that is finished; NULL = the start
  out text NOT NULL DEFAULT 'done',                   -- and how it finished
  pass int NOT NULL DEFAULT 1,                        -- goes up when the report goes back; answers belong to a pass
  refused boolean NOT NULL DEFAULT false,             -- the last answer on this way was no, and no stage came since
  wait_node text,
  wait_until timestamptz,
  started_at timestamptz NOT NULL DEFAULT now(),
  ended_at timestamptz,
  FOREIGN KEY (flow_id, version) REFERENCES public.flow_versions(flow_id, number) ON DELETE CASCADE
);
CREATE INDEX idx_flow_runs_subject ON public.flow_runs (subject_id, started_at DESC);
CREATE UNIQUE INDEX idx_flow_runs_one_main ON public.flow_runs (subject_id) WHERE main AND status = 'open';
CREATE INDEX idx_flow_runs_flow ON public.flow_runs (flow_id, started_at DESC);
CREATE INDEX idx_flow_runs_wait ON public.flow_runs (wait_until) WHERE wait_until IS NOT NULL AND status = 'open';
CREATE TABLE public.flow_tasks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  run_id uuid NOT NULL REFERENCES public.flow_runs(id) ON DELETE CASCADE,
  node text NOT NULL,
  pass int NOT NULL,
  title_ar text NOT NULL,
  title_en text NOT NULL,
  status text NOT NULL DEFAULT 'waiting' CHECK (status IN ('waiting', 'answered', 'void')),
  answer text,                                        -- the outcome: yes, no, done...
  votes jsonb NOT NULL DEFAULT '[]',                  -- "everyone must agree": who has so far
  note text NOT NULL DEFAULT '',
  answered_by uuid REFERENCES public.user_profiles(id) ON DELETE SET NULL,
  answered_at timestamptz,
  due_at timestamptz,
  late boolean NOT NULL DEFAULT false,                -- the time allowed ran out and was acted on
  used boolean NOT NULL DEFAULT false,                -- the run has gone on with this answer; reached again, it is asked again
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_flow_tasks_run ON public.flow_tasks (run_id, pass, node);
CREATE INDEX idx_flow_tasks_waiting ON public.flow_tasks (due_at) WHERE status = 'waiting';
CREATE TABLE public.flow_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  run_id uuid NOT NULL REFERENCES public.flow_runs(id) ON DELETE CASCADE,
  at timestamptz NOT NULL DEFAULT clock_timestamp(),
  what text NOT NULL,        -- started, condition, notified, priority, asked, answered, late, waiting, stage, skipped, back, placed, ended, error
  node text,
  by_user uuid REFERENCES public.user_profiles(id) ON DELETE SET NULL,
  info jsonb NOT NULL DEFAULT '{}'
);
CREATE INDEX idx_flow_log_run ON public.flow_log (run_id, id);
-- Who may see the trial machine and report on it, besides the admins.
CREATE TABLE public.flow_testers (user_id uuid PRIMARY KEY REFERENCES public.user_profiles(id) ON DELETE CASCADE);

-- Everything is read and written through the functions below and in the next file.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['flows', 'flow_versions', 'flow_runs', 'flow_tasks', 'flow_log', 'flow_testers'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
    EXECUTE format('GRANT ALL ON public.%I TO service_role', t);
  END LOOP;
END $$;

-- A notice from a flow: about any subject, and maybe asking for an answer.
ALTER TABLE public.notifications DROP CONSTRAINT IF EXISTS notifications_kind_check;
ALTER TABLE public.notifications ADD CONSTRAINT notifications_kind_check CHECK (kind IN ('new_order', 'transferred', 'done', 'came_back', 'flow', 'flow_task'));
ALTER TABLE public.notifications ALTER COLUMN work_order_id DROP NOT NULL;
ALTER TABLE public.notifications
  ADD COLUMN flow_run_id uuid REFERENCES public.flow_runs(id) ON DELETE CASCADE,
  ADD COLUMN flow_task_id uuid REFERENCES public.flow_tasks(id) ON DELETE CASCADE,
  ADD COLUMN subject text,                             -- what a flow's notice is about when it is no order: 'internal_stop' or 'request'
  ADD COLUMN subject_id uuid,
  ADD COLUMN whatsapp boolean NOT NULL DEFAULT true;  -- may this one also go by WhatsApp, when that is on
CREATE INDEX idx_notifications_flow_run ON public.notifications (flow_run_id) WHERE flow_run_id IS NOT NULL;
CREATE INDEX idx_notifications_flow_task ON public.notifications (flow_task_id) WHERE flow_task_id IS NOT NULL;

-- ---------------------------------------------------------------------------
-- 1. Reading a drawing
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.flow_node(g jsonb, p_id text)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT n FROM jsonb_array_elements(g -> 'nodes') n WHERE n ->> 'id' = p_id LIMIT 1
$$;
-- The node after an outcome; p_id NULL = after the start.
CREATE OR REPLACE FUNCTION private.flow_next(g jsonb, p_id text, p_out text)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT private.flow_node(g, CASE WHEN p_id IS NULL THEN g ->> 'first' ELSE private.flow_node(g, p_id) -> 'next' ->> p_out END)
$$;
CREATE OR REPLACE FUNCTION private.flow_stage(g jsonb, p_stage text)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT n FROM jsonb_array_elements(g -> 'nodes') n WHERE n ->> 'kind' = 'stage' AND n ->> 'stage' = p_stage LIMIT 1
$$;
CREATE OR REPLACE FUNCTION private.stage_rank(p_status text)
RETURNS int LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT CASE p_status WHEN 'open' THEN 0 WHEN 'assigned' THEN 1 WHEN 'inProgress' THEN 2 WHEN 'pendingParts' THEN 2
    WHEN 'completed' THEN 3 WHEN 'verified' THEN 4 WHEN 'verifiedClosed' THEN 5 END
$$;
-- A repair may go past these two without stopping at them.
CREATE OR REPLACE FUNCTION private.stage_optional(n jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT n ->> 'stage' = 'assigned' OR (n ->> 'stage' = 'verified' AND NOT coalesce((n -> 'rules' ->> 'required')::boolean, false))
$$;
CREATE OR REPLACE FUNCTION private.flow_title(n jsonb, p_lang text DEFAULT 'ar')
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT coalesce(nullif(btrim(n -> 'title' ->> p_lang), ''), nullif(btrim(n -> 'title' ->> 'ar'), ''),
    CASE WHEN p_lang = 'en' THEN CASE n ->> 'kind' WHEN 'task' THEN 'Task' ELSE 'Approval' END
         ELSE CASE n ->> 'kind' WHEN 'task' THEN 'مهمة' ELSE 'موافقة' END END)
$$;

-- What a fault report's drawing insists on, in the words the apps already read (app_settings.order_flow).
CREATE OR REPLACE FUNCTION private.flow_rules(g jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  WITH s AS (SELECT n ->> 'stage' AS stage, coalesce(n -> 'rules', '{}') AS r, n -> 'title' AS title FROM jsonb_array_elements(g -> 'nodes') n WHERE n ->> 'kind' = 'stage'),
  b(stage, key, usual) AS (VALUES ('inProgress', 'allow_pending_parts', true), ('completed', 'require_root_cause', false), ('completed', 'require_failure_code', false),
                                  ('completed', 'require_photo', false), ('verifiedClosed', 'reviewer_must_differ', true))
  SELECT jsonb_build_object(
      'test_run', CASE WHEN NOT EXISTS (SELECT 1 FROM s WHERE stage = 'verified') THEN 'off'
                       WHEN coalesce((SELECT (r ->> 'required')::boolean FROM s WHERE stage = 'verified'), false) THEN 'required' ELSE 'optional' END,
      'auto_close_hours', coalesce((SELECT (r ->> 'auto_close_hours')::int FROM s WHERE stage = 'verifiedClosed'), 0),
      'technician_assign', CASE WHEN EXISTS (SELECT 1 FROM s WHERE stage = 'assigned') THEN 'on' ELSE 'off' END,
      'due_hours', coalesce(g -> 'start' -> 'due', '{"critical":4,"high":24,"medium":72,"low":168}'),
      -- Only the names the admin changed; an empty one is the usual name.
      'names', coalesce((SELECT jsonb_object_agg(x.stage, jsonb_strip_nulls(jsonb_build_object('ar', nullif(btrim(x.title ->> 'ar'), ''), 'en', nullif(btrim(x.title ->> 'en'), ''))))
                FROM (SELECT stage, title FROM s UNION ALL SELECT 'open', g -> 'start' -> 'title') x
                WHERE coalesce(btrim(x.title ->> 'ar'), '') <> '' OR coalesce(btrim(x.title ->> 'en'), '') <> ''), '{}'))
    || (SELECT jsonb_object_agg(b.key, coalesce((SELECT (r ->> b.key)::boolean FROM s WHERE s.stage = b.stage), b.usual)) FROM b)
$$;

-- ---------------------------------------------------------------------------
-- 2. What is known about a report
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.flow_facts(p_subject text, p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  f jsonb;
BEGIN
  IF p_subject = 'order' THEN
    SELECT jsonb_build_object('subject', 'order', 'status', w.status, 'trade', w.breakdown_type, 'priority', w.priority, 'type', w.type,
      'department', m.department, 'factory', m.factory_code, 'machine', w.machine_id, 'machine_name', m.code || ' · ' || m.name, 'code', w.code, 'title', w.title, 'details', w.description,
      'requester', w.reported_by, 'technician', w.assigned_to_technician_id, 'shift', private.cairo_shift_at(w.created_at),
      'minutes', round(extract(epoch FROM coalesce(w.completed_at, now()) - coalesce(w.down_since, w.created_at)) / 60)::int,
      'repeats', (SELECT count(*) FROM public.work_orders o WHERE o.machine_id = w.machine_id AND o.type = 'breakdown' AND o.created_at > w.created_at - interval '30 days' AND o.created_at <= w.created_at),
      'by', (SELECT full_name FROM public.user_profiles WHERE id = w.reported_by))
    INTO f FROM public.work_orders w JOIN public.machines m ON m.id = w.machine_id WHERE w.id = p_id;
  ELSIF p_subject = 'internal_stop' THEN
    SELECT jsonb_build_object('subject', 'internal_stop', 'reason', s.reason, 'department', m.department, 'factory', m.factory_code, 'machine', s.machine_id,
      'machine_name', m.code || ' · ' || m.name, 'title', s.reason, 'requester', s.created_by,
      -- A stop logged by its shift says so itself.
      'shift', coalesce(s.shift, private.cairo_shift_at(s.started_at)),
      'minutes', round(extract(epoch FROM s.ended_at - s.started_at) / 60)::int,
      'by', (SELECT full_name FROM public.user_profiles WHERE id = s.created_by))
    INTO f FROM public.machine_internal_stops s JOIN public.machines m ON m.id = s.machine_id WHERE s.id = p_id;
  ELSIF p_subject = 'request' THEN
    SELECT jsonb_build_object('subject', 'request', 'kind', k.code, 'urgent', CASE WHEN q.urgent THEN 'yes' ELSE 'no' END, 'status', q.status,
      'department', q.department, 'factory', coalesce(m.factory_code, (SELECT d.factory_code FROM public.factory_departments d WHERE d.code = q.department)), 'machine', q.machine_id,
      'machine_name', coalesce(m.code || ' · ' || m.name, k.name_ar), 'code', q.code, 'title', q.title, 'details', q.description, 'requester', q.created_by, 'workshop', q.workshop_id,
      'minutes', round(extract(epoch FROM coalesce(q.closed_at, now()) - q.created_at) / 60)::int,
      'by', (SELECT full_name FROM public.user_profiles WHERE id = q.created_by))
    INTO f FROM public.requests q JOIN public.request_flows k ON k.id = q.flow_id LEFT JOIN public.machines m ON m.id = q.machine_id WHERE q.id = p_id;
  END IF;
  RETURN coalesce(f, '{}');
END $$;

-- A fact that is not known makes the question false.
CREATE OR REPLACE FUNCTION private.flow_test(f jsonb, t jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT coalesce(CASE t ->> 'op'
    WHEN 'in' THEN (t -> 'value') ? (f ->> (t ->> 'field'))
    WHEN '>=' THEN (f ->> (t ->> 'field'))::numeric >= (t ->> 'value')::numeric
    WHEN '<' THEN (f ->> (t ->> 'field'))::numeric < (t ->> 'value')::numeric END, false)
$$;
CREATE OR REPLACE FUNCTION private.flow_fill(p_text text, f jsonb)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT left(replace(replace(replace(replace(replace(replace(coalesce(p_text, ''),
    '{machine}', coalesce(f ->> 'machine_name', '')), '{title}', coalesce(f ->> 'title', '')), '{code}', coalesce(f ->> 'code', '')),
    '{by}', coalesce(f ->> 'by', '')), '{minutes}', coalesce(f ->> 'minutes', '')), '{reason}', coalesce(f ->> 'reason', '')), 500)
$$;

-- ---------------------------------------------------------------------------
-- 3. Who
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.is_tester(p_user uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.user_profiles u WHERE u.id = p_user AND u.is_active
                 AND (upper(u.role) = 'ADMIN' OR EXISTS (SELECT 1 FROM public.flow_testers t WHERE t.user_id = u.id)))
$$;
-- The factories a person works in: private.can_access_factory, for anybody.
CREATE OR REPLACE FUNCTION private.reaches_factory(u public.user_profiles, p_factory text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT p_factory IS NULL
    OR upper(private.effective_role(u.role)) IN ('ADMIN', 'SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER', 'TECHNICIAN', 'MAINTENANCE_TECH')
    OR EXISTS (SELECT 1 FROM public.user_factory_access a WHERE a.user_id = u.id AND a.factory_code = p_factory)
    OR (upper(private.effective_role(u.role)) = 'PLANT_MANAGER' AND u.department IS NULL AND NOT EXISTS (SELECT 1 FROM public.user_factory_access x WHERE x.user_id = u.id))
    OR EXISTS (SELECT 1 FROM public.factory_departments d WHERE d.factory_code = p_factory AND (d.code = u.department OR d.code = ANY (u.extra_departments)
         OR EXISTS (SELECT 1 FROM public.department_delegations dd WHERE dd.delegate_user_id = u.id AND dd.department = d.code AND dd.revoked_at IS NULL AND now() >= dd.starts_at AND now() < dd.ends_at)))
$$;
-- Is this person one of `w` ({who, roles, people}) for this report?
CREATE OR REPLACE FUNCTION private.flow_is(u public.user_profiles, w jsonb, f jsonb)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(private.reaches_factory(u, f ->> 'factory') AND CASE w ->> 'who'
    WHEN 'trade_supervisors' THEN upper(private.effective_role(u.role)) IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR')
      -- No speciality on an account means both trades; a fault with no trade yet is for both.
      AND (f ->> 'trade' IS NULL OR f ->> 'trade' NOT IN ('mechanical', 'electrical') OR lower(btrim(coalesce(u.specialty, ''))) IN (f ->> 'trade', 'both', ''))
    WHEN 'department_supervisors' THEN upper(private.effective_role(u.role)) = 'PRODUCTION_SUPERVISOR' AND private.user_owns_department(u.id, f ->> 'department')
    WHEN 'department_engineer' THEN EXISTS (SELECT 1 FROM public.department_engineers e WHERE e.user_id = u.id AND e.department = f ->> 'department')
    WHEN 'section_workshop' THEN EXISTS (SELECT 1 FROM public.workshop_members m JOIN public.workshop_departments d ON d.workshop_id = m.workshop_id
                                         WHERE m.user_id = u.id AND d.department = f ->> 'department')
    WHEN 'making_workshop' THEN EXISTS (SELECT 1 FROM public.workshop_members m JOIN public.workshops s ON s.id = m.workshop_id AND s.kind = 'making'
                                        WHERE m.user_id = u.id AND (f ->> 'workshop' IS NULL OR s.id::text = f ->> 'workshop'))
    WHEN 'requester' THEN u.id::text = f ->> 'requester'
    WHEN 'technician' THEN u.id::text = f ->> 'technician'
    WHEN 'people' THEN (w -> 'people') ? u.id::text
    WHEN 'roles' THEN (w -> 'roles') ? upper(u.role)
      AND (f ->> 'department' IS NULL OR upper(private.effective_role(u.role)) NOT IN ('OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER')
           OR private.user_owns_department(u.id, f ->> 'department'))
  END, false)
$$;
-- Is this one person among those asked? Without working out everybody else.
CREATE OR REPLACE FUNCTION private.flow_includes(p_user uuid, p_who jsonb, f jsonb, p_trial boolean)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.user_profiles u WHERE u.id = p_user AND u.is_active AND (NOT p_trial OR private.is_tester(u.id))
    AND (EXISTS (SELECT 1 FROM jsonb_array_elements(p_who) w WHERE private.flow_is(u, w, f))
         OR (upper(private.effective_role(u.role)) = 'MAINTENANCE_ENGINEER' AND EXISTS (SELECT 1 FROM jsonb_array_elements(p_who) w WHERE w ->> 'who' = 'trade_supervisors')
             AND NOT EXISTS (SELECT 1 FROM public.user_profiles x WHERE x.is_active AND private.flow_is(x, '{"who":"trade_supervisors"}', f)))))
$$;
CREATE OR REPLACE FUNCTION private.flow_people(p_who jsonb, f jsonb, p_trial boolean DEFAULT false)
RETURNS uuid[] LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v uuid[];
BEGIN
  SELECT array_agg(u.id) INTO v FROM public.user_profiles u
  WHERE u.is_active AND EXISTS (SELECT 1 FROM jsonb_array_elements(p_who) w WHERE private.flow_is(u, w, f));
  -- A trade with nobody in it: the maintenance engineers stand in, so no fault goes unannounced.
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_who) w WHERE w ->> 'who' = 'trade_supervisors')
     AND NOT EXISTS (SELECT 1 FROM public.user_profiles u WHERE u.is_active AND private.flow_is(u, '{"who":"trade_supervisors"}', f)) THEN
    SELECT v || array_agg(u.id) INTO v FROM public.user_profiles u
    WHERE u.is_active AND upper(private.effective_role(u.role)) = 'MAINTENANCE_ENGINEER' AND u.id <> ALL (coalesce(v, '{}'));
  END IF;
  -- On trial nobody hears of it but the people trying it.
  IF p_trial THEN SELECT array_agg(x) INTO v FROM unnest(v) x WHERE private.is_tester(x); END IF;
  RETURN coalesce(v, '{}');
END $$;

-- ---------------------------------------------------------------------------
-- 4. Going through a drawing
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.flow_note(p_run uuid, p_what text, p_node text, p_info jsonb DEFAULT '{}', p_by uuid DEFAULT NULL)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO '' AS $$
  INSERT INTO public.flow_log (run_id, what, node, info, by_user)
  VALUES (p_run, p_what, p_node, p_info, (SELECT id FROM public.user_profiles WHERE id = p_by))
$$;

CREATE OR REPLACE FUNCTION private.flow_tell(r public.flow_runs, f jsonb, p_people uuid[], p_kind text, p_body text, p_whatsapp boolean DEFAULT false, p_task uuid DEFAULT NULL)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_count int;
BEGIN
  INSERT INTO public.notifications (user_id, kind, work_order_id, subject, subject_id, title, body, flow_run_id, flow_task_id, whatsapp)
  SELECT DISTINCT p, p_kind, CASE WHEN r.subject = 'order' THEN r.subject_id END, CASE WHEN r.subject <> 'order' THEN r.subject END, CASE WHEN r.subject <> 'order' THEN r.subject_id END,
         CASE WHEN r.is_trial THEN 'تجربة · ' ELSE '' END || coalesce(f ->> 'machine_name', f ->> 'code', ''), coalesce(p_body, ''),
         r.id, p_task, p_whatsapp AND NOT r.is_trial
  FROM unnest(p_people) p
  -- Whoever did the thing is not told about it, but is asked when it is their turn.
  WHERE p_task IS NOT NULL OR p IS DISTINCT FROM auth.uid();
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END $$;

CREATE OR REPLACE FUNCTION private.flow_act(r public.flow_runs, n jsonb, f jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  a jsonb := n -> 'act';
  v_to uuid[];
  v_msg text := a ->> 'msg';
  v_due jsonb;
  w public.work_orders;
BEGIN
  IF a ->> 'do' = 'notify' THEN
    v_to := private.flow_people(a -> 'to', f, r.is_trial);
    PERFORM private.flow_tell(r, f, v_to, CASE WHEN r.subject = 'order' AND v_msg IN ('new_order', 'done') THEN v_msg ELSE 'flow' END,
      CASE WHEN r.subject = 'order' AND v_msg IN ('new_order', 'done') THEN f ->> 'title' ELSE private.flow_fill(a -> 'text' ->> 'ar', f) END,
      coalesce((a ->> 'whatsapp')::boolean, false));
    PERFORM private.flow_note(r.id, 'notified', n ->> 'id', jsonb_build_object('people', to_jsonb(v_to)));
    IF r.subject = 'order' AND v_msg = 'new_order' THEN
      SELECT * INTO w FROM public.work_orders WHERE id = r.subject_id;
      -- Whoever was chosen is gone: a fault never goes unannounced.
      IF cardinality(v_to) = 0 THEN PERFORM private.notify_order(w, 'new_order'); END IF;
      -- With the report itself the WhatsApp message goes out at the end; one told later sends its own.
      IF coalesce((a ->> 'whatsapp')::boolean, false) AND NOT r.is_trial AND current_setting('cmms.new_order', true) IS DISTINCT FROM r.subject_id::text THEN
        PERFORM set_config('cmms.flow_told_later', 'on', true);
        BEGIN PERFORM private.whatsapp_order(w, 'new_order'); EXCEPTION WHEN others THEN RAISE WARNING 'whatsapp for order % not sent: %', w.id, SQLERRM; END;
        PERFORM set_config('cmms.flow_told_later', '', true);
        -- Another notice in the same moment is for its own people only.
        UPDATE public.notifications SET whatsapp = false WHERE work_order_id = w.id AND kind = 'new_order' AND whatsapp;
      END IF;
    END IF;
  ELSIF a ->> 'do' = 'priority' AND r.subject = 'order' THEN
    SELECT v.rules -> 'due_hours' INTO v_due FROM public.flow_runs m JOIN public.flow_versions v ON v.flow_id = m.flow_id AND v.number = m.version
    WHERE m.subject_id = r.subject_id AND m.main ORDER BY m.started_at DESC LIMIT 1;
    UPDATE public.work_orders SET priority = a ->> 'value', due_at = created_at + coalesce((v_due ->> (a ->> 'value'))::numeric, 24) * interval '1 hour', updated_at = now()
    WHERE id = r.subject_id AND priority <> a ->> 'value';
    PERFORM private.flow_note(r.id, 'priority', n ->> 'id', jsonb_build_object('value', a ->> 'value'));
  END IF;
END $$;

CREATE OR REPLACE FUNCTION private.flow_end(r public.flow_runs, p_result text, p_node text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  UPDATE public.flow_runs SET status = 'done', result = p_result, ended_at = now(), wait_node = NULL, wait_until = NULL WHERE id = r.id;
  UPDATE public.flow_tasks SET status = 'void' WHERE run_id = r.id AND status = 'waiting';
  PERFORM private.flow_note(r.id, 'ended', p_node, jsonb_build_object('result', p_result));
END $$;

-- Moves a run on as far as it can go by itself: to somebody's answer, a time to wait, the
-- next stage of the repair, or an end.
--   p_to      the stage the repair has just reached
--   p_quiet   the report came back to a place it had passed: what the system did there is not done twice
-- The repair may go past "assigned" and an optional test without stopping there. So what is
-- asked after such a stage is asked already ("ahead"), while notices after it wait for the
-- stage. Once an answer is there, or the repair has moved on, the run goes past the stage.
CREATE OR REPLACE FUNCTION private.flow_settle(p_run uuid, p_to text DEFAULT NULL, p_quiet boolean DEFAULT false)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  r public.flow_runs;
  g jsonb;
  f jsonb;
  n jsonb;
  t public.flow_tasks;
  v_kind text;
  v_at text;
  v_out text;
  v_to text := p_to;
  v_quiet boolean := p_quiet;
  v_here int;                 -- how far the repair itself is
  v_rank int;
  v_ahead boolean := false;
  v_through text;             -- the answered question that the run is going to, past the optional stages
  v_no boolean;               -- somebody has just refused; carried over steps in between
  v_refused text;             -- the question whose refusal brought the run back: not news to those who refused
  v_people uuid[];
BEGIN
  SELECT * INTO r FROM public.flow_runs WHERE id = p_run FOR UPDATE;
  IF NOT FOUND OR r.status <> 'open' THEN RETURN; END IF;
  SELECT graph INTO g FROM public.flow_versions WHERE flow_id = r.flow_id AND number = r.version;
  f := private.flow_facts(r.subject, r.subject_id);
  v_at := r.node;
  v_out := r.out;
  v_no := r.refused;
  v_here := CASE WHEN r.main AND r.subject = 'order' THEN private.stage_rank(f ->> 'status') END;

  FOR i IN 1..300 LOOP
    n := private.flow_next(g, v_at, v_out);
    IF n IS NULL THEN
      IF NOT v_ahead THEN PERFORM private.flow_end(r, 'none', v_at); END IF;
      RETURN;
    END IF;
    v_kind := n ->> 'kind';

    IF v_kind = 'condition' THEN
      v_at := n ->> 'id';
      v_out := CASE WHEN private.flow_test(f, n -> 'test') THEN 'yes' ELSE 'no' END;
      IF NOT v_ahead THEN PERFORM private.flow_note(r.id, 'condition', v_at, jsonb_build_object('out', v_out)); END IF;

    ELSIF v_kind = 'action' THEN
      IF NOT v_ahead AND NOT v_quiet THEN
        PERFORM private.flow_act(r, n, f);
        IF n -> 'act' ->> 'do' = 'priority' THEN f := private.flow_facts(r.subject, r.subject_id); END IF;
      END IF;
      v_at := n ->> 'id';
      v_out := 'done';

    ELSIF v_kind IN ('approval', 'task') THEN
      SELECT * INTO t FROM public.flow_tasks WHERE run_id = r.id AND node = n ->> 'id' AND pass = r.pass AND status <> 'void' AND NOT used;
      IF FOUND AND t.status = 'answered' THEN
        IF v_ahead THEN
          -- From where the run stands, this time for real.
          v_ahead := false;
          v_through := n ->> 'id';
          v_at := r.node;
          v_out := r.out;
          CONTINUE;
        END IF;
        UPDATE public.flow_tasks SET used = true WHERE id = t.id;
        v_through := NULL;
        v_at := n ->> 'id';
        v_out := t.answer;
        IF v_kind = 'approval' THEN v_no := v_out = 'no'; END IF;
      ELSE
        -- An optional stage reached when its place is already behind.
        IF v_to IN ('assigned', 'verified') THEN v_to := NULL; END IF;
        IF v_to IS NOT NULL THEN
          -- The repair has gone past this without an answer: it was never asked, or the admin moved it.
          UPDATE public.flow_tasks SET status = 'void' WHERE id = t.id;
          v_at := n ->> 'id';
          v_out := CASE v_kind WHEN 'approval' THEN 'yes' ELSE 'done' END;
          PERFORM private.flow_note(r.id, 'skipped', v_at);
          UPDATE public.flow_runs SET node = v_at, out = v_out WHERE id = r.id;
          CONTINUE;
        END IF;
        -- Asked on a way the report is no longer on: taken back.
        UPDATE public.flow_tasks SET status = 'void' WHERE run_id = r.id AND status = 'waiting' AND id IS DISTINCT FROM t.id;
        IF t.id IS NOT NULL THEN RETURN; END IF;
        v_people := private.flow_people(n -> 'who', f, r.is_trial);
        -- The technician is asked once there is one.
        IF cardinality(v_people) = 0 AND f ->> 'technician' IS NULL AND v_here < 2 AND n -> 'who' @> '[{"who":"technician"}]' THEN RETURN; END IF;
        INSERT INTO public.flow_tasks (run_id, node, pass, title_ar, title_en, due_at)
        VALUES (r.id, n ->> 'id', r.pass, private.flow_title(n, 'ar'), private.flow_title(n, 'en'), now() + (n ->> 'hours')::numeric * interval '1 hour') RETURNING * INTO t;
        PERFORM private.flow_note(r.id, 'asked', n ->> 'id', jsonb_build_object('people', to_jsonb(v_people)));
        -- Nobody fits: the admins can always answer, so they hear of it.
        IF cardinality(v_people) = 0 THEN SELECT coalesce(array_agg(id), '{}') INTO v_people FROM public.user_profiles WHERE is_active AND upper(role) = 'ADMIN'; END IF;
        IF v_refused IS DISTINCT FROM n ->> 'id' THEN
          PERFORM private.flow_tell(r, f, v_people, 'flow_task', private.flow_title(n, 'ar') || coalesce(': ' || nullif(private.flow_fill(n -> 'text' ->> 'ar', f), ''), ''), false, t.id);
        END IF;
        RETURN;
      END IF;

    ELSIF v_kind = 'wait' THEN
      IF r.wait_node IS DISTINCT FROM n ->> 'id' THEN
        UPDATE public.flow_runs SET wait_node = n ->> 'id', wait_until = now() + (n ->> 'hours')::numeric * interval '1 hour' WHERE id = r.id;
        PERFORM private.flow_note(r.id, 'waiting', n ->> 'id');
        RETURN;
      ELSIF r.wait_until > now() THEN RETURN; END IF;
      UPDATE public.flow_runs SET wait_node = NULL, wait_until = NULL WHERE id = r.id;
      r.wait_node := NULL;
      v_at := n ->> 'id';
      v_out := 'done';

    ELSIF v_kind = 'stage' THEN
      v_rank := private.stage_rank(n ->> 'stage');
      IF v_to IS NOT NULL THEN
        IF v_rank > private.stage_rank(v_to) THEN RETURN; END IF;
        PERFORM private.flow_note(r.id, CASE WHEN n ->> 'stage' = v_to THEN 'stage' ELSE 'skipped' END, n ->> 'id');
        IF n ->> 'stage' = v_to THEN v_to := NULL; END IF;
        v_no := false;
      ELSIF v_rank <= v_here AND NOT v_no THEN
        -- The repair is there already.
        PERFORM private.flow_note(r.id, 'stage', n ->> 'id');
      ELSIF v_rank <= v_here THEN
        -- A refusal sends the repair back to this stage.
        v_at := n ->> 'id';
        v_out := 'done';
        PERFORM private.flow_note(r.id, 'back', v_at);
        IF v_rank < v_here THEN
          UPDATE public.flow_runs SET node = v_at, out = v_out, refused = false WHERE id = r.id;
          PERFORM private.flow_send_back(r, n ->> 'stage');
          RETURN;      -- the change of status brings the run on from here
        END IF;
        -- Refused while the repair was still at it: whoever repairs is told why.
        t := private.flow_last_no(r.id);
        v_refused := t.node;
        v_no := false;
        UPDATE public.flow_tasks SET status = 'void' WHERE run_id = r.id AND status = 'waiting';
        PERFORM private.flow_tell(r, f, CASE WHEN f ->> 'technician' IS NOT NULL AND NOT r.is_trial THEN ARRAY[(f ->> 'technician')::uuid] ELSE private.flow_people('[{"who":"trade_supervisors"}]', f, r.is_trial) END,
          'flow', 'اترفض: ' || t.title_ar || coalesce(': ' || nullif(t.note, ''), ''));
        UPDATE public.flow_runs SET pass = pass + 1, node = v_at, out = v_out, refused = false WHERE id = r.id RETURNING * INTO r;
        v_quiet := true;
        CONTINUE;
      ELSIF private.stage_optional(n) THEN
        IF v_through IS NULL THEN v_ahead := true; ELSE PERFORM private.flow_note(r.id, 'skipped', n ->> 'id'); END IF;
      ELSE
        -- Waits for the repair. What was asked on a way the report is no longer on is taken back.
        UPDATE public.flow_tasks SET status = 'void' WHERE run_id = r.id AND status = 'waiting';
        RETURN;
      END IF;
      v_at := n ->> 'id';
      v_out := 'done';

    ELSE   -- an end
      IF v_ahead THEN RETURN; END IF;
      UPDATE public.flow_runs SET node = v_at, out = v_out WHERE id = r.id;
      PERFORM private.flow_end(r, coalesce(n ->> 'result', 'none'), n ->> 'id');
      IF r.main AND r.subject = 'order' AND n ->> 'result' = 'refused' AND v_here < 2 THEN PERFORM private.flow_refuse_order(r); END IF;
      RETURN;
    END IF;

    IF NOT v_ahead THEN UPDATE public.flow_runs SET node = v_at, out = v_out, refused = v_no WHERE id = r.id RETURNING * INTO r; END IF;
  END LOOP;
  PERFORM private.flow_note(r.id, 'error', v_at, '{"error": "too many steps"}');
END $$;

-- The last refusal of a run: whose it was and why.
CREATE OR REPLACE FUNCTION private.flow_last_no(p_run uuid)
RETURNS public.flow_tasks LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT * FROM public.flow_tasks WHERE run_id = p_run AND status = 'answered' AND answer = 'no' ORDER BY answered_at DESC LIMIT 1
$$;
CREATE OR REPLACE FUNCTION private.flow_order_event(p_wo public.work_orders, p_type text, p_new_status text, p_by uuid, p_info jsonb)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO '' AS $$
  INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
  VALUES (gen_random_uuid(), p_wo.id, p_type, coalesce(p_by, auth.uid(), p_wo.assigned_by_supervisor_id, p_wo.reported_by), now(), now(), p_wo.status, p_new_status, p_info)
$$;
-- A finished repair that was refused is open again, like rpc_reject_completion does it.
CREATE OR REPLACE FUNCTION private.flow_send_back(r public.flow_runs, p_stage text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  w public.work_orders;
  t public.flow_tasks := private.flow_last_no(r.id);
BEGIN
  SELECT * INTO w FROM public.work_orders WHERE id = r.subject_id FOR UPDATE;
  PERFORM private.flow_order_event(w, 'COMPLETION_REJECTED', p_stage, t.answered_by, jsonb_build_object('reason', coalesce(nullif(t.note, ''), t.title_ar), 'flow', true));
  UPDATE public.work_orders SET status = p_stage, review_note = coalesce(nullif(t.note, ''), t.title_ar), version = version + 1, updated_at = now() WHERE id = w.id;
END $$;
-- A report refused before the repair started is closed, and the machine is running again.
CREATE OR REPLACE FUNCTION private.flow_refuse_order(r public.flow_runs)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  w public.work_orders;
  t public.flow_tasks := private.flow_last_no(r.id);
BEGIN
  SELECT * INTO w FROM public.work_orders WHERE id = r.subject_id FOR UPDATE;
  PERFORM private.flow_order_event(w, 'FLOW_REFUSED', 'verifiedClosed', t.answered_by, jsonb_build_object('summary', coalesce(t.title_ar, ''), 'reason', t.note));
  PERFORM set_config('cmms.flow_override', 'refused', true);
  UPDATE public.work_orders SET status = 'verifiedClosed', completed_at = now(), closed_at = now(), closed_by = t.answered_by,
    review_note = coalesce(nullif(t.note, ''), t.title_ar),
    -- So that the reports say why nothing was repaired.
    actions_taken = coalesce(nullif(actions_taken, ''), 'البلاغ اترفض: ' || coalesce(nullif(t.note, ''), t.title_ar, '')), version = version + 1, updated_at = now() WHERE id = w.id;
  PERFORM set_config('cmms.flow_override', '', true);
  PERFORM private.flow_tell(r, private.flow_facts('order', w.id), ARRAY[w.reported_by], 'flow', 'البلاغ اترفض: ' || coalesce(nullif(t.note, ''), t.title_ar, ''));
END $$;

-- Which version a new report follows: the trial one on the trial machine, otherwise the confirmed one.
CREATE OR REPLACE FUNCTION private.flow_pick(p_flow public.flows, p_trial boolean)
RETURNS int LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT CASE WHEN p_trial THEN coalesce(p_flow.trial_version, p_flow.live_version) ELSE p_flow.live_version END
$$;
CREATE OR REPLACE FUNCTION private.flow_begin(p_flow public.flows, p_main boolean, p_subject_id uuid, p_trial boolean, p_quiet boolean DEFAULT false)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_version int := private.flow_pick(p_flow, p_trial);
  v_id uuid;
BEGIN
  IF v_version IS NULL THEN RETURN NULL; END IF;
  INSERT INTO public.flow_runs (flow_id, version, main, subject, subject_id, is_trial)
  VALUES (p_flow.id, v_version, p_main, p_flow.subject, p_subject_id, p_trial) RETURNING id INTO v_id;
  PERFORM private.flow_note(v_id, 'started', NULL, '{}', auth.uid());
  PERFORM private.flow_settle(v_id, NULL, p_quiet);
  RETURN v_id;
END $$;

-- The flows beside the main one that start from this event.
CREATE OR REPLACE FUNCTION private.flow_fire(p_event text, p_subject text, p_id uuid, p_trial boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  fl public.flows;
  s jsonb;
  v_department text;
BEGIN
  FOR fl IN SELECT * FROM public.flows WHERE key IS NULL AND (is_on OR (p_trial AND trial_version IS NOT NULL)) AND subject = p_subject LOOP
    BEGIN
      SELECT graph -> 'start' INTO s FROM public.flow_versions WHERE flow_id = fl.id AND number = private.flow_pick(fl, p_trial);
      CONTINUE WHEN s IS NULL OR s ->> 'event' <> p_event;
      IF jsonb_array_length(coalesce(s -> 'departments', '[]')) > 0 THEN
        v_department := private.flow_facts(p_subject, p_id) ->> 'department';
        CONTINUE WHEN NOT coalesce((s -> 'departments') ? v_department, false);
      END IF;
      PERFORM private.flow_begin(fl, false, p_id, p_trial);
    EXCEPTION WHEN others THEN
      RAISE WARNING 'flow % on % %: %', fl.name_ar, p_subject, p_id, SQLERRM;
    END;
  END LOOP;
END $$;

-- ---------------------------------------------------------------------------
-- 5. Fault reports
-- ---------------------------------------------------------------------------
ALTER TABLE public.machines ADD COLUMN IF NOT EXISTS is_trial boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION private.order_run(p_wo uuid)
RETURNS public.flow_runs LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT * FROM public.flow_runs WHERE subject_id = p_wo AND main ORDER BY started_at DESC, (status = 'open') DESC LIMIT 1
$$;
CREATE OR REPLACE FUNCTION private.live_rules()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce((SELECT v.rules FROM public.flows l JOIN public.flow_versions v ON v.flow_id = l.id AND v.number = l.live_version WHERE l.key = 'maintenance'), '{}')
$$;
-- What this order's own version insists on; an order without a run goes by the confirmed one.
CREATE OR REPLACE FUNCTION private.order_rules(p_wo uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce((SELECT v.rules FROM private.order_run(p_wo) r JOIN public.flow_versions v ON v.flow_id = r.flow_id AND v.number = r.version),
                  private.live_rules())
$$;
CREATE OR REPLACE FUNCTION private.order_rule(p_wo uuid, p_key text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce((private.order_rules(p_wo) ->> p_key)::boolean, true)
$$;

CREATE OR REPLACE FUNCTION private.on_trial_machine(p_machine text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce((SELECT is_trial FROM public.machines WHERE id = p_machine), false)
$$;

-- The question that stands between the order and this status; NULL = nothing. Only a question
-- that somebody has been asked holds a repair.
CREATE OR REPLACE FUNCTION private.flow_gate(p_wo uuid, p_status text)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  r public.flow_runs := private.order_run(p_wo);
  g jsonb;
  f jsonb;
  n jsonb;
  v_at text := r.node;
  v_out text := r.out;
BEGIN
  IF r.id IS NULL OR r.status <> 'open' THEN RETURN NULL; END IF;
  SELECT graph INTO g FROM public.flow_versions WHERE flow_id = r.flow_id AND number = r.version;
  f := private.flow_facts('order', p_wo);
  FOR i IN 1..300 LOOP
    n := private.flow_next(g, v_at, v_out);
    IF n IS NULL THEN RETURN NULL; END IF;
    v_at := n ->> 'id';
    CASE n ->> 'kind'
      WHEN 'condition' THEN v_out := CASE WHEN private.flow_test(f, n -> 'test') THEN 'yes' ELSE 'no' END;
      WHEN 'action' THEN v_out := 'done';
      WHEN 'approval', 'task' THEN
        RETURN (SELECT private.flow_title(n, 'ar') FROM public.flow_tasks WHERE run_id = r.id AND node = v_at AND pass = r.pass AND status = 'waiting');
      WHEN 'stage' THEN
        IF private.stage_rank(n ->> 'stage') >= private.stage_rank(p_status) THEN RETURN NULL; END IF;
        v_out := 'done';
      ELSE RETURN NULL;
    END CASE;
  END LOOP;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION private.hold_order_flow()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_rules jsonb;
  v_first text;
BEGIN
  IF NEW.status = OLD.status OR coalesce(current_setting('cmms.flow_override', true), '') <> '' THEN
    RETURN NEW;
  END IF;
  v_rules := private.order_rules(NEW.id);
  IF NEW.status = 'pendingParts' AND NOT coalesce((v_rules ->> 'allow_pending_parts')::boolean, true) THEN
    RAISE EXCEPTION 'FLOW: pending_parts_off' USING ERRCODE = 'P0001';
  END IF;
  IF NEW.status = 'completed' AND coalesce((v_rules ->> 'require_photo')::boolean, false)
     AND NOT EXISTS (SELECT 1 FROM public.work_order_attachments a WHERE a.work_order_id = NEW.id AND a.kind = 'photo') THEN
    RAISE EXCEPTION 'FLOW: photo_required' USING ERRCODE = 'P0001';
  END IF;
  IF NEW.status = 'verifiedClosed' AND OLD.status <> 'verified' AND NEW.type IN ('breakdown', 'corrective') AND v_rules ->> 'test_run' = 'required'
     -- Once the flow has no test any more, the apps do not offer one: an older report does not wait for it.
     AND private.live_rules() ->> 'test_run' <> 'off' THEN
    RAISE EXCEPTION 'FLOW: test_run_required' USING ERRCODE = 'P0001';
  END IF;
  IF private.stage_rank(NEW.status) > private.stage_rank(OLD.status) AND NEW.type IN ('breakdown', 'corrective') THEN
    -- A mistake in the drawing never holds a repair up; only a question nobody answered does.
    BEGIN
      v_first := private.flow_gate(NEW.id, NEW.status);
    EXCEPTION WHEN others THEN
      RAISE WARNING 'flow of order % not read: %', NEW.id, SQLERRM;
    END;
    IF v_first IS NOT NULL THEN RAISE EXCEPTION 'FLOW_APPROVAL_REQUIRED: %', v_first USING ERRCODE = 'P0001'; END IF;
  END IF;
  RETURN NEW;
END $$;

-- Puts an order's run where the order is: after the admin moved it by hand, when it came
-- back, or for an order older than its flow. Nothing it had passed is sent again.
CREATE OR REPLACE FUNCTION private.flow_place(p_wo uuid, p_status text, p_trial boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  r public.flow_runs := private.order_run(p_wo);
  g jsonb;
  v_node text;
BEGIN
  IF r.id IS NULL OR r.status <> 'open' THEN
    IF p_status = 'verifiedClosed' THEN RETURN; END IF;
    INSERT INTO public.flow_runs (flow_id, version, main, subject, subject_id, is_trial)
    SELECT l.id, private.flow_pick(l, p_trial), true, 'order', p_wo, p_trial FROM public.flows l WHERE l.key = 'maintenance' AND private.flow_pick(l, p_trial) IS NOT NULL
    RETURNING * INTO r;
    IF r.id IS NULL THEN RETURN; END IF;
    PERFORM private.flow_note(r.id, 'started', NULL, '{}', auth.uid());
  END IF;
  SELECT graph INTO g FROM public.flow_versions WHERE flow_id = r.flow_id AND number = r.version;
  -- The furthest stage of the drawing that the order has reached.
  SELECT n ->> 'id' INTO v_node FROM jsonb_array_elements(g -> 'nodes') n
  WHERE n ->> 'kind' = 'stage' AND private.stage_rank(n ->> 'stage') <= private.stage_rank(p_status) ORDER BY private.stage_rank(n ->> 'stage') DESC LIMIT 1;
  UPDATE public.flow_tasks SET status = 'void' WHERE run_id = r.id AND status = 'waiting';
  UPDATE public.flow_runs SET pass = pass + 1, node = v_node, out = 'done', refused = false, wait_node = NULL, wait_until = NULL WHERE id = r.id;
  PERFORM private.flow_note(r.id, 'placed', v_node);
  PERFORM private.flow_settle(r.id, NULL, true);
END $$;

-- Everything that happens around an order when it changes. Each part on its own, so that one
-- failing does not lose the others or the report.
CREATE OR REPLACE FUNCTION private.on_order_notify()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_trial boolean := private.on_trial_machine(NEW.machine_id);
  v_from int := CASE WHEN TG_OP = 'UPDATE' THEN private.stage_rank(OLD.status) END;
  v_rank int := private.stage_rank(NEW.status);
  v_by_hand boolean := coalesce(current_setting('cmms.flow_override', true), '') = 'on';
  v_override boolean := coalesce(current_setting('cmms.flow_override', true), '') <> '';   -- by hand, or refused by the flow itself
  v_kind text;
  v_moved boolean := TG_OP = 'UPDATE' AND NEW.status IS DISTINCT FROM OLD.status;
  v_run public.flow_runs;
  v_event text;
BEGIN
  IF NEW.type NOT IN ('breakdown', 'corrective') THEN RETURN NULL; END IF;
  IF TG_OP = 'INSERT' THEN
    IF v_rank < 3 THEN v_kind := 'new_order'; END IF;
  ELSIF v_from >= 3 AND v_rank < 3 THEN v_kind := 'came_back';
  ELSIF v_from < 3 AND v_rank >= 3 THEN v_kind := 'done';
  ELSIF v_rank < 3 AND NEW.breakdown_type IS DISTINCT FROM OLD.breakdown_type AND coalesce(OLD.breakdown_type, '') <> 'mechanical_electrical' THEN
    -- Also an order that had no trade yet, handed to one.
    v_kind := 'transferred';
  END IF;

  -- 1. The order's own flow.
  BEGIN
    IF TG_OP = 'INSERT' THEN
      PERFORM set_config('cmms.new_order', NEW.id::text, true);
      SELECT private.flow_begin(l, true, NEW.id, v_trial) IS NULL INTO v_moved FROM public.flows l WHERE l.key = 'maintenance';
      IF v_moved IS DISTINCT FROM false THEN RAISE EXCEPTION 'there is no confirmed flow'; END IF;
    ELSIF v_moved OR v_kind = 'transferred' THEN
      v_run := private.order_run(NEW.id);
      IF v_override OR v_rank < v_from OR v_kind = 'transferred' THEN
        PERFORM private.flow_place(NEW.id, NEW.status, v_trial);
      ELSIF v_rank > v_from THEN
        IF v_run.id IS NULL THEN PERFORM private.flow_place(NEW.id, OLD.status, v_trial); v_run := private.order_run(NEW.id); END IF;
        PERFORM private.flow_settle(v_run.id, NEW.status);
      END IF;
    END IF;
  EXCEPTION WHEN others THEN
    RAISE WARNING 'flow of order % stopped: %', NEW.id, SQLERRM;
    -- Without its flow the order is told about as it was before there were flows.
    IF v_kind IN ('new_order', 'done') THEN
      BEGIN PERFORM private.notify_order(NEW, v_kind); EXCEPTION WHEN others THEN RAISE WARNING 'order % not told: %', NEW.id, SQLERRM; END;
    END IF;
  END;

  -- A question that waits for the technician waits for the new one.
  IF TG_OP = 'UPDATE' AND NOT v_moved AND NEW.assigned_to_technician_id IS DISTINCT FROM OLD.assigned_to_technician_id AND NEW.assigned_to_technician_id IS NOT NULL THEN
    BEGIN
      PERFORM private.flow_tell(run, private.flow_facts('order', NEW.id), private.flow_people('[{"who":"technician"}]', private.flow_facts('order', NEW.id), run.is_trial), 'flow_task', t.title_ar, false, t.id)
      FROM public.flow_runs run JOIN public.flow_tasks t ON t.run_id = run.id AND t.status = 'waiting' JOIN public.flow_versions v ON v.flow_id = run.flow_id AND v.number = run.version
      WHERE run.subject_id = NEW.id AND run.status = 'open' AND private.flow_node(v.graph, t.node) -> 'who' @> '[{"who":"technician"}]';
    EXCEPTION WHEN others THEN RAISE WARNING 'order % not told: %', NEW.id, SQLERRM;
    END;
  END IF;

  -- 2. Handed over, back again, or finished by the admin's hand: always told, whatever the drawing.
  IF v_by_hand AND v_kind = 'done' THEN
    BEGIN PERFORM private.notify_order(NEW, v_kind); EXCEPTION WHEN others THEN RAISE WARNING 'order % not told: %', NEW.id, SQLERRM; END;
  ELSIF v_kind IN ('transferred', 'came_back') THEN
    BEGIN PERFORM private.notify_order(NEW, v_kind); EXCEPTION WHEN others THEN RAISE WARNING 'order % not told: %', NEW.id, SQLERRM; END;
    BEGIN PERFORM private.whatsapp_order(NEW, v_kind); EXCEPTION WHEN others THEN RAISE WARNING 'whatsapp for order % not sent: %', NEW.id, SQLERRM; END;
  END IF;

  -- 3. Flows beside it.
  IF NOT v_override THEN
    IF v_kind IS NOT NULL THEN
      PERFORM private.flow_fire(CASE v_kind WHEN 'new_order' THEN 'order_new' WHEN 'done' THEN 'order_done' WHEN 'came_back' THEN 'order_back' ELSE 'order_transferred' END, 'order', NEW.id, v_trial);
    END IF;
    IF TG_OP = 'UPDATE' AND NEW.status IS DISTINCT FROM OLD.status THEN
      v_event := CASE WHEN NEW.status = 'pendingParts' THEN 'order_hold' WHEN NEW.status = 'inProgress' AND v_from < 2 THEN 'order_started' WHEN NEW.status = 'verifiedClosed' THEN 'order_closed' END;
      IF v_event IS NOT NULL THEN PERFORM private.flow_fire(v_event, 'order', NEW.id, v_trial); END IF;
    END IF;
  END IF;
  RETURN NULL;
END $$;

DROP TRIGGER trg_order_notify ON public.work_orders;
CREATE TRIGGER trg_order_notify AFTER INSERT OR UPDATE OF status, breakdown_type, assigned_to_technician_id ON public.work_orders FOR EACH ROW EXECUTE FUNCTION private.on_order_notify();

-- As in 20261231000002, and on the trial machine nobody is told but the people trying it.
CREATE OR REPLACE FUNCTION private.notify_order(p_wo public.work_orders, p_kind text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  f jsonb := private.flow_facts('order', p_wo.id);
  v_trial boolean := private.on_trial_machine(p_wo.machine_id);
BEGIN
  INSERT INTO public.notifications (user_id, kind, work_order_id, title, body, whatsapp)
  SELECT p, p_kind, p_wo.id, CASE WHEN v_trial THEN 'تجربة · ' ELSE '' END || coalesce(f ->> 'machine_name', ''), coalesce(p_wo.title, ''), NOT v_trial
  FROM unnest(private.flow_people(CASE WHEN p_kind = 'done' THEN '[{"who":"department_supervisors"},{"who":"requester"}]'::jsonb ELSE '[{"who":"trade_supervisors"}]'::jsonb END, f, v_trial)) p
  WHERE p IS DISTINCT FROM auth.uid();
END $$;

-- The admin's extra numbers and the bell's people, except notices that are not for WhatsApp.
DO $$
DECLARE d text := pg_get_functiondef('private.whatsapp_order(public.work_orders, text)'::regprocedure);
BEGIN
  IF position('n.created_at = now()' IN d) = 0 OR position('IF NOT v.orders_enabled OR' IN d) = 0 THEN RAISE EXCEPTION 'whatsapp_order is not the expected version'; END IF;
  d := replace(d, 'n.created_at = now()', 'n.created_at = now() AND n.whatsapp');
  d := replace(d, 'IF NOT v.orders_enabled OR', 'IF NOT v.orders_enabled OR private.on_trial_machine(p_wo.machine_id) OR');
  -- The admin's numbers heard of the report when it was made.
  IF position('SELECT unnest(v.extra_numbers)) x' IN d) = 0 THEN RAISE EXCEPTION 'whatsapp_order is not the expected version'; END IF;
  d := replace(d, 'SELECT unnest(v.extra_numbers)) x', 'SELECT unnest(v.extra_numbers) WHERE current_setting(''cmms.flow_told_later'', true) IS DISTINCT FROM ''on'') x');
  EXECUTE d;
END $$;

-- The repair's own functions ask the order's version instead of one setting for everybody.
DO $$
DECLARE
  f text[];
  d text;
  o text;
BEGIN
  FOREACH f SLICE 1 IN ARRAY ARRAY[
    ['public.rpc_close_work_order', 'private.flow_flag(''reviewer_must_differ'')', 'private.order_rule(p_wo_id, ''reviewer_must_differ'')'],
    ['public.rpc_reject_completion', 'private.flow_flag(''reviewer_must_differ'')', 'private.order_rule(p_wo_id, ''reviewer_must_differ'')'],
    ['public.rpc_complete_work_order', 'private.flow_flag(''require_root_cause'')', 'private.order_rule(p_wo_id, ''require_root_cause'')'],
    ['public.rpc_complete_work_order', 'private.flow_flag(''require_failure_code'')', 'private.order_rule(p_wo_id, ''require_failure_code'')'],
    ['public.rpc_complete_specialty_track', 'private.flow_flag(''require_root_cause'')', 'private.order_rule(p_wo_id, ''require_root_cause'')'],
    ['public.rpc_complete_specialty_track', 'private.flow_flag(''require_failure_code'')', 'private.order_rule(p_wo_id, ''require_failure_code'')'],
    ['public.rpc_confirm_test_run', 'private.flow_text(''test_run'') = ''off''', 'private.order_rules(p_wo_id) ->> ''test_run'' = ''off'' AND private.live_rules() ->> ''test_run'' = ''off'''],
    ['public.rpc_transfer_order_trade', '  DELETE FROM public.work_order_approvals WHERE work_order_id = p_wo_id;' || chr(10), ''],
    ['public.rpc_admin_update_order', '  IF v_status = ''open'' THEN DELETE FROM public.work_order_approvals WHERE work_order_id = p_wo_id; END IF;' || chr(10), '']]
  LOOP
    SELECT pg_get_functiondef(p.oid) INTO STRICT d FROM pg_proc p WHERE p.oid = f[1]::regproc;
    IF position(f[2] IN d) = 0 THEN RAISE EXCEPTION '% is not the expected version (missing: %)', f[1], left(f[2], 80); END IF;
    EXECUTE replace(d, f[2], f[3]);
  END LOOP;
  -- Nothing may still read the old switches.
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO o FROM pg_proc p JOIN pg_namespace s ON s.oid = p.pronamespace
  WHERE s.nspname IN ('public', 'private') AND p.prokind = 'f' AND (p.prosrc LIKE '%flow_flag(%' OR p.prosrc LIKE '%flow_text(%' OR p.prosrc LIKE '%approval_steps_for%')
    AND p.proname NOT IN ('flow_flag', 'flow_text', 'auto_close_orders', 'rpc_order_approvals', 'rpc_approve_order_step', 'approval_steps_for');
  IF o IS NOT NULL THEN RAISE EXCEPTION 'still on the old path settings: %', o; END IF;
END $$;

CREATE OR REPLACE FUNCTION private.auto_close_orders()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_wo public.work_orders;
  v_hours int;
  v_count int := 0;
BEGIN
  FOR v_wo IN
    SELECT w.* FROM public.work_orders w
    WHERE w.status IN ('completed', 'verified') AND w.updated_at < now() - interval '1 hour'
      AND coalesce((private.order_rules(w.id) ->> 'auto_close_hours')::int, 0) > 0
      AND w.updated_at < now() - (private.order_rules(w.id) ->> 'auto_close_hours')::int * interval '1 hour'
      AND NOT EXISTS (SELECT 1 FROM public.work_order_specialty_tracks t WHERE t.work_order_id = w.id AND t.status <> 'completed')
    FOR UPDATE OF w SKIP LOCKED LIMIT 500
  LOOP
    BEGIN
      v_hours := (private.order_rules(v_wo.id) ->> 'auto_close_hours')::int;
      -- Orders still waiting for a required test or an answer are left alone.
      UPDATE public.work_orders SET status = 'verifiedClosed', closed_at = now(), version = version + 1, updated_at = now() WHERE id = v_wo.id;
      INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
      VALUES (gen_random_uuid(), v_wo.id, 'AUTO_CLOSED', coalesce(v_wo.assigned_by_supervisor_id, v_wo.reported_by), now(), now(), v_wo.status, 'verifiedClosed',
              jsonb_build_object('summary', 'اتقفل تلقائي بعد ' || v_hours || ' ساعة', 'auto', true));
      v_count := v_count + 1;
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
  END LOOP;
  RETURN v_count;
END $$;

-- The time each priority has comes from the version the new order will follow.
CREATE OR REPLACE FUNCTION public.set_default_work_order_due_at()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_hours numeric;
BEGIN
  IF NEW.due_at IS NULL THEN
    SELECT (v.rules -> 'due_hours' ->> lower(coalesce(NEW.priority, 'medium')))::numeric INTO v_hours
    FROM public.flows l JOIN public.flow_versions v ON v.flow_id = l.id AND v.number = private.flow_pick(l, private.on_trial_machine(NEW.machine_id)) WHERE l.key = 'maintenance';
    NEW.due_at := coalesce(NEW.created_at, now()) + coalesce(v_hours, 72) * interval '1 hour';
  END IF;
  RETURN NEW;
END $$;

-- ---------------------------------------------------------------------------
-- 6. Internal stops
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.on_stop_flow()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_trial boolean := private.on_trial_machine(NEW.machine_id);
BEGIN
  BEGIN
    PERFORM private.flow_begin(l, true, NEW.id, v_trial) FROM public.flows l WHERE l.key = 'internal_stop';
  EXCEPTION WHEN others THEN
    RAISE WARNING 'flow of stop % stopped: %', NEW.id, SQLERRM;
  END;
  PERFORM private.flow_fire('stop_new', 'internal_stop', NEW.id, v_trial);
  RETURN NULL;
END $$;
CREATE TRIGGER trg_stop_flow AFTER INSERT ON public.machine_internal_stops FOR EACH ROW EXECUTE FUNCTION private.on_stop_flow();

-- Requests keep the steps their kind has; flows start beside them. A kind on trial is seen by the admins only, so its flows are on trial too.
CREATE OR REPLACE FUNCTION private.on_request_flow()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_event text := CASE WHEN TG_OP = 'INSERT' THEN 'request_new' WHEN NEW.status = 'done' THEN 'request_done' WHEN NEW.status = 'rejected' THEN 'request_refused' END;
  r public.flow_runs;
BEGIN
  -- Called off or refused: nothing more is asked about it.
  IF NEW.status IN ('cancelled', 'rejected') THEN
    FOR r IN SELECT * FROM public.flow_runs WHERE subject_id = NEW.id AND subject = 'request' AND status = 'open' FOR UPDATE LOOP PERFORM private.flow_end(r, 'none', r.node); END LOOP;
  END IF;
  IF v_event IS NOT NULL THEN
    PERFORM private.flow_fire(v_event, 'request', NEW.id, coalesce(private.on_trial_machine(NEW.machine_id), false) OR EXISTS (SELECT 1 FROM public.request_flows k WHERE k.id = NEW.flow_id AND k.status = 'trial'));
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER trg_request_flow AFTER INSERT ON public.requests FOR EACH ROW EXECUTE FUNCTION private.on_request_flow();
CREATE TRIGGER trg_request_flow_done AFTER UPDATE OF status ON public.requests FOR EACH ROW WHEN (OLD.status IS DISTINCT FROM NEW.status) EXECUTE FUNCTION private.on_request_flow();

-- A subject that is deleted takes its runs along.
CREATE OR REPLACE FUNCTION private.forget_flow_runs()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  DELETE FROM public.flow_runs WHERE subject_id = OLD.id;
  RETURN NULL;
END $$;
CREATE TRIGGER trg_forget_flow_runs AFTER DELETE ON public.work_orders FOR EACH ROW EXECUTE FUNCTION private.forget_flow_runs();
CREATE TRIGGER trg_forget_flow_runs AFTER DELETE ON public.machine_internal_stops FOR EACH ROW EXECUTE FUNCTION private.forget_flow_runs();
CREATE TRIGGER trg_forget_flow_runs AFTER DELETE ON public.requests FOR EACH ROW EXECUTE FUNCTION private.forget_flow_runs();

-- ---------------------------------------------------------------------------
-- 7. Answers
-- ---------------------------------------------------------------------------
-- Is this question put to this person? Once the time ran out, also to those it was passed to.
CREATE OR REPLACE FUNCTION private.flow_asks(p_user uuid, t public.flow_tasks)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  r public.flow_runs;
  n jsonb;
  v_who jsonb;
BEGIN
  IF t.status <> 'waiting' THEN RETURN false; END IF;
  SELECT * INTO r FROM public.flow_runs WHERE id = t.run_id;
  SELECT private.flow_node(graph, t.node) INTO n FROM public.flow_versions WHERE flow_id = r.flow_id AND number = r.version;
  v_who := coalesce(n -> 'who', '[]') || CASE WHEN t.late AND n ->> 'late' = 'escalate' THEN coalesce(n -> 'late_to', '[]') ELSE '[]' END;
  RETURN private.flow_includes(p_user, v_who, private.flow_facts(r.subject, r.subject_id), r.is_trial)
    AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(t.votes) v WHERE v ->> 'by' = p_user::text);
END $$;
-- The admin may answer in anybody's place.
CREATE OR REPLACE FUNCTION private.may_answer(p_user uuid, t public.flow_tasks)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT t.status = 'waiting' AND (EXISTS (SELECT 1 FROM public.user_profiles WHERE id = p_user AND is_active AND upper(role) = 'ADMIN') OR private.flow_asks(p_user, t))
$$;
-- Was the signed-in person asked about this report? Then they may open it, also after
-- answering: as long as the account works, in their own factories, and a trial only as a tester.
CREATE OR REPLACE FUNCTION private.was_asked(p_subject text, p_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.flow_runs r JOIN public.notifications n ON n.flow_run_id = r.id AND n.user_id = auth.uid() AND n.flow_task_id IS NOT NULL
                 JOIN public.user_profiles u ON u.id = n.user_id AND u.is_active
                 WHERE r.subject_id = p_id AND r.subject = p_subject AND (NOT r.is_trial OR private.is_tester(u.id)) AND private.reaches_factory(u, private.flow_facts(r.subject, r.subject_id) ->> 'factory'))
$$;
-- The same for the list of fault reports, read once for a whole list. The rules on factories and on the trial machine stand beside it.
CREATE OR REPLACE FUNCTION private.my_asked_orders()
RETURNS SETOF uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT r.subject_id FROM public.notifications n JOIN public.flow_runs r ON r.id = n.flow_run_id AND r.subject = 'order' JOIN public.user_profiles u ON u.id = n.user_id AND u.is_active
  WHERE n.user_id = auth.uid() AND n.flow_task_id IS NOT NULL
$$;
-- A question that is answered or not asked any more leaves nobody's bell ringing.
CREATE OR REPLACE FUNCTION private.on_task_over()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  UPDATE public.notifications SET read_at = now() WHERE flow_task_id = NEW.id AND read_at IS NULL;
  RETURN NULL;
END $$;
CREATE TRIGGER trg_task_over AFTER UPDATE OF status ON public.flow_tasks FOR EACH ROW WHEN (OLD.status = 'waiting' AND NEW.status <> 'waiting') EXECUTE FUNCTION private.on_task_over();
-- Old notices are cleaned every night, but not that of a question still waiting.
DO $$ BEGIN
  PERFORM cron.schedule('cmms-clean-notifications', '40 2 * * *',
    $job$DELETE FROM public.notifications n WHERE n.created_at < now() - interval '30 days' AND NOT EXISTS (SELECT 1 FROM public.flow_tasks t WHERE t.id = n.flow_task_id AND t.status = 'waiting')$job$);
EXCEPTION WHEN others THEN
  RAISE WARNING 'pg_cron is not available (%). Old notices are not cleaned.', SQLERRM;
END $$;

-- The same answer again, from a weak connection: not a mistake, and not a second vote.
CREATE OR REPLACE FUNCTION private.flow_sent_twice(t public.flow_tasks, p_answer text, p_by uuid)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT p_by IS NOT NULL AND coalesce((t.status = 'answered' AND t.answer = p_answer AND t.answered_by = p_by)
    OR (t.status = 'waiting' AND p_answer = 'yes' AND EXISTS (SELECT 1 FROM jsonb_array_elements(t.votes) v WHERE v ->> 'by' = p_by::text)), false)
$$;

-- p_by NULL = the time ran out and the drawing says what that means.
CREATE OR REPLACE FUNCTION private.flow_answer(p_task uuid, p_answer text, p_note text, p_by uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  t public.flow_tasks;
  r public.flow_runs;
  w public.work_orders;
  n jsonb;
  f jsonb;
  v_note text := left(btrim(coalesce(p_note, '')), 1000);
  v_all boolean;
  v_alone boolean;
BEGIN
  SELECT run.* INTO r FROM public.flow_tasks k JOIN public.flow_runs run ON run.id = k.run_id WHERE k.id = p_task;
  -- The order first, then its run: the same order of locks as when the order itself moves.
  IF r.subject = 'order' THEN SELECT * INTO w FROM public.work_orders WHERE id = r.subject_id FOR UPDATE; END IF;
  SELECT * INTO r FROM public.flow_runs WHERE id = r.id FOR UPDATE;
  SELECT * INTO t FROM public.flow_tasks WHERE id = p_task FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: task' USING ERRCODE = 'P0002'; END IF;
  IF private.flow_sent_twice(t, p_answer, p_by) THEN RETURN; END IF;
  IF t.status <> 'waiting' OR r.status <> 'open' THEN RAISE EXCEPTION 'ILLEGAL_STATE: already_answered' USING ERRCODE = 'P0001'; END IF;
  SELECT private.flow_node(graph, t.node) INTO n FROM public.flow_versions WHERE flow_id = r.flow_id AND number = r.version;
  IF p_answer IS NULL OR n -> 'next' ->> p_answer IS NULL THEN RAISE EXCEPTION 'INVALID_ARGUMENT: answer' USING ERRCODE = 'P0001'; END IF;
  IF p_by IS NOT NULL AND v_note = '' AND (p_answer = 'no' OR coalesce((n ->> 'note_required')::boolean, false)) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: note_required' USING ERRCODE = 'P0001';
  END IF;

  IF n ->> 'kind' = 'approval' AND n ->> 'need' = 'all' AND p_answer = 'yes' AND p_by IS NOT NULL THEN
    f := private.flow_facts(r.subject, r.subject_id);
    t.votes := t.votes || jsonb_build_object('by', p_by, 'at', now(), 'note', v_note);
    -- A yes from every line of the list that has somebody in it. An admin's yes is enough, and that of whoever it was passed to when it was late.
    SELECT bool_and(cardinality(x.people) = 0 OR EXISTS (SELECT 1 FROM jsonb_array_elements(t.votes) v WHERE (v ->> 'by')::uuid = ANY (x.people))) INTO v_all
    FROM (SELECT private.flow_people(jsonb_build_array(l), f, r.is_trial) AS people FROM jsonb_array_elements(n -> 'who') l) x;
    v_alone := EXISTS (SELECT 1 FROM public.user_profiles WHERE id = p_by AND upper(role) = 'ADMIN')
      OR (t.late AND n ->> 'late' = 'escalate' AND private.flow_includes(p_by, n -> 'late_to', f, r.is_trial));
    IF NOT v_all AND NOT v_alone THEN
      UPDATE public.flow_tasks SET votes = t.votes WHERE id = t.id;
      PERFORM private.flow_note(r.id, 'answered', t.node, jsonb_build_object('answer', 'yes', 'note', v_note, 'part', true), p_by);
      RETURN;
    END IF;
  END IF;

  UPDATE public.flow_tasks SET status = 'answered', answer = p_answer, votes = t.votes, note = v_note, answered_by = p_by, answered_at = clock_timestamp() WHERE id = t.id;
  PERFORM private.flow_note(r.id, 'answered', t.node, jsonb_build_object('answer', p_answer, 'note', v_note), p_by);
  IF r.subject = 'order' THEN
    PERFORM private.flow_order_event(w, CASE WHEN p_answer = 'no' THEN 'STEP_REFUSED' ELSE 'STEP_APPROVED' END, w.status, p_by,
      jsonb_build_object('step_id', t.id, 'summary', t.title_ar, 'note', v_note, 'auto', p_by IS NULL));
    UPDATE public.work_orders SET updated_at = now(), version = version + 1 WHERE id = w.id;
  END IF;
  PERFORM private.flow_settle(r.id);
END $$;

CREATE OR REPLACE FUNCTION public.rpc_flow_answer(p_task_id uuid, p_answer text, p_note text DEFAULT '')
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  t public.flow_tasks;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT * INTO t FROM public.flow_tasks WHERE id = p_task_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: task' USING ERRCODE = 'P0002'; END IF;
  IF private.flow_sent_twice(t, p_answer, auth.uid()) THEN RETURN; END IF;
  IF t.status <> 'waiting' THEN RAISE EXCEPTION 'ILLEGAL_STATE: already_answered' USING ERRCODE = 'P0001'; END IF;
  IF NOT private.may_answer(auth.uid(), t) THEN RAISE EXCEPTION 'FORBIDDEN: this step is not yours' USING ERRCODE = '42501'; END IF;
  PERFORM private.flow_answer(p_task_id, p_answer, p_note, auth.uid());
END $$;

-- Whoever is asked about a report opens it, in the same factories and nowhere else.
CREATE POLICY wo_select_asked ON public.work_orders FOR SELECT TO authenticated USING (id IN (SELECT private.my_asked_orders()));
DO $$
DECLARE d text;
BEGIN
  d := pg_get_functiondef('private.can_view_work_order(uuid)'::regprocedure);
  IF position(E'        OR private.is_maintenance_lead()\n' IN d) = 0 THEN RAISE EXCEPTION 'can_view_work_order is not the expected version'; END IF;
  EXECUTE replace(d, E'        OR private.is_maintenance_lead()\n', E'        OR private.is_maintenance_lead()\n        OR private.was_asked(\'order\', w.id)\n');
  d := pg_get_functiondef('private.can_see_request(public.requests)'::regprocedure);
  IF position('p_request.created_by))))' IN d) = 0 THEN RAISE EXCEPTION 'can_see_request is not the expected version'; END IF;
  EXECUTE replace(d, 'p_request.created_by))))', 'p_request.created_by)))) OR private.was_asked(''request'', p_request.id)');
END $$;

-- May the signed-in person read about this report at all?
CREATE OR REPLACE FUNCTION private.can_see_flow_of(p_subject text, p_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT NOT private.must_change_password() AND (CASE p_subject
    WHEN 'order' THEN private.can_view_work_order(p_id)
    WHEN 'internal_stop' THEN private.is_admin() OR EXISTS (SELECT 1 FROM public.machine_internal_stops s WHERE s.id = p_id AND private.can_access_machine(s.machine_id)
           AND (s.created_by = auth.uid() OR upper(coalesce(private.current_app_role(), '')) IN ('PLANT_MANAGER', 'MAINTENANCE_ENGINEER') OR private.user_owns_department(auth.uid(), private.machine_department(s.machine_id))))
    WHEN 'request' THEN EXISTS (SELECT 1 FROM public.requests q WHERE q.id = p_id AND private.can_see_request(q))
    ELSE false END
    -- Somebody who is or was asked sees what they are asked about.
    OR private.was_asked(p_subject, p_id) OR EXISTS (SELECT 1 FROM public.flow_runs r JOIN public.flow_tasks t ON t.run_id = r.id WHERE r.subject_id = p_id AND r.subject = p_subject AND t.status = 'waiting' AND private.may_answer(auth.uid(), t)))
$$;

CREATE OR REPLACE FUNCTION private.flow_task_json(t public.flow_tasks, p_mine boolean DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT jsonb_build_object('id', t.id, 'node', t.node, 'kind', n ->> 'kind', 'title_ar', t.title_ar, 'title_en', t.title_en,
    'text_ar', private.flow_fill(n -> 'text' ->> 'ar', private.flow_facts(r.subject, r.subject_id)), 'text_en', private.flow_fill(n -> 'text' ->> 'en', private.flow_facts(r.subject, r.subject_id)),
    'status', t.status, 'answer', t.answer, 'note', t.note, 'note_required', coalesce((n ->> 'note_required')::boolean, false), 'who', n -> 'who',
    'answers', (SELECT coalesce(jsonb_agg(k), '[]') FROM jsonb_each_text(n -> 'next') e(k, v) WHERE v IS NOT NULL),
    'by', (SELECT full_name FROM public.user_profiles WHERE id = t.answered_by), 'at', t.answered_at, 'asked_at', t.created_at, 'due_at', t.due_at, 'late', t.late,
    'votes', (SELECT coalesce(jsonb_agg(jsonb_build_object('by', (SELECT full_name FROM public.user_profiles WHERE id = (v ->> 'by')::uuid), 'at', v -> 'at')), '[]') FROM jsonb_array_elements(t.votes) v),
    'mine', coalesce(p_mine, private.may_answer(auth.uid(), t)))
  FROM public.flow_runs r JOIN public.flow_versions v ON v.flow_id = r.flow_id AND v.number = r.version, LATERAL (SELECT private.flow_node(v.graph, t.node) AS n) x
  WHERE r.id = t.run_id
$$;

-- The flows one report is on, with what was asked and answered.
CREATE OR REPLACE FUNCTION public.rpc_flow_of(p_subject text, p_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('run_id', r.id, 'flow_ar', l.name_ar, 'flow_en', coalesce(nullif(l.name_en, ''), l.name_ar), 'version', r.version, 'main', r.main, 'trial', r.is_trial,
      'status', r.status, 'result', r.result, 'started_at', r.started_at, 'ended_at', r.ended_at,
      'tasks', (SELECT coalesce(jsonb_agg(private.flow_task_json(t) ORDER BY t.created_at), '[]') FROM public.flow_tasks t WHERE t.run_id = r.id AND t.status <> 'void')) ORDER BY r.main DESC, r.started_at), '[]')
  FROM public.flow_runs r JOIN public.flows l ON l.id = r.flow_id
  WHERE r.subject_id = p_id AND r.subject = p_subject AND private.can_see_flow_of(p_subject, p_id)
$$;

-- What waits for the signed-in person's answer.
CREATE OR REPLACE FUNCTION public.rpc_my_flow_tasks()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(jsonb_agg(private.flow_task_json(t, true) || jsonb_build_object('asked', EXISTS (SELECT 1 FROM public.notifications x WHERE x.flow_task_id = t.id AND x.user_id = auth.uid()) OR private.flow_asks(auth.uid(), t), 'subject', r.subject, 'subject_id', r.subject_id, 'trial', r.is_trial, 'flow_ar', l.name_ar, 'flow_en', coalesce(nullif(l.name_en, ''), l.name_ar),
      'about', private.flow_facts(r.subject, r.subject_id) - 'requester' - 'technician') ORDER BY t.due_at NULLS LAST, t.created_at), '[]')
  FROM public.flow_tasks t JOIN public.flow_runs r ON r.id = t.run_id AND r.status = 'open' JOIN public.flows l ON l.id = r.flow_id
  WHERE t.status = 'waiting' AND auth.uid() IS NOT NULL AND NOT private.must_change_password() AND private.may_answer(auth.uid(), t)
$$;

-- The same for the apps that know only "approval steps of an order".
DROP FUNCTION public.rpc_order_approvals(uuid);
CREATE FUNCTION public.rpc_order_approvals(p_wo_id uuid)
RETURNS TABLE (step_id uuid, name_ar text, name_en text, before_status text, roles text[], note_required boolean,
               approved_at timestamptz, approved_by_name text, note text, can_approve boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT t.id, t.title_ar, t.title_en,
         CASE WHEN private.stage_rank(w.status) >= 3 THEN 'verifiedClosed' WHEN private.stage_rank(w.status) = 2 THEN 'completed' ELSE 'inProgress' END,
         '{}'::text[], coalesce((n ->> 'note_required')::boolean, false),
         t.answered_at, CASE WHEN t.answer = 'no' THEN '✕ ' ELSE '' END || p.full_name, t.note,
         private.may_answer(auth.uid(), t) AND (n -> 'next') ?| ARRAY['yes', 'done']
  FROM public.work_orders w
  -- A report opened again after it was closed has a new main run: what was agreed to in the one before does not count for it.
  JOIN public.flow_runs r ON r.subject_id = w.id AND r.subject = 'order' AND (NOT r.main OR r.id = (private.order_run(w.id)).id)
  JOIN public.flow_versions v ON v.flow_id = r.flow_id AND v.number = r.version
  JOIN public.flow_tasks t ON t.run_id = r.id AND t.status <> 'void' AND t.pass = r.pass
  LEFT JOIN public.user_profiles p ON p.id = t.answered_by,
  LATERAL (SELECT private.flow_node(v.graph, t.node) AS n) x
  WHERE w.id = p_wo_id AND private.can_view_work_order(w.id) AND NOT private.must_change_password()
  ORDER BY t.created_at
$$;
CREATE OR REPLACE FUNCTION public.rpc_approve_order_step(p_wo_id uuid, p_step_id uuid, p_note text DEFAULT '')
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  t public.flow_tasks;
BEGIN
  SELECT k.* INTO t FROM public.flow_tasks k JOIN public.flow_runs r ON r.id = k.run_id AND r.subject_id = p_wo_id WHERE k.id = p_step_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: step' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.rpc_flow_answer(p_step_id, (SELECT CASE WHEN private.flow_node(v.graph, t.node) ->> 'kind' = 'task' THEN 'done' ELSE 'yes' END
    FROM public.flow_runs r JOIN public.flow_versions v ON v.flow_id = r.flow_id AND v.number = r.version WHERE r.id = t.run_id), p_note);
END $$;

-- ---------------------------------------------------------------------------
-- 8. The clock: waits that are over, answers that are late, reports nobody started
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.flow_tick()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  x record;
  n jsonb;
  f jsonb;
  v_count int := 0;
BEGIN
  FOR x IN SELECT r.id, r.subject, r.subject_id FROM public.flow_runs r WHERE r.status = 'open' AND r.wait_until <= now() LIMIT 500 LOOP
    BEGIN
      IF x.subject = 'order' THEN PERFORM 1 FROM public.work_orders WHERE id = x.subject_id FOR UPDATE SKIP LOCKED; CONTINUE WHEN NOT FOUND; END IF;
      PERFORM private.flow_settle(x.id);
      v_count := v_count + 1;
    EXCEPTION WHEN others THEN RAISE WARNING 'flow run %: %', x.id, SQLERRM;
    END;
  END LOOP;

  FOR x IN SELECT t.id AS task, t.node, r AS run, v.graph FROM public.flow_tasks t JOIN public.flow_runs r ON r.id = t.run_id AND r.status = 'open'
           JOIN public.flow_versions v ON v.flow_id = r.flow_id AND v.number = r.version
           WHERE t.status = 'waiting' AND NOT t.late AND t.due_at <= now() LIMIT 500 LOOP
    BEGIN
      n := private.flow_node(x.graph, x.node);
      -- The order, its run, the question: the same order of locks as everywhere. Whoever is at it now goes first.
      IF (x.run).subject = 'order' THEN PERFORM 1 FROM public.work_orders WHERE id = (x.run).subject_id FOR UPDATE SKIP LOCKED; CONTINUE WHEN NOT FOUND; END IF;
      PERFORM 1 FROM public.flow_runs WHERE id = (x.run).id AND status = 'open' FOR UPDATE SKIP LOCKED;
      CONTINUE WHEN NOT FOUND;
      UPDATE public.flow_tasks SET late = true WHERE id = x.task AND status = 'waiting' AND NOT late;
      CONTINUE WHEN NOT FOUND;
      PERFORM private.flow_note((x.run).id, 'late', x.node, jsonb_build_object('then', n ->> 'late'));
      IF n ->> 'late' IN ('yes', 'no', 'done') THEN
        PERFORM private.flow_answer(x.task, n ->> 'late', '', NULL);
      ELSE
        f := private.flow_facts((x.run).subject, (x.run).subject_id);
        PERFORM private.flow_tell(x.run, f, private.flow_people(CASE WHEN n ->> 'late' = 'escalate' THEN n -> 'late_to' ELSE n -> 'who' END, f, (x.run).is_trial),
          'flow_task', 'متأخر: ' || private.flow_title(n, 'ar'), false, x.task);
      END IF;
      v_count := v_count + 1;
    EXCEPTION WHEN others THEN RAISE WARNING 'flow task %: %', x.task, SQLERRM;
    END;
  END LOOP;

  -- Runs that are not where their report is: one that failed on the way, or a question that
  -- has come up since (an hour has passed, the priority was changed).
  FOR x IN SELECT r.id, w.id AS wo, w.status, w.stage, r.is_trial, coalesce((
             SELECT max(private.stage_rank(n.value ->> 'stage')) FROM public.flow_log g JOIN LATERAL jsonb_array_elements(v.graph -> 'nodes') n ON n.value ->> 'id' = g.node AND n.value ->> 'kind' = 'stage'
             WHERE g.run_id = r.id AND g.id >= coalesce((SELECT max(b.id) FROM public.flow_log b WHERE b.run_id = r.id AND b.what IN ('back', 'placed')), 0)), 0) AS reached
           FROM public.flow_runs r JOIN public.flow_versions v ON v.flow_id = r.flow_id AND v.number = r.version
           JOIN LATERAL (SELECT o.id, o.status, private.stage_rank(o.status) AS stage FROM public.work_orders o WHERE o.id = r.subject_id) w ON true
           WHERE r.status = 'open' AND r.main AND r.subject = 'order' AND v.graph @? '$.nodes[*] ? (@.kind == "approval" || @.kind == "task")'
           LIMIT 2000 LOOP
    BEGIN
      PERFORM 1 FROM public.work_orders WHERE id = x.wo AND status = x.status FOR UPDATE SKIP LOCKED;
      CONTINUE WHEN NOT FOUND;
      IF x.stage >= 2 AND x.reached < x.stage AND x.status <> 'verified' THEN PERFORM private.flow_place(x.wo, x.status, x.is_trial);
      ELSE PERFORM private.flow_settle(x.id); END IF;
    EXCEPTION WHEN others THEN RAISE WARNING 'flow run %: %', x.id, SQLERRM;
    END;
  END LOOP;

  -- Reports nobody started in the time the flow gives, and reports past their own time.
  FOR x IN
    SELECT l, w.id AS wo, m.is_trial FROM public.flows l
    JOIN public.work_orders w ON w.type IN ('breakdown', 'corrective') AND w.status IN ('open', 'assigned', 'inProgress', 'pendingParts')
    JOIN public.machines m ON m.id = w.machine_id
    JOIN public.flow_versions v ON v.flow_id = l.id AND v.number = private.flow_pick(l, m.is_trial),
    LATERAL (SELECT v.graph -> 'start' AS s, coalesce(w.down_since, w.created_at) AS since) y,
    LATERAL (SELECT CASE y.s ->> 'event' WHEN 'order_waiting' THEN CASE WHEN w.status IN ('open', 'assigned') THEN y.since + (y.s ->> 'hours')::numeric * interval '1 hour' END WHEN 'order_late' THEN w.due_at END AS at) z
    WHERE l.key IS NULL AND (l.is_on OR (m.is_trial AND l.trial_version IS NOT NULL)) AND l.subject = 'order' AND z.at <= now()
      -- Not for what was already late when the flow was put to work.
      AND z.at > CASE WHEN v.number = l.trial_version THEN v.created_at ELSE l.live_since END
      AND (jsonb_array_length(coalesce(y.s -> 'departments', '[]')) = 0 OR (y.s -> 'departments') ? m.department)
      AND NOT EXISTS (SELECT 1 FROM public.flow_runs r WHERE r.flow_id = l.id AND r.subject_id = w.id AND r.started_at >= y.since)
    LIMIT 500
  LOOP
    BEGIN
      PERFORM 1 FROM public.work_orders WHERE id = x.wo FOR UPDATE SKIP LOCKED;
      CONTINUE WHEN NOT FOUND;
      PERFORM private.flow_begin(x.l, false, x.wo, x.is_trial);
      v_count := v_count + 1;
    EXCEPTION WHEN others THEN RAISE WARNING 'flow % on order %: %', (x.l).name_ar, x.wo, SQLERRM;
    END;
  END LOOP;
  RETURN v_count;
END $$;
DO $$ BEGIN
  PERFORM cron.schedule('cmms-flow-tick', '* * * * *', 'SELECT private.flow_tick()');
EXCEPTION WHEN others THEN
  RAISE WARNING 'pg_cron is not available (%). Waits and late answers in flows do not move by themselves.', SQLERRM;
END $$;

-- ---------------------------------------------------------------------------
-- 9. Today's two paths, drawn, and the orders that are open now put on theirs
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION pg_temp.node(p_id text, p_kind text, p_next jsonb, p_more jsonb DEFAULT '{}')
RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('id', p_id, 'kind', p_kind, 'x', 0, 'y', 0, 'title', '{"ar":"","en":""}'::jsonb, 'next', p_next) || p_more
$$;
DO $$
DECLARE
  o_run public.flow_runs;
  o jsonb := coalesce(private.setting('order_flow')::jsonb, '{}');
  v_due jsonb := coalesce(private.setting('due_hours')::jsonb, '{"critical":4,"high":24,"medium":72,"low":168}');
  v_assign boolean := coalesce(private.setting('features')::jsonb ->> 'technician_assign', 'on') <> 'off';
  v_stages text[] := CASE WHEN v_assign THEN ARRAY['assigned'] ELSE '{}'::text[] END || ARRAY['inProgress', 'completed']
                     || CASE WHEN coalesce(o ->> 'test_run', 'optional') = 'off' THEN '{}'::text[] ELSE ARRAY['verified'] END || ARRAY['verifiedClosed'];
  v_nodes jsonb := '[]';
  v_next text := 'end';        -- built from the end backwards
  v_stage text;
  v_rules jsonb;
  s public.order_approval_steps;
  v_after text;
  v_id uuid;
  w public.work_orders;
  names jsonb := coalesce(o -> 'names', '{}');
BEGIN
  v_nodes := jsonb_build_array(pg_temp.node('end', 'end', '{}', '{"result":"none"}'));
  FOR i IN REVERSE cardinality(v_stages)..1 LOOP
    v_stage := v_stages[i];
    v_rules := CASE v_stage
      WHEN 'inProgress' THEN jsonb_build_object('allow_pending_parts', coalesce((o ->> 'allow_pending_parts')::boolean, true))
      WHEN 'completed' THEN jsonb_build_object('require_root_cause', coalesce((o ->> 'require_root_cause')::boolean, true), 'require_failure_code', coalesce((o ->> 'require_failure_code')::boolean, true),
                                               'require_photo', coalesce((o ->> 'require_photo')::boolean, false))
      WHEN 'verified' THEN jsonb_build_object('required', coalesce(o ->> 'test_run', 'optional') = 'required')
      WHEN 'verifiedClosed' THEN jsonb_build_object('reviewer_must_differ', coalesce((o ->> 'reviewer_must_differ')::boolean, true), 'auto_close_hours', coalesce((o ->> 'auto_close_hours')::int, 0))
      ELSE '{}' END;
    IF v_stage = 'completed' THEN
      v_nodes := v_nodes || pg_temp.node('told', 'action', jsonb_build_object('done', v_next), '{"act":{"do":"notify","to":[{"who":"department_supervisors"},{"who":"requester"}],"msg":"done","text":{"ar":"","en":""},"whatsapp":false}}');
      v_next := 'told';
    END IF;
    v_nodes := v_nodes || (pg_temp.node(v_stage, 'stage', jsonb_build_object('done', v_next), jsonb_build_object('stage', v_stage, 'rules', v_rules))
      || jsonb_build_object('title', jsonb_build_object('ar', coalesce(names -> v_stage ->> 'ar', ''), 'en', coalesce(names -> v_stage ->> 'en', ''))));
    v_next := v_stage;
    -- The approval steps added so far, each before its stage and behind its own conditions.
    FOR s IN SELECT * FROM public.order_approval_steps x WHERE x.is_active AND (x.order_types = '{}' OR x.order_types && ARRAY['breakdown', 'corrective'])
             AND CASE WHEN x.before_status = 'assigned' AND NOT v_assign THEN 'inProgress' ELSE x.before_status END = v_stage ORDER BY x.sort DESC, x.created_at DESC LOOP
      v_after := v_next;
      v_next := 'a' || left(replace(s.id::text, '-', ''), 10);
      v_nodes := v_nodes || (pg_temp.node(v_next, 'approval', jsonb_build_object('yes', v_after, 'no', NULL), jsonb_build_object('who', jsonb_build_array(jsonb_build_object('who', 'roles', 'roles', to_jsonb(s.roles))),
          'need', 'any', 'text', '{"ar":"","en":""}'::jsonb, 'note_required', s.note_required, 'hours', NULL, 'late', 'remind', 'late_to', '[]'::jsonb))
        || jsonb_build_object('title', jsonb_build_object('ar', s.name_ar, 'en', s.name_en)));
      IF s.departments <> '{}' THEN
        v_nodes := v_nodes || pg_temp.node(v_next || 'd', 'condition', jsonb_build_object('yes', v_next, 'no', v_after), jsonb_build_object('test', jsonb_build_object('field', 'department', 'op', 'in', 'value', to_jsonb(s.departments))));
        v_next := v_next || 'd';
      END IF;
      IF s.priorities <> '{}' THEN
        v_nodes := v_nodes || pg_temp.node(v_next || 'p', 'condition', jsonb_build_object('yes', v_next, 'no', v_after), jsonb_build_object('test', jsonb_build_object('field', 'priority', 'op', 'in', 'value', to_jsonb(s.priorities))));
        v_next := v_next || 'p';
      END IF;
      IF s.breakdown_types <> '{}' THEN
        v_nodes := v_nodes || pg_temp.node(v_next || 't', 'condition', jsonb_build_object('yes', v_next, 'no', v_after), jsonb_build_object('test', jsonb_build_object('field', 'trade', 'op', 'in', 'value', to_jsonb(s.breakdown_types))));
        v_next := v_next || 't';
      END IF;
    END LOOP;
  END LOOP;
  v_nodes := v_nodes || pg_temp.node('tell', 'action', jsonb_build_object('done', v_next), '{"act":{"do":"notify","to":[{"who":"trade_supervisors"}],"msg":"new_order","text":{"ar":"","en":""},"whatsapp":true}}');

  INSERT INTO public.flows (key, subject, name_ar, name_en, draft, live_version) VALUES ('maintenance', 'order', 'بلاغ الصيانة', 'Fault report',
    jsonb_build_object('start', jsonb_build_object('event', 'order_new', 'departments', '[]'::jsonb, 'due', v_due, 'x', 0, 'y', 0,
                         'title', jsonb_build_object('ar', coalesce(names -> 'open' ->> 'ar', ''), 'en', coalesce(names -> 'open' ->> 'en', ''))),
                       'first', 'tell', 'nodes', v_nodes), 1) RETURNING id INTO v_id;
  INSERT INTO public.flow_versions (flow_id, number, graph, rules, confirmed_at) SELECT id, 1, draft, private.flow_rules(draft), now() FROM public.flows WHERE id = v_id;

  INSERT INTO public.flows (key, subject, name_ar, name_en, draft, live_version) VALUES ('internal_stop', 'internal_stop', 'التوقف الداخلي', 'Internal stop',
    jsonb_build_object('start', '{"event":"stop_new","departments":[],"title":{"ar":"","en":""},"x":0,"y":0}'::jsonb, 'first', 'end', 'nodes', jsonb_build_array(pg_temp.node('end', 'end', '{}', '{"result":"none"}'))), 1) RETURNING id INTO v_id;
  INSERT INTO public.flow_versions (flow_id, number, graph, confirmed_at) SELECT id, 1, draft, now() FROM public.flows WHERE id = v_id;

  -- Open orders go on from where they are, with the approvals they already have.
  FOR w IN SELECT * FROM public.work_orders WHERE type IN ('breakdown', 'corrective') AND status <> 'verifiedClosed' LOOP
    PERFORM private.flow_place(w.id, w.status, false);
    SELECT * INTO o_run FROM private.order_run(w.id);
    UPDATE public.flow_tasks t SET status = 'answered', answer = 'yes', note = a.note, answered_by = (SELECT id FROM public.user_profiles WHERE id = a.approved_by), answered_at = a.approved_at
    FROM public.work_order_approvals a WHERE t.run_id = o_run.id AND t.status = 'waiting' AND a.work_order_id = w.id AND t.node = 'a' || left(replace(a.step_id::text, '-', ''), 10);
    -- An answer that came before its turn waits for it.
    INSERT INTO public.flow_tasks (run_id, node, pass, title_ar, title_en, status, answer, note, answered_by, answered_at)
    SELECT o_run.id, 'a' || left(replace(a.step_id::text, '-', ''), 10), o_run.pass, x.name_ar, x.name_en, 'answered', 'yes', a.note, (SELECT id FROM public.user_profiles WHERE id = a.approved_by), a.approved_at
    FROM public.work_order_approvals a JOIN public.order_approval_steps x ON x.id = a.step_id
    WHERE o_run.id IS NOT NULL AND a.work_order_id = w.id AND NOT EXISTS (SELECT 1 FROM public.flow_tasks t WHERE t.run_id = o_run.id AND t.node = 'a' || left(replace(a.step_id::text, '-', ''), 10) AND t.status <> 'void');
    PERFORM private.flow_settle(o_run.id, NULL, true);
  END LOOP;
  IF EXISTS (SELECT 1 FROM public.order_approval_steps WHERE is_active AND order_types && ARRAY['preventive', 'inspection']) THEN
    RAISE WARNING 'Approval steps for preventive and inspection orders are not carried over: flows are for fault reports.';
  END IF;
  -- Being put on a flow is not news.
  DELETE FROM public.notifications WHERE flow_run_id IS NOT NULL;
END $$;

-- The drawing is the only place these are set now.
DROP FUNCTION private.approval_steps_for(text, text, text, text);
DROP FUNCTION private.step_is_next(text, text);
DROP FUNCTION private.may_approve(text[], text);
DROP FUNCTION private.flow_flag(text);
DROP FUNCTION private.flow_text(text);
DROP TABLE public.work_order_approvals;
DROP TABLE public.order_approval_steps;

DO $$
DECLARE p regprocedure;
BEGIN
  FOR p IN SELECT f.oid::regprocedure FROM pg_proc f WHERE f.pronamespace = 'private'::regnamespace
           AND f.proname IN ('flow_note', 'flow_tell', 'flow_act', 'flow_end', 'flow_settle', 'flow_send_back', 'flow_refuse_order', 'flow_order_event', 'flow_last_no', 'flow_begin', 'flow_fire', 'flow_place', 'flow_gate',
                             'flow_answer', 'flow_tick', 'flow_facts', 'flow_people', 'flow_task_json', 'on_stop_flow', 'on_order_notify', 'notify_order', 'forget_flow_runs', 'auto_close_orders') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', p);
  END LOOP;
END $$;
REVOKE ALL ON FUNCTION public.rpc_flow_answer(uuid, text, text), public.rpc_flow_of(text, uuid), public.rpc_my_flow_tasks(), public.rpc_order_approvals(uuid), public.rpc_approve_order_step(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_flow_answer(uuid, text, text), public.rpc_flow_of(text, uuid), public.rpc_my_flow_tasks(), public.rpc_order_approvals(uuid), public.rpc_approve_order_step(uuid, uuid, text) TO authenticated;

NOTIFY pgrst, 'reload schema';
