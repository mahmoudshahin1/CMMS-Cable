-- =============================================================================
-- Drawing, trying, confirming and going back: what the admin does with flows.
--
--   save      keeps the drawing; nothing that runs changes
--   trial     the drawing becomes a version that only the trial machine follows
--   confirm   that version becomes what every new report follows
--   restore   an earlier confirmed version is followed again
--
-- The trial machine is a machine only the admins and the people they choose can see.
-- It is in no report.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. The trial machine
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.sees_trial()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$ SELECT private.is_tester(auth.uid()) $$;
DROP POLICY IF EXISTS trial_machine ON public.machines;
CREATE POLICY trial_machine ON public.machines AS RESTRICTIVE FOR SELECT TO authenticated USING (NOT is_trial OR (SELECT private.sees_trial()));

DO $$
DECLARE
  f text[];
  d text;
BEGIN
  FOREACH f SLICE 1 IN ARRAY ARRAY[
    ['private.my_machine_ids', 'WHERE m.factory_code IN (SELECT private.my_factory_codes())', 'WHERE m.factory_code IN (SELECT private.my_factory_codes()) AND (NOT m.is_trial OR private.sees_trial())'],
    ['private.can_access_machine', 'SELECT coalesce(private.can_access_factory(private.machine_factory(p_machine_id)), false)',
       'SELECT coalesce(private.can_access_factory(private.machine_factory(p_machine_id)), false) AND (NOT private.on_trial_machine(p_machine_id) OR private.sees_trial())'],
    ['private.can_see_request', 'my_asked_ids()) OR (', 'my_asked_ids()) OR ((NOT coalesce(private.on_trial_machine(p_request.machine_id), false) OR private.sees_trial()) AND '],
    -- It is in no report.
    ['private.report_machines', E'FROM public.machines m\n  WHERE CASE', E'FROM public.machines m\n  WHERE NOT m.is_trial AND CASE'],
    ['public.rpc_breakdown_report', 'JOIN public.machines m ON m.id = w.machine_id', 'JOIN public.machines m ON m.id = w.machine_id AND NOT m.is_trial'],
    ['public.rpc_shift_summary', 'JOIN public.machines m ON m.id = w.machine_id', 'JOIN public.machines m ON m.id = w.machine_id AND NOT m.is_trial'],
    ['public.rpc_machine_report', 'WHERE p_department IS NULL OR m.department = p_department', 'WHERE NOT m.is_trial AND (p_department IS NULL OR m.department = p_department)'],
    ['public.rpc_stop_events', 'JOIN public.machines m ON m.id = e.machine_id', 'JOIN public.machines m ON m.id = e.machine_id AND (NOT m.is_trial OR m.id = p_machine_id)'],
    ['private.people_on_orders', ') x GROUP BY x.user_id, x.id', ') x JOIN public.work_orders o ON o.id = x.id JOIN public.machines m ON m.id = o.machine_id AND NOT m.is_trial GROUP BY x.user_id, x.id'],
    ['private.pm_machines', 'SELECT m.id FROM public.machines m'||chr(10)||'  WHERE CASE', 'SELECT m.id FROM public.machines m'||chr(10)||'  WHERE NOT m.is_trial AND CASE'],
    ['public.rpc_stop_hours_daily', 'JOIN public.machines m ON m.id = h.machine_id', 'JOIN public.machines m ON m.id = h.machine_id AND NOT m.is_trial']]
  LOOP
    d := pg_get_functiondef(f[1]::regproc);
    IF position(f[2] IN d) = 0 THEN RAISE EXCEPTION '% is not the expected version (missing: %)', f[1], left(f[2], 80); END IF;
    EXECUTE replace(d, f[2], f[3]);
  END LOOP;
END $$;

-- Nor in the figures of the dashboards.
DO $$
DECLARE
  v record;
  t record;
  d text;
BEGIN
  PERFORM set_config('search_path', '', true);
  FOR v IN SELECT c.oid, c.relname, c.reloptions FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'v' LOOP
    d := pg_catalog.pg_get_viewdef(v.oid);
    CONTINUE WHEN d !~ 'public\.(machines|work_orders|machine_internal_stops|work_order_past_stops|downtime_logs)\M';
    FOR t IN SELECT k.refobjid, x.relname, string_agg('a.' || quote_ident(a.attname), ', ' ORDER BY a.attnum) AS cols   -- only the columns the view reads
             FROM pg_rewrite w JOIN pg_depend k ON k.objid = w.oid AND k.classid = 'pg_rewrite'::regclass AND k.refobjsubid > 0 JOIN pg_class x ON x.oid = k.refobjid
             JOIN pg_attribute a ON a.attrelid = k.refobjid AND a.attnum = k.refobjsubid
             WHERE w.ev_class = v.oid AND x.relname IN ('machines', 'work_orders', 'machine_internal_stops', 'work_order_past_stops', 'downtime_logs') GROUP BY 1, 2
             ORDER BY x.relname = 'machines' DESC LOOP   -- first, since what stands in for the others reads machines too
      -- A table keeps its alias, or gets its own name as one.
      d := regexp_replace(d, 'public\.' || t.relname || ' (m|w|wo|o|s|p|l|d|dl)\M', '<<here>> \1', 'g');
      d := regexp_replace(d, 'public\.' || t.relname || '\M', '<<here>> ' || t.relname, 'g');
      d := replace(d, '<<here>>', format('(SELECT %s FROM public.%I a WHERE %s)', t.cols, t.relname,
        CASE WHEN t.relname = 'machines' THEN 'NOT a.is_trial' ELSE 'a.machine_id <> ALL (ARRAY(SELECT x.id FROM public.machines x WHERE x.is_trial))' END));
    END LOOP;
    EXECUTE format('CREATE OR REPLACE VIEW public.%I %s AS %s', v.relname, CASE WHEN v.reloptions IS NULL THEN '' ELSE 'WITH (' || array_to_string(v.reloptions, ', ') || ')' END, d);
  END LOOP;
  PERFORM set_config('search_path', 'public', true);
END $$;

-- A role that a flow in use names is not deleted from under it.
CREATE OR REPLACE FUNCTION private.guard_flow_role()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v text;
BEGIN
  SELECT l.name_ar INTO v FROM public.flows l JOIN public.flow_versions x ON x.flow_id = l.id AND x.number IN (l.live_version, l.trial_version),
    jsonb_path_query(x.graph, '$.nodes[*].**.roles[*]') role WHERE role #>> '{}' = OLD.code LIMIT 1;
  IF FOUND THEN RAISE EXCEPTION 'VALIDATION: role_in_flow' USING ERRCODE = '22023'; END IF;
  RETURN OLD;
END $$;
CREATE TRIGGER trg_guard_flow_role BEFORE DELETE ON public.factory_roles FOR EACH ROW EXECUTE FUNCTION private.guard_flow_role();

-- ---------------------------------------------------------------------------
-- 2. The path's settings come from the drawing, and only from there
-- ---------------------------------------------------------------------------
-- app_settings.order_flow, due_hours and features.technician_assign stay as a copy for
-- the apps that read them.
DO $$
DECLARE d text := pg_get_functiondef('private.check_setting()'::regprocedure);
BEGIN
  IF position(E'  NEW.updated_at := now();\n' IN d) = 0 THEN RAISE EXCEPTION 'check_setting is not the expected version'; END IF;
  EXECUTE replace(d, E'  NEW.updated_at := now();\n', E'  NEW.updated_at := now();\n'
    || E'  IF auth.uid() IS NOT NULL AND current_setting(''cmms.flow_publish'', true) IS DISTINCT FROM ''on'' AND TG_OP = ''UPDATE'' THEN\n'
    || E'    IF NEW.key IN (''order_flow'', ''due_hours'') AND NEW.value::jsonb IS DISTINCT FROM OLD.value::jsonb THEN RAISE EXCEPTION ''VALIDATION: set_in_flow'' USING ERRCODE = ''22023''; END IF;\n'
    || E'    IF NEW.key = ''features'' THEN NEW.value := (NEW.value::jsonb || jsonb_build_object(''technician_assign'', OLD.value::jsonb -> ''technician_assign''))::text; END IF;\n'
    || E'  END IF;\n');
  d := pg_get_functiondef('private.log_setup_change()'::regprocedure);
  EXECUTE replace(d, 'IF NOT private.is_admin() THEN RETURN NULL; END IF;', 'IF NOT private.is_admin() OR current_setting(''cmms.flow_publish'', true) = ''on'' THEN RETURN NULL; END IF;');
END $$;

CREATE OR REPLACE FUNCTION private.flow_publish_rules()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v jsonb;
BEGIN
  SELECT x.rules INTO v FROM public.flows l JOIN public.flow_versions x ON x.flow_id = l.id AND x.number = l.live_version WHERE l.key = 'maintenance';
  PERFORM set_config('cmms.flow_publish', 'on', true);
  INSERT INTO public.app_settings (key, value) VALUES ('order_flow', (v - 'due_hours' - 'technician_assign')::text), ('due_hours', (v -> 'due_hours')::text)
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value WHERE app_settings.value::jsonb IS DISTINCT FROM EXCLUDED.value::jsonb;
  UPDATE public.app_settings SET value = (value::jsonb || jsonb_build_object('technician_assign', v -> 'technician_assign'))::text
  WHERE key = 'features' AND value::jsonb -> 'technician_assign' IS DISTINCT FROM v -> 'technician_assign';
  PERFORM set_config('cmms.flow_publish', '', true);
END $$;

-- ---------------------------------------------------------------------------
-- 3. What is wrong with a drawing
-- ---------------------------------------------------------------------------
-- The places of the cards are not part of what a flow does.
CREATE OR REPLACE FUNCTION private.flow_plain(g jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT jsonb_build_object('start', (g -> 'start') - 'x' - 'y', 'first', g -> 'first',
    'nodes', (SELECT coalesce(jsonb_agg(n - 'x' - 'y' ORDER BY n ->> 'id'), '[]') FROM jsonb_array_elements(g -> 'nodes') n))
$$;

-- What a yes/no question can be about, for each subject. 'number' fields compare, the others pick from a list.
CREATE OR REPLACE FUNCTION private.flow_fields(p_subject text)
RETURNS TABLE (field text, kind text) LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT v.field, v.kind FROM (VALUES ('order', 'trade', 'list'), ('order', 'priority', 'list'), ('order', 'department', 'list'), ('order', 'machine', 'list'), ('order', 'shift', 'list'),
    ('order', 'type', 'list'), ('order', 'minutes', 'number'), ('order', 'repeats', 'number'),
    ('internal_stop', 'reason', 'list'), ('internal_stop', 'department', 'list'), ('internal_stop', 'machine', 'list'), ('internal_stop', 'shift', 'list'), ('internal_stop', 'minutes', 'number'),
    ('request', 'kind', 'list'), ('request', 'urgent', 'list'), ('request', 'department', 'list'), ('request', 'machine', 'list')) v(subject, field, kind)
  WHERE v.subject = p_subject
$$;
CREATE OR REPLACE FUNCTION private.flow_events(p_subject text)
RETURNS text[] LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT CASE p_subject WHEN 'order' THEN ARRAY['order_new', 'order_started', 'order_hold', 'order_transferred', 'order_done', 'order_closed', 'order_back', 'order_waiting', 'order_late']
    WHEN 'internal_stop' THEN ARRAY['stop_new'] WHEN 'request' THEN ARRAY['request_new', 'request_done', 'request_refused'] ELSE '{}' END
$$;

CREATE OR REPLACE FUNCTION private.flow_who_problem(w jsonb, p_subject text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE
    WHEN jsonb_typeof(w) IS DISTINCT FROM 'object' OR coalesce(w ->> 'who', '') NOT IN ('trade_supervisors', 'department_supervisors', 'department_engineer', 'section_workshop', 'making_workshop', 'requester', 'technician', 'roles', 'people')
      OR (w ->> 'who' IN ('trade_supervisors', 'technician') AND p_subject <> 'order') THEN '["في اختيار مش مناسب للفلو ده", "One of the people does not fit this flow"]'::jsonb
    WHEN w ->> 'who' = 'roles' AND jsonb_array_length(coalesce(w -> 'roles', '[]')) = 0 THEN '["اختار الدور", "Choose the role"]'::jsonb
    WHEN w ->> 'who' = 'people' AND jsonb_array_length(coalesce(w -> 'people', '[]')) = 0 THEN '["اختار الشخص", "Choose the person"]'::jsonb
    WHEN w ->> 'who' = 'roles' AND EXISTS (SELECT 1 FROM jsonb_array_elements_text(w -> 'roles') x WHERE NOT EXISTS (SELECT 1 FROM public.factory_roles r WHERE r.code = x)) THEN '["في دور اتمسح من السيستم", "One of the roles no longer exists"]'::jsonb
    WHEN w ->> 'who' = 'people' AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(w -> 'people') x JOIN public.user_profiles u ON u.id::text = x AND u.is_active) THEN '["الناس المختارة حساباتهم واقفة", "The chosen accounts are switched off"]'::jsonb
  END
$$;

-- Is it a drawing at all? What is not is never saved.
CREATE OR REPLACE FUNCTION private.flow_readable(g jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT CASE WHEN jsonb_typeof(g -> 'nodes') IS DISTINCT FROM 'array' OR jsonb_typeof(g -> 'start') IS DISTINCT FROM 'object' OR octet_length(g::text) > 300000 OR jsonb_array_length(g -> 'nodes') > 60 THEN false
    ELSE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(g -> 'nodes') x WHERE jsonb_typeof(x) <> 'object' OR coalesce(x ->> 'id', '') !~ '^[A-Za-z0-9_-]{1,40}$'
        OR coalesce(x ->> 'kind', '') NOT IN ('stage', 'approval', 'task', 'condition', 'wait', 'action', 'end')
        OR length(coalesce(x -> 'title' ->> 'ar', '')) > 80 OR length(coalesce(x -> 'title' ->> 'en', '')) > 80 OR jsonb_typeof(coalesce(x -> 'next', '{}')) <> 'object'
        -- Lists are lists, so that nothing below reads a word as one.
        OR jsonb_typeof(coalesce(x -> 'who', '[]')) <> 'array' OR jsonb_typeof(coalesce(x -> 'late_to', '[]')) <> 'array' OR jsonb_typeof(coalesce(x -> 'act' -> 'to', '[]')) <> 'array'
        OR EXISTS (SELECT 1 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(x -> 'who') = 'array' THEN x -> 'who' ELSE '[]' END || CASE WHEN jsonb_typeof(x -> 'late_to') = 'array' THEN x -> 'late_to' ELSE '[]' END
                     || CASE WHEN jsonb_typeof(x -> 'act' -> 'to') = 'array' THEN x -> 'act' -> 'to' ELSE '[]' END) w
                   WHERE jsonb_typeof(w) <> 'object' OR jsonb_typeof(coalesce(w -> 'roles', '[]')) <> 'array' OR jsonb_typeof(coalesce(w -> 'people', '[]')) <> 'array'))
      AND (SELECT count(*) = count(DISTINCT x ->> 'id') FROM jsonb_array_elements(g -> 'nodes') x)
      AND jsonb_typeof(coalesce(g -> 'start' -> 'departments', '[]')) = 'array' END
$$;
CREATE OR REPLACE FUNCTION private.assert_flow_readable(g jsonb)
RETURNS void LANGUAGE plpgsql IMMUTABLE SET search_path TO '' AS $$
BEGIN
  IF private.flow_readable(g) IS NOT TRUE THEN RAISE EXCEPTION 'VALIDATION: flow_unreadable' USING ERRCODE = '22023'; END IF;
END $$;

-- Each problem: {node, stops, ar, en}. `stops` = it cannot be tried or confirmed like this.
CREATE OR REPLACE FUNCTION private.flow_problems(p_subject text, p_main boolean, g jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  out jsonb := '[]';
  s jsonb := g -> 'start';
  n jsonb;
  w jsonb;
  p jsonb;
  k record;
  v_kind text;
  v_ids text[];
  v_outs text[];
  v_steps text[];
  v_seen text[] := '{}';
  v_todo text[];
  v_state text[];
  v_rank int;
  v_to int;
  v_no boolean;
  v_bad text[] := '{}';
  v_told boolean := false;
  v_early text[] := '{}';
  v_order boolean := p_subject = 'order' AND p_main;
BEGIN
  IF NOT private.flow_readable(g) THEN
    RETURN '[{"node": null, "stops": true, "ar": "الرسمة فيها حاجة مش مفهومة. ارجع لآخر نسخة محفوظة", "en": "The drawing cannot be read. Go back to the last saved one"}]';
  END IF;
  SELECT array_agg(x ->> 'id') INTO v_ids FROM jsonb_array_elements(g -> 'nodes') x;

  IF NOT coalesce(s ->> 'event' = ANY (private.flow_events(p_subject)), false) OR (p_main AND s ->> 'event' <> (private.flow_events(p_subject))[1]) THEN
    out := out || '{"node": "start", "stops": true, "ar": "اختار الفلو يبدأ إمتى", "en": "Choose when the flow starts"}'::jsonb;
  END IF;
  IF s ->> 'event' = 'order_waiting' AND NOT coalesce((s ->> 'hours') ~ '^[0-9]+(\.[0-9]+)?$' AND (s ->> 'hours')::numeric BETWEEN 0.1 AND 720, false) THEN
    out := out || '{"node": "start", "stops": true, "ar": "اكتب بعد كام ساعة", "en": "Say after how many hours"}'::jsonb;
  END IF;
  IF v_order AND EXISTS (SELECT 1 FROM unnest(ARRAY['critical', 'high', 'medium', 'low']) x WHERE NOT coalesce(jsonb_typeof(s -> 'due' -> x) = 'number' AND (s -> 'due' ->> x)::numeric BETWEEN 0.25 AND 8760, false)) THEN
    out := out || '{"node": "start", "stops": true, "ar": "راجع المهلة لكل أولوية", "en": "Check the time each priority has"}'::jsonb;
  END IF;
  IF NOT coalesce(g ->> 'first' = ANY (v_ids), false) THEN
    out := out || '{"node": "start", "stops": true, "ar": "وصّل البداية بأول خطوة", "en": "Connect the start to the first step"}'::jsonb;
  END IF;

  FOR n IN SELECT * FROM jsonb_array_elements(g -> 'nodes') LOOP
    v_kind := n ->> 'kind';
    -- Exits
    v_outs := CASE v_kind WHEN 'approval' THEN ARRAY['yes'] WHEN 'condition' THEN ARRAY['yes', 'no'] WHEN 'end' THEN '{}' ELSE ARRAY['done'] END;
    FOR k IN SELECT x AS o FROM unnest(v_outs) x WHERE NOT coalesce(n -> 'next' ->> x = ANY (v_ids), false) LOOP
      out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'وصّل مخرج "' || CASE k.o WHEN 'yes' THEN CASE WHEN v_kind = 'approval' THEN 'وافق' ELSE 'أيوه' END WHEN 'no' THEN 'لأ' ELSE 'بعدها' END || '" بخطوة',
                                      'en', 'Connect the "' || CASE k.o WHEN 'yes' THEN CASE WHEN v_kind = 'approval' THEN 'Approved' ELSE 'Yes' END WHEN 'no' THEN 'No' ELSE 'Then' END || '" exit to a step');
    END LOOP;
    IF v_kind = 'approval' AND n -> 'next' ->> 'no' IS NOT NULL AND NOT n -> 'next' ->> 'no' = ANY (v_ids) THEN
      out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'وصّل مخرج "رفض" بخطوة', 'en', 'Connect the "Refused" exit to a step');
    END IF;

    IF v_kind IN ('approval', 'task') THEN
      IF jsonb_typeof(n -> 'who') IS DISTINCT FROM 'array' OR jsonb_array_length(n -> 'who') = 0 THEN
        out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', CASE v_kind WHEN 'approval' THEN 'اختار مين يوافق' ELSE 'اختار مين يعملها' END, 'en', CASE v_kind WHEN 'approval' THEN 'Choose who approves' ELSE 'Choose who does it' END);
      ELSE
        FOR w IN SELECT * FROM jsonb_array_elements(n -> 'who') LOOP
          p := private.flow_who_problem(w, p_subject);
          IF p IS NOT NULL THEN out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', p ->> 0, 'en', p ->> 1); END IF;
        END LOOP;
      END IF;
      IF n ->> 'hours' IS NOT NULL THEN
        IF NOT coalesce(jsonb_typeof(n -> 'hours') = 'number' AND (n ->> 'hours')::numeric BETWEEN 0.1 AND 8760, false) THEN
          out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'راجع عدد ساعات المهلة', 'en', 'Check the hours allowed');
        END IF;
        IF n ->> 'late' = 'escalate' THEN
          IF jsonb_array_length(coalesce(n -> 'late_to', '[]')) = 0 THEN out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'اختار تتصعّد لمين لو اتأخرت', 'en', 'Choose who it goes to when it is late'); END IF;
          FOR w IN SELECT * FROM jsonb_array_elements(coalesce(n -> 'late_to', '[]')) LOOP
            p := private.flow_who_problem(w, p_subject);
            IF p IS NOT NULL THEN out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', p ->> 0, 'en', p ->> 1); END IF;
          END LOOP;
        ELSIF coalesce(n ->> 'late', 'remind') <> 'remind' AND n -> 'next' ->> (n ->> 'late') IS NULL THEN
          out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'المخرج اللي هيمشي فيه لو اتأخرت مش موصّل', 'en', 'The exit it takes when late is not connected');
        END IF;
      END IF;
    ELSIF v_kind = 'condition' THEN
      SELECT * INTO k FROM private.flow_fields(p_subject) x WHERE x.field = n -> 'test' ->> 'field';
      IF NOT FOUND THEN out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'اختار السؤال عن إيه', 'en', 'Choose what the question is about');
      ELSIF k.kind = 'list' AND (n -> 'test' ->> 'op' IS DISTINCT FROM 'in' OR jsonb_typeof(n -> 'test' -> 'value') IS DISTINCT FROM 'array' OR jsonb_array_length(n -> 'test' -> 'value') = 0) THEN
        out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'اختار قيمة واحدة على الأقل', 'en', 'Choose at least one value');
      ELSIF k.kind = 'number' AND NOT coalesce(n -> 'test' ->> 'op' IN ('>=', '<') AND jsonb_typeof(n -> 'test' -> 'value') = 'number', false) THEN
        out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'اكتب الرقم', 'en', 'Type the number');
      END IF;
    ELSIF v_kind = 'wait' THEN
      IF NOT coalesce(jsonb_typeof(n -> 'hours') = 'number' AND (n ->> 'hours')::numeric BETWEEN 0.1 AND 8760, false) THEN
        out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'اكتب يستنى كام ساعة', 'en', 'Say how many hours to wait'); END IF;
      IF v_order THEN out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'الانتظار مينفعش جوه طريق التصليح نفسه. اعمل فلو جديد يبدأ لما البلاغ يستنى', 'en', 'A wait cannot be on the repair''s own path. Make another flow that starts when a report has waited'); END IF;
    ELSIF v_kind = 'action' THEN
      IF n -> 'act' ->> 'do' = 'notify' THEN
        IF jsonb_array_length(coalesce(n -> 'act' -> 'to', '[]')) = 0 THEN out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'اختار الإشعار يروح لمين', 'en', 'Choose who is told'); END IF;
        FOR w IN SELECT * FROM jsonb_array_elements(coalesce(n -> 'act' -> 'to', '[]')) LOOP
          p := private.flow_who_problem(w, p_subject);
          IF p IS NOT NULL THEN out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', p ->> 0, 'en', p ->> 1); END IF;
        END LOOP;
        IF (p_subject <> 'order' OR coalesce(n -> 'act' ->> 'msg', 'text') NOT IN ('new_order', 'done')) AND btrim(coalesce(n -> 'act' -> 'text' ->> 'ar', '')) = '' THEN
          out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'اكتب نص الإشعار', 'en', 'Write the notice'); END IF;
      ELSIF n -> 'act' ->> 'do' = 'priority' AND p_subject = 'order' THEN
        IF coalesce(n -> 'act' ->> 'value', '') NOT IN ('critical', 'high', 'medium', 'low') THEN out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'اختار الأولوية', 'en', 'Choose the priority'); END IF;
      ELSE out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'اختار السيستم يعمل إيه', 'en', 'Choose what the system does');
      END IF;
    ELSIF v_kind = 'stage' AND NOT v_order THEN
      out := out || jsonb_build_object('node', n ->> 'id', 'stops', true, 'ar', 'المرحلة دي بتاعة فلو بلاغ الصيانة بس', 'en', 'This stage belongs to the fault report''s flow only');
    END IF;
  END LOOP;

  IF v_order THEN
    FOR k IN SELECT x.stage, x.ar, x.en, x.must, (SELECT count(*) FROM jsonb_array_elements(g -> 'nodes') y WHERE y ->> 'kind' = 'stage' AND y ->> 'stage' = x.stage) AS n
             FROM (VALUES ('assigned', 'اتحدد فني', 'Assigned', false), ('inProgress', 'شغالين', 'In work', true), ('completed', 'اتصلح', 'Repaired', true), ('verified', 'الإنتاج جرّب', 'Tested', false), ('verifiedClosed', 'اتقفل', 'Closed', true)) x(stage, ar, en, must) LOOP
      IF k.n > 1 OR (k.must AND k.n = 0) THEN
        out := out || jsonb_build_object('node', NULL, 'stops', true, 'ar', 'مرحلة "' || k.ar || '" لازم تبقى موجودة مرة واحدة', 'en', 'The stage "' || k.en || '" has to be there once');
      END IF;
    END LOOP;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(g -> 'nodes') y WHERE y ->> 'kind' = 'stage' AND coalesce(private.stage_rank(y ->> 'stage'), 0) = 0) THEN
      out := out || '{"node": null, "stops": true, "ar": "في مرحلة مش معروفة", "en": "One of the stages is not known"}'::jsonb; END IF;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(g -> 'nodes') x WHERE x ->> 'kind' = 'end') THEN
    out := out || '{"node": null, "stops": true, "ar": "ضيف خطوة نهاية", "en": "Add an end"}'::jsonb; END IF;

  -- Walk every way there is. A state is a step, how far the repair is by then, and whether somebody has just refused.
  v_todo := CASE WHEN g ->> 'first' = ANY (v_ids) THEN ARRAY[g ->> 'first' || '|0|'] ELSE '{}' END;
  WHILE cardinality(v_todo) > 0 AND cardinality(v_seen) < 2000 LOOP
    v_state := string_to_array(v_todo[1], '|');
    IF v_todo[1] = ANY (v_seen) THEN v_todo := v_todo[2:]; CONTINUE; END IF;
    v_seen := v_seen || v_todo[1];
    v_todo := v_todo[2:];
    n := private.flow_node(g, v_state[1]);
    v_rank := v_state[2]::int;
    v_no := v_state[3] = 'no';
    IF v_order AND n ->> 'kind' = 'action' AND n -> 'act' ->> 'do' = 'notify' AND v_rank < 2 THEN v_told := true; END IF;
    IF v_order AND v_rank < 1 AND n ->> 'kind' IN ('approval', 'task') AND n -> 'who' @> '[{"who":"technician"}]' AND NOT n ->> 'id' = ANY (v_early) THEN v_early := v_early || (n ->> 'id'); END IF;
    IF v_order AND n ->> 'kind' = 'stage' THEN
      v_to := private.stage_rank(n ->> 'stage');
      IF v_to <= v_rank THEN
        -- Backwards: only a refused repair, and only to being worked on.
        IF NOT (v_no AND v_to = 2 AND v_rank IN (2, 3, 4)) THEN v_bad := v_bad || (n ->> 'id' || '|back'); END IF;
        CONTINUE;
      END IF;
      IF (v_to > 2 AND v_rank < 2) OR (v_to > 3 AND v_rank < 3) THEN v_bad := v_bad || (n ->> 'id' || '|jump'); CONTINUE; END IF;
      v_rank := v_to;
      v_no := false;
    END IF;
    IF v_order AND n ->> 'kind' = 'end' AND v_rank <> 5 AND NOT (n ->> 'result' = 'refused' AND v_no AND v_rank < 2) THEN v_bad := v_bad || (n ->> 'id' || '|end'); END IF;
    FOR k IN SELECT e.key, e.value FROM jsonb_each_text(coalesce(n -> 'next', '{}')) e WHERE e.value = ANY (v_ids) AND n ->> 'kind' <> 'end' LOOP
      v_todo := v_todo || (k.value || '|' || v_rank || '|' || CASE WHEN n ->> 'kind' = 'approval' THEN CASE k.key WHEN 'no' THEN 'no' ELSE '' END WHEN v_no THEN 'no' ELSE '' END);
    END LOOP;
  END LOOP;
  FOR k IN SELECT DISTINCT split_part(x, '|', 1) AS id, split_part(x, '|', 2) AS why FROM unnest(v_bad) x LOOP
    out := out || jsonb_build_object('node', k.id, 'stops', true,
      'ar', CASE k.why WHEN 'back' THEN 'الفلو بيرجع لمرحلة فاتت. الرجوع ينفع بس بعد رفض، ولمرحلة "شغالين"' WHEN 'jump' THEN 'في طريق بيوصل هنا وناط مرحلة قبلها' ELSE 'البلاغ ممكن يوصل للنهاية دي قبل ما يتصلح ويتقفل' END,
      'en', CASE k.why WHEN 'back' THEN 'The flow goes back to an earlier stage. That works only after a refusal, and only to "In work"' WHEN 'jump' THEN 'One way gets here without an earlier stage' ELSE 'A report can reach this end before it is repaired and closed' END);
  END LOOP;
  SELECT coalesce(array_agg(DISTINCT split_part(x, '|', 1)), '{}') INTO v_steps FROM unnest(v_seen) x;
  out := out || coalesce((SELECT jsonb_agg(jsonb_build_object('node', x, 'stops', false, 'ar', 'مفيش سهم بيوصل للخطوة دي', 'en', 'No arrow leads to this step')) FROM unnest(v_ids) x WHERE NOT x = ANY (v_steps)), '[]');
  out := out || coalesce((SELECT jsonb_agg(jsonb_build_object('node', x, 'stops', false, 'ar', 'في الوقت ده البلاغ لسه مالوش فني، فالفني مش هيتسأل غير لما يتحدد', 'en', 'The report has no technician yet here, so the technician is asked only once there is one')) FROM unnest(v_early) x), '[]');
  -- Somebody chosen by name who does not work in every factory.
  out := out || coalesce((SELECT jsonb_agg(DISTINCT jsonb_build_object('node', x ->> 'id', 'stops', false, 'ar', u.full_name || ' مش شايف بلاغات ' || fa.name_ar || '، فمش هتوصله', 'en', u.full_name || ' does not see the reports of ' || coalesce(fa.name_en, fa.name_ar) || ' and will not get them'))
    FROM jsonb_array_elements(g -> 'nodes') x, jsonb_path_query(x, '$.**.people[*]') pid JOIN public.user_profiles u ON u.id::text = pid #>> '{}' AND u.is_active, public.factories fa
    WHERE NOT private.reaches_factory(u, fa.code) AND EXISTS (SELECT 1 FROM public.factory_departments d JOIN public.machines m ON m.department = d.code AND NOT m.is_trial WHERE d.factory_code = fa.code
      AND (jsonb_array_length(coalesce(s -> 'departments', '[]')) = 0 OR (s -> 'departments') ? d.code))), '[]');
  -- A circle with nobody and no time in it would never stop.
  FOR k IN WITH RECURSIVE e AS (SELECT x ->> 'id' AS a, y.value AS b FROM jsonb_array_elements(g -> 'nodes') x, jsonb_each_text(coalesce(x -> 'next', '{}')) y WHERE x ->> 'kind' IN ('condition', 'action') AND y.value IS NOT NULL),
             r AS (SELECT a, b FROM e UNION SELECT r.a, e.b FROM r JOIN e ON e.a = r.b) SELECT DISTINCT a FROM r WHERE a = b LOOP
    out := out || jsonb_build_object('node', k.a, 'stops', true, 'ar', 'الخطوة دي في دايرة مش بتخلص', 'en', 'This step is in a circle that never ends');
  END LOOP;
  IF v_order AND g ->> 'first' = ANY (v_ids) AND NOT v_told THEN
    out := out || '{"node": "start", "stops": false, "ar": "محدش هيوصله خبر بالبلاغ الجديد. ضيف إشعار قبل التصليح", "en": "Nobody is told about a new report. Add a notice before the repair"}'::jsonb; END IF;
  RETURN out;
END $$;

-- ---------------------------------------------------------------------------
-- 4. A dry run on paper: made-up facts and answers, nothing is written
-- ---------------------------------------------------------------------------
-- p_answers: [{node, answer}] in the order they are given. Returns the steps passed and the one that is waiting.
CREATE OR REPLACE FUNCTION private.flow_rehearse(g jsonb, f jsonb, p_answers jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  n jsonb;
  v_at text;
  v_out text := 'done';
  v_steps jsonb := '[]';
  v_used int := 0;
BEGIN
  FOR i IN 1..200 LOOP
    n := private.flow_next(g, v_at, v_out);
    IF n IS NULL THEN RETURN jsonb_build_object('steps', v_steps, 'waits', NULL, 'ended', NULL); END IF;
    v_at := n ->> 'id';
    CASE n ->> 'kind'
      WHEN 'condition' THEN v_out := CASE WHEN private.flow_test(f, n -> 'test') THEN 'yes' ELSE 'no' END;
      WHEN 'approval', 'task' THEN
        IF p_answers -> v_used ->> 'node' IS DISTINCT FROM v_at THEN
          RETURN jsonb_build_object('steps', v_steps, 'waits', v_at, 'people', (SELECT coalesce(jsonb_agg(full_name ORDER BY full_name), '[]') FROM public.user_profiles WHERE id = ANY (private.flow_people(n -> 'who', f))));
        END IF;
        v_out := p_answers -> v_used ->> 'answer';
        v_used := v_used + 1;
      WHEN 'end' THEN RETURN jsonb_build_object('steps', v_steps || jsonb_build_object('node', v_at, 'out', ''), 'waits', NULL, 'ended', n ->> 'result');
      ELSE
        v_out := 'done';
        IF n -> 'act' ->> 'do' = 'priority' THEN f := f || jsonb_build_object('priority', n -> 'act' -> 'value'); END IF;
    END CASE;
    v_steps := v_steps || (jsonb_build_object('node', v_at, 'out', v_out)
      || CASE WHEN n -> 'act' ->> 'do' = 'notify' THEN jsonb_build_object('people', (SELECT coalesce(jsonb_agg(full_name ORDER BY full_name), '[]') FROM public.user_profiles WHERE id = ANY (private.flow_people(n -> 'act' -> 'to', f)))) ELSE '{}' END);
  END LOOP;
  RETURN jsonb_build_object('steps', v_steps, 'waits', NULL, 'ended', NULL);
END $$;

-- ---------------------------------------------------------------------------
-- 5. What the admin's pages call
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.assert_admin()
RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
END $$;
CREATE OR REPLACE FUNCTION private.the_flow(p_id uuid)
RETURNS public.flows LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE l public.flows;
BEGIN
  PERFORM private.assert_admin();
  SELECT * INTO l FROM public.flows WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: flow' USING ERRCODE = 'P0002'; END IF;
  RETURN l;
END $$;

CREATE OR REPLACE FUNCTION private.flow_row(l public.flows)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT jsonb_build_object('id', l.id, 'key', l.key, 'subject', l.subject, 'name_ar', l.name_ar, 'name_en', l.name_en, 'is_on', l.is_on, 'live_version', l.live_version, 'trial_version', l.trial_version,
    'start', l.draft -> 'start', 'steps', jsonb_array_length(l.draft -> 'nodes'), 'draft_at', l.draft_at, 'draft_by', (SELECT full_name FROM public.user_profiles WHERE id = l.draft_by),
    -- The drawing says something else than what runs (or is on trial).
    'changed', private.flow_plain(l.draft) IS DISTINCT FROM private.flow_plain((SELECT graph FROM public.flow_versions WHERE flow_id = l.id AND number = coalesce(l.trial_version, l.live_version))),
    'confirmed_at', (SELECT confirmed_at FROM public.flow_versions WHERE flow_id = l.id AND number = l.live_version),
    'trial_at', (SELECT created_at FROM public.flow_versions WHERE flow_id = l.id AND number = l.trial_version),
    'running', (SELECT count(*) FROM public.flow_runs WHERE flow_id = l.id AND status = 'open' AND NOT is_trial), 'finished', (SELECT count(*) FROM public.flow_runs WHERE flow_id = l.id AND status = 'done' AND NOT is_trial),
    'trial_runs', (SELECT count(*) FROM public.flow_runs WHERE flow_id = l.id AND version = l.trial_version AND is_trial), 'trial_finished', (SELECT count(*) FROM public.flow_runs WHERE flow_id = l.id AND version = l.trial_version AND is_trial AND status = 'done'),
    'late', (SELECT count(*) FROM public.flow_tasks t JOIN public.flow_runs r ON r.id = t.run_id WHERE r.flow_id = l.id AND t.status = 'waiting' AND t.due_at < now()))
$$;
CREATE OR REPLACE FUNCTION public.rpc_flows()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  PERFORM private.assert_admin();
  RETURN (SELECT coalesce(jsonb_agg(private.flow_row(l) ORDER BY (l.key = 'maintenance') DESC NULLS LAST, l.key IS NULL, l.created_at), '[]') FROM public.flows l);
END $$;
CREATE OR REPLACE FUNCTION public.rpc_flow(p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  PERFORM private.assert_admin();
  RETURN (SELECT private.flow_row(l) || jsonb_build_object('draft', l.draft, 'problems', private.flow_problems(l.subject, l.key IS NOT NULL, l.draft),
      'versions', (SELECT coalesce(jsonb_agg(jsonb_build_object('number', v.number, 'graph', v.graph, 'created_at', v.created_at, 'confirmed_at', v.confirmed_at,
                     'by', (SELECT full_name FROM public.user_profiles WHERE id = coalesce(v.confirmed_by, v.created_by)), 'runs', (SELECT count(*) FROM public.flow_runs r WHERE r.flow_id = v.flow_id AND r.version = v.number AND r.status = 'open')) ORDER BY v.number DESC), '[]')
                   FROM (SELECT * FROM public.flow_versions WHERE flow_id = l.id ORDER BY number DESC LIMIT 40) v),
      'trial', jsonb_build_object('machine', (SELECT jsonb_build_object('id', id, 'name', name, 'department', department) FROM public.machines WHERE is_trial LIMIT 1),
                                  'testers', (SELECT coalesce(jsonb_agg(user_id), '[]') FROM public.flow_testers)))
    FROM public.flows l WHERE l.id = p_id);
END $$;

CREATE OR REPLACE FUNCTION public.rpc_flow_create(p_name_ar text, p_name_en text, p_subject text, p_graph jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_id uuid;
BEGIN
  PERFORM private.assert_admin();
  IF cardinality(private.flow_events(p_subject)) = 0 OR coalesce(char_length(btrim(p_name_ar)), 0) NOT BETWEEN 2 AND 80 THEN RAISE EXCEPTION 'VALIDATION: flow_name' USING ERRCODE = '22023'; END IF;
  PERFORM private.assert_flow_readable(p_graph);
  INSERT INTO public.flows (subject, name_ar, name_en, draft, draft_by) VALUES (p_subject, btrim(p_name_ar), left(btrim(coalesce(p_name_en, '')), 80), p_graph, auth.uid()) RETURNING id INTO v_id;
  PERFORM private.admin_log(auth.uid(), 'flow.create', NULL, jsonb_build_object('what', btrim(p_name_ar)));
  RETURN v_id;
END $$;

-- p_seen: when the drawing that was opened had been saved; somebody else's later changes are not overwritten.
CREATE OR REPLACE FUNCTION public.rpc_flow_save(p_id uuid, p_name_ar text, p_name_en text, p_graph jsonb, p_seen timestamptz)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE l public.flows := private.the_flow(p_id);
BEGIN
  IF l.draft_at IS DISTINCT FROM p_seen THEN RAISE EXCEPTION 'CONFLICT: flow_changed_elsewhere' USING ERRCODE = '40001'; END IF;
  IF coalesce(char_length(btrim(p_name_ar)), 0) NOT BETWEEN 2 AND 80 THEN RAISE EXCEPTION 'VALIDATION: flow_name' USING ERRCODE = '22023'; END IF;
  PERFORM private.assert_flow_readable(p_graph);
  UPDATE public.flows SET name_ar = btrim(p_name_ar), name_en = left(btrim(coalesce(p_name_en, '')), 80), draft = p_graph, draft_at = clock_timestamp(), draft_by = auth.uid() WHERE id = p_id;
  -- The page saves by itself after each change: one line in the log for an hour of drawing.
  IF (private.flow_plain(l.draft) IS DISTINCT FROM private.flow_plain(p_graph) OR l.name_ar <> btrim(p_name_ar))
     AND NOT EXISTS (SELECT 1 FROM public.admin_audit_log a WHERE a.actor_id = auth.uid() AND a.action = 'flow.save' AND a.details ->> 'flow' = p_id::text AND a.created_at > now() - interval '1 hour') THEN
    PERFORM private.admin_log(auth.uid(), 'flow.save', NULL, jsonb_build_object('flow', p_id, 'what', btrim(p_name_ar), 'before', jsonb_build_object('steps', jsonb_array_length(l.draft -> 'nodes')), 'after', jsonb_build_object('steps', jsonb_array_length(p_graph -> 'nodes'))));
  END IF;
  RETURN public.rpc_flow(p_id);
END $$;

CREATE OR REPLACE FUNCTION public.rpc_flow_rehearse(p_graph jsonb, p_facts jsonb, p_answers jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  PERFORM private.assert_admin();
  RETURN private.flow_rehearse(p_graph, p_facts, p_answers);
END $$;

-- The trial machine: in a real department, so that its supervisors and engineer are the real ones.
CREATE OR REPLACE FUNCTION public.rpc_flow_trial_setup(p_department text, p_testers uuid[])
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  PERFORM private.assert_admin();
  IF NOT EXISTS (SELECT 1 FROM public.factory_departments WHERE code = p_department) THEN RAISE EXCEPTION 'VALIDATION: department_required' USING ERRCODE = '22023'; END IF;
  UPDATE public.machines SET department = p_department WHERE is_trial;
  IF NOT FOUND THEN INSERT INTO public.machines (id, code, name, department, is_trial) VALUES ('TRIAL-01', 'TRIAL-01', 'ماكينة التجربة', p_department, true); END IF;
  DELETE FROM public.flow_testers WHERE user_id <> ALL (coalesce(p_testers, '{}'));
  INSERT INTO public.flow_testers SELECT id FROM public.user_profiles WHERE id = ANY (p_testers) AND is_active ON CONFLICT DO NOTHING;
  PERFORM private.admin_log(auth.uid(), 'flow.trial_setup', NULL, jsonb_build_object('what', p_department, 'after', jsonb_build_object('testers', cardinality(coalesce(p_testers, '{}')))));
END $$;

-- Puts the saved drawing on the trial machine.
-- p_seen: the drawing the admin has on the page, so that somebody else's later one is not tried unseen.
CREATE OR REPLACE FUNCTION public.rpc_flow_trial(p_id uuid, p_seen timestamptz DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  l public.flows := private.the_flow(p_id);
  v_number int;
BEGIN
  IF p_seen IS NOT NULL AND p_seen <> l.draft_at THEN RAISE EXCEPTION 'CONFLICT: flow_changed_elsewhere' USING ERRCODE = '40001'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(private.flow_problems(l.subject, l.key IS NOT NULL, l.draft)) x WHERE (x ->> 'stops')::boolean) THEN RAISE EXCEPTION 'VALIDATION: flow_has_problems' USING ERRCODE = '22023'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.machines WHERE is_trial) THEN RAISE EXCEPTION 'VALIDATION: trial_machine' USING ERRCODE = '22023'; END IF;
  IF private.flow_plain(l.draft) = private.flow_plain((SELECT graph FROM public.flow_versions WHERE flow_id = p_id AND number = coalesce(l.trial_version, l.live_version))) THEN
    RAISE EXCEPTION 'VALIDATION: flow_same' USING ERRCODE = '22023'; END IF;
  SELECT coalesce(max(number), 0) + 1 INTO v_number FROM public.flow_versions WHERE flow_id = p_id;
  INSERT INTO public.flow_versions (flow_id, number, graph, rules, created_by)
  VALUES (p_id, v_number, l.draft, CASE WHEN l.key = 'maintenance' THEN private.flow_rules(l.draft) ELSE '{}' END, auth.uid());
  UPDATE public.flows SET trial_version = v_number WHERE id = p_id;
  PERFORM private.admin_log(auth.uid(), 'flow.trial', NULL, jsonb_build_object('what', l.name_ar, 'after', jsonb_build_object('version', v_number)));
  RETURN public.rpc_flow(p_id);
END $$;
CREATE OR REPLACE FUNCTION public.rpc_flow_trial_stop(p_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE l public.flows := private.the_flow(p_id);
BEGIN
  UPDATE public.flows SET trial_version = NULL WHERE id = p_id;
  IF l.trial_version IS NOT NULL THEN PERFORM private.admin_log(auth.uid(), 'flow.trial_stop', NULL, jsonb_build_object('what', l.name_ar, 'before', jsonb_build_object('version', l.trial_version))); END IF;
  RETURN public.rpc_flow(p_id);
END $$;

-- p_version: the one the admin saw on the button, so that a newer trial is not confirmed unseen.
CREATE OR REPLACE FUNCTION public.rpc_flow_confirm(p_id uuid, p_version int)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  l public.flows := private.the_flow(p_id);
  g jsonb;
BEGIN
  IF l.trial_version IS NULL THEN RAISE EXCEPTION 'VALIDATION: flow_not_on_trial' USING ERRCODE = '22023'; END IF;
  IF l.trial_version <> p_version THEN RAISE EXCEPTION 'CONFLICT: flow_changed_elsewhere' USING ERRCODE = '40001'; END IF;
  SELECT graph INTO g FROM public.flow_versions WHERE flow_id = p_id AND number = p_version;
  -- Checked again: a role or a person in it may be gone since.
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(private.flow_problems(l.subject, l.key IS NOT NULL, g)) x WHERE (x ->> 'stops')::boolean) THEN RAISE EXCEPTION 'VALIDATION: flow_has_problems' USING ERRCODE = '22023'; END IF;
  UPDATE public.flow_versions SET confirmed_by = auth.uid(), confirmed_at = now() WHERE flow_id = p_id AND number = p_version;
  UPDATE public.flows SET live_version = p_version, trial_version = NULL, is_on = true, live_since = now() WHERE id = p_id;
  IF l.key = 'maintenance' THEN PERFORM private.flow_publish_rules(); END IF;
  PERFORM private.admin_log(auth.uid(), 'flow.confirm', NULL, jsonb_build_object('what', l.name_ar, 'before', jsonb_build_object('version', l.live_version), 'after', jsonb_build_object('version', p_version)));
  RETURN public.rpc_flow(p_id);
END $$;

-- An earlier confirmed version again, for new reports from now on. Reports already on the way stay on theirs.
CREATE OR REPLACE FUNCTION public.rpc_flow_restore(p_id uuid, p_version int)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  l public.flows := private.the_flow(p_id);
  g jsonb;
BEGIN
  SELECT graph INTO g FROM public.flow_versions WHERE flow_id = p_id AND number = p_version AND confirmed_at IS NOT NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: version' USING ERRCODE = 'P0002'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(private.flow_problems(l.subject, l.key IS NOT NULL, g)) x WHERE (x ->> 'stops')::boolean) THEN RAISE EXCEPTION 'VALIDATION: flow_has_problems' USING ERRCODE = '22023'; END IF;
  UPDATE public.flows SET live_version = p_version, trial_version = NULL, live_since = now(), draft = g, draft_at = clock_timestamp(), draft_by = auth.uid() WHERE id = p_id;
  IF l.key = 'maintenance' THEN PERFORM private.flow_publish_rules(); END IF;
  PERFORM private.admin_log(auth.uid(), 'flow.restore', NULL, jsonb_build_object('what', l.name_ar, 'before', jsonb_build_object('version', l.live_version), 'after', jsonb_build_object('version', p_version)));
  RETURN public.rpc_flow(p_id);
END $$;

CREATE OR REPLACE FUNCTION public.rpc_flow_switch(p_id uuid, p_on boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE l public.flows := private.the_flow(p_id);
BEGIN
  IF l.key IS NOT NULL THEN RAISE EXCEPTION 'VALIDATION: flow_built_in' USING ERRCODE = '22023'; END IF;
  UPDATE public.flows SET is_on = p_on, live_since = CASE WHEN p_on AND NOT is_on THEN now() ELSE live_since END WHERE id = p_id;
  PERFORM private.admin_log(auth.uid(), CASE WHEN p_on THEN 'flow.on' ELSE 'flow.off' END, NULL, jsonb_build_object('what', l.name_ar));
END $$;
CREATE OR REPLACE FUNCTION public.rpc_flow_delete(p_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE l public.flows := private.the_flow(p_id);
BEGIN
  IF l.key IS NOT NULL THEN RAISE EXCEPTION 'VALIDATION: flow_built_in' USING ERRCODE = '22023'; END IF;
  -- One that has run is part of the history of its reports: it is switched off instead.
  IF l.live_version IS NOT NULL THEN RAISE EXCEPTION 'VALIDATION: flow_used' USING ERRCODE = '22023'; END IF;
  DELETE FROM public.flows WHERE id = p_id;
  PERFORM private.admin_log(auth.uid(), 'flow.delete', NULL, jsonb_build_object('what', l.name_ar, 'before', l.draft));
END $$;

-- Reports that went through a flow lately, newest first.
CREATE OR REPLACE FUNCTION public.rpc_flow_runs(p_id uuid, p_trial boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  PERFORM private.assert_admin();
  RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'version', r.version, 'subject', r.subject, 'subject_id', r.subject_id, 'status', r.status, 'result', r.result, 'started_at', r.started_at, 'ended_at', r.ended_at,
      'about', private.flow_facts(r.subject, r.subject_id) - 'requester' - 'technician',
      'waits_for', (SELECT jsonb_build_object('ar', t.title_ar, 'en', t.title_en, 'since', t.created_at, 'due_at', t.due_at) FROM public.flow_tasks t WHERE t.run_id = r.id AND t.status = 'waiting' LIMIT 1)) ORDER BY r.started_at DESC), '[]')
    FROM (SELECT * FROM public.flow_runs WHERE flow_id = p_id AND is_trial = p_trial ORDER BY started_at DESC LIMIT 100) r);
END $$;
CREATE OR REPLACE FUNCTION public.rpc_flow_run(p_run uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  PERFORM private.assert_admin();
  RETURN (SELECT jsonb_build_object('graph', v.graph, 'node', r.node, 'status', r.status,
      'log', (SELECT coalesce(jsonb_agg(jsonb_build_object('at', g.at, 'what', g.what, 'node', g.node, 'by', (SELECT full_name FROM public.user_profiles WHERE id = g.by_user),
                'info', g.info - 'people', 'people', (SELECT jsonb_agg(u.full_name ORDER BY u.full_name) FROM public.user_profiles u WHERE (g.info -> 'people') ? u.id::text)) ORDER BY g.id), '[]') FROM public.flow_log g WHERE g.run_id = r.id))
    FROM public.flow_runs r JOIN public.flow_versions v ON v.flow_id = r.flow_id AND v.number = r.version WHERE r.id = p_run);
END $$;

-- Takes the reports of the trial machine away.
CREATE OR REPLACE FUNCTION public.rpc_flow_trial_clear()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_id uuid;
  v_count int := 0;
  n int;
BEGIN
  PERFORM private.assert_admin();
  FOR v_id IN SELECT w.id FROM public.work_orders w JOIN public.machines m ON m.id = w.machine_id AND m.is_trial LOOP
    PERFORM public.rpc_admin_delete_order(v_id, 'تجربة فلو');
    v_count := v_count + 1;
  END LOOP;
  DELETE FROM public.machine_internal_stops s USING public.machines m WHERE m.id = s.machine_id AND m.is_trial;
  GET DIAGNOSTICS n = ROW_COUNT;
  v_count := v_count + n;
  DELETE FROM public.requests q USING public.machines m WHERE m.id = q.machine_id AND m.is_trial;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN v_count + n;
END $$;

DO $$
DECLARE p regprocedure;
BEGIN
  FOR p IN SELECT f.oid::regprocedure FROM pg_proc f WHERE f.pronamespace = 'public'::regnamespace AND f.proname IN ('rpc_flows', 'rpc_flow', 'rpc_flow_create', 'rpc_flow_save', 'rpc_flow_rehearse',
      'rpc_flow_trial_setup', 'rpc_flow_trial', 'rpc_flow_trial_stop', 'rpc_flow_confirm', 'rpc_flow_restore', 'rpc_flow_switch', 'rpc_flow_delete', 'rpc_flow_runs', 'rpc_flow_run', 'rpc_flow_trial_clear') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', p);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', p);
  END LOOP;
  FOR p IN SELECT f.oid::regprocedure FROM pg_proc f WHERE f.pronamespace = 'private'::regnamespace AND f.proname IN ('flow_publish_rules', 'flow_problems', 'flow_rehearse', 'flow_row', 'the_flow', 'flow_who_problem') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', p);
  END LOOP;
END $$;

NOTIFY pgrst, 'reload schema';
