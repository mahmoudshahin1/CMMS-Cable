-- =============================================================================
-- Preventive maintenance that runs by itself.
--
-- Taken from how SAP and Oracle plan maintenance, kept to what one factory needs:
--   a plan        what to do, on which machines, every how long (days, weeks, months
--                 and/or running hours), which parts it needs, who does it
--   a schedule    one next date for every machine of the plan
--   early order   the order is made some days before the date (SAP: call horizon)
--   next date     counted from when the work was really done, or kept on fixed dates
--                 (SAP: shift factor 100% / 0%)
--   one at a time the next order waits until the last one is done, so a late check
--                 does not pile up
--   follow-up     a failed check opens a repair order with what was found
--
-- Until now plans made orders only when somebody pressed a button.
-- Running hours are the hours the machine was not recorded as stopped; nobody types a meter.
-- =============================================================================

ALTER TABLE public.pm_templates
  ADD COLUMN IF NOT EXISTS machine_ids TEXT[] NOT NULL DEFAULT '{}',       -- empty = every machine of the department
  ADD COLUMN IF NOT EXISTS every_count INTEGER CHECK (every_count BETWEEN 1 AND 1000),
  ADD COLUMN IF NOT EXISTS every_unit TEXT NOT NULL DEFAULT 'day' CHECK (every_unit IN ('day', 'week', 'month')),
  ADD COLUMN IF NOT EXISTS run_hours NUMERIC CHECK (run_hours BETWEEN 1 AND 100000),
  ADD COLUMN IF NOT EXISTS starts_on DATE,
  ADD COLUMN IF NOT EXISTS from_completion BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS lead_days INTEGER NOT NULL DEFAULT 2 CHECK (lead_days BETWEEN 0 AND 60),
  ADD COLUMN IF NOT EXISTS priority TEXT NOT NULL DEFAULT 'medium' CHECK (priority IN ('low', 'medium', 'high', 'critical')),
  ADD COLUMN IF NOT EXISTS minutes INTEGER CHECK (minutes BETWEEN 1 AND 10000),
  ADD COLUMN IF NOT EXISTS technician_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS instructions TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS needs_stop BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS follow_up BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS created_by UUID DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS archived_at TIMESTAMPTZ;
-- A check with readings stays for the old orders; it is only left out of new ones.
ALTER TABLE public.pm_template_items ADD COLUMN IF NOT EXISTS archived_at TIMESTAMPTZ;

UPDATE public.pm_templates t SET machine_ids = ARRAY[t.machine_id], department = coalesce(t.department, (SELECT department FROM public.machines WHERE id = t.machine_id))
WHERE t.machine_id IS NOT NULL AND t.machine_ids = '{}';
UPDATE public.pm_templates SET every_count = frequency_days WHERE every_count IS NULL AND frequency_days IS NOT NULL;
-- Plans now run by themselves: one that never made an order waits until somebody looks at it and switches it on.
UPDATE public.pm_templates SET is_active = false WHERE last_generated_at IS NULL AND starts_on IS NULL
  AND NOT EXISTS (SELECT 1 FROM public.work_orders w WHERE w.pm_template_id = pm_templates.id);
UPDATE public.pm_templates SET starts_on = coalesce((last_generated_at AT TIME ZONE 'Africa/Cairo')::date + coalesce(every_count, 30), (now() AT TIME ZONE 'Africa/Cairo')::date) WHERE starts_on IS NULL;

CREATE TABLE IF NOT EXISTS public.pm_plan_parts (
  template_id UUID NOT NULL REFERENCES public.pm_templates(id) ON DELETE CASCADE,
  spare_part_id UUID NOT NULL REFERENCES public.spare_parts(id) ON DELETE CASCADE,
  quantity NUMERIC(12,2) NOT NULL CHECK (quantity > 0),
  PRIMARY KEY (template_id, spare_part_id)
);
CREATE INDEX IF NOT EXISTS idx_pm_plan_parts_part ON public.pm_plan_parts (spare_part_id);
CREATE TABLE IF NOT EXISTS public.pm_schedule (
  template_id UUID NOT NULL REFERENCES public.pm_templates(id) ON DELETE CASCADE,
  machine_id TEXT NOT NULL REFERENCES public.machines(id) ON DELETE CASCADE ON UPDATE CASCADE,
  next_due DATE NOT NULL,
  hours_from TIMESTAMPTZ NOT NULL DEFAULT now(),      -- running hours are counted from here
  last_done_at TIMESTAMPTZ,
  last_order_id UUID,
  PRIMARY KEY (template_id, machine_id)
);
CREATE INDEX IF NOT EXISTS idx_pm_schedule_due ON public.pm_schedule (next_due);
CREATE INDEX IF NOT EXISTS idx_pm_schedule_machine ON public.pm_schedule (machine_id);
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['pm_plan_parts', 'pm_schedule'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
    EXECUTE format('GRANT SELECT ON public.%I TO authenticated', t);
    EXECUTE format('GRANT ALL ON public.%I TO service_role', t);
    EXECUTE format('DROP POLICY IF EXISTS block_until_password_changed ON public.%I', t);
    EXECUTE format('CREATE POLICY block_until_password_changed ON public.%I AS RESTRICTIVE TO authenticated USING (NOT (SELECT private.must_change_password())) WITH CHECK (NOT private.must_change_password())', t);
  END LOOP;
END $$;
-- Whoever does the work sees which parts to bring.
DROP POLICY IF EXISTS pm_plan_parts_read ON public.pm_plan_parts;
CREATE POLICY pm_plan_parts_read ON public.pm_plan_parts FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS pm_schedule_read ON public.pm_schedule;
CREATE POLICY pm_schedule_read ON public.pm_schedule FOR SELECT TO authenticated USING (private.can_access_machine(machine_id));

-- Plans are saved whole through rpc_pm_save_plan, so a half-written plan cannot start making orders.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.pm_templates, public.pm_template_items FROM anon, authenticated;

-- ---------------------------------------------------------------------------
-- 1. Which machines, and when
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.pm_machines(p_plan public.pm_templates)
 RETURNS SETOF text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT m.id FROM public.machines m
  WHERE CASE WHEN cardinality(p_plan.machine_ids) > 0 THEN m.id = ANY (p_plan.machine_ids) ELSE m.department = p_plan.department END
$$;

CREATE OR REPLACE FUNCTION private.pm_step(p_plan public.pm_templates)
 RETURNS interval LANGUAGE sql IMMUTABLE SET search_path TO ''
AS $$ SELECT CASE p_plan.every_unit WHEN 'month' THEN make_interval(months => p_plan.every_count) WHEN 'week' THEN make_interval(weeks => p_plan.every_count) ELSE make_interval(days => p_plan.every_count) END $$;

-- Hours the machine was not recorded as stopped since a moment.
CREATE OR REPLACE FUNCTION private.machine_run_hours(p_machine text, p_since timestamptz)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT greatest(0, extract(epoch FROM now() - p_since) / 3600.0
    - coalesce((SELECT public.span_hours(range_agg(s.span * tstzrange(p_since, now()))) FROM public.v_machine_stops s
                WHERE s.machine_id = p_machine AND s.span && tstzrange(p_since, now())), 0))::numeric
$$;

-- One line for every machine of the plan; new machines of the department join, others leave.
CREATE OR REPLACE FUNCTION private.pm_sync(p_plan public.pm_templates)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  DELETE FROM public.pm_schedule s WHERE s.template_id = p_plan.id AND s.machine_id NOT IN (SELECT private.pm_machines(p_plan));
  INSERT INTO public.pm_schedule (template_id, machine_id, next_due)
  SELECT p_plan.id, m, greatest(coalesce(p_plan.starts_on, (now() AT TIME ZONE 'Africa/Cairo')::date), (now() AT TIME ZONE 'Africa/Cairo')::date)
  FROM private.pm_machines(p_plan) m ON CONFLICT DO NOTHING;
END $$;

-- ---------------------------------------------------------------------------
-- 2. Making the orders
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.pm_make_order(p_plan public.pm_templates, p_machine text, p_due date, p_actor uuid, p_why text)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_id uuid := gen_random_uuid();
  v_by uuid := coalesce(p_actor, p_plan.created_by, (SELECT id FROM public.user_profiles WHERE upper(role) = 'ADMIN' AND is_active ORDER BY created_at LIMIT 1));
  v_tech uuid := (SELECT u.id FROM public.user_profiles u WHERE u.id = p_plan.technician_id AND u.is_active AND private.role_has(u.role, 'order_execute'));
BEGIN
  IF v_by IS NULL THEN RETURN NULL; END IF;
  INSERT INTO public.work_orders (id, machine_id, title, description, priority, type, status, reported_by, pm_template_id, due_at)
  VALUES (v_id, p_machine, p_plan.name_ar, p_plan.instructions, p_plan.priority, 'preventive', 'open', v_by, p_plan.id,
          -- The whole day of the date is still on time.
          ((p_due + 1)::timestamp AT TIME ZONE 'Africa/Cairo') - interval '1 second');
  INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, new_status, payload)
  VALUES (gen_random_uuid(), v_id, 'WORK_ORDER_CREATED', v_by, now(), now(), 'open', jsonb_build_object('source', 'preventive_plan', 'pm_template_id', p_plan.id, 'why', p_why));
  IF v_tech IS NOT NULL THEN
    BEGIN
      UPDATE public.work_orders SET status = 'assigned', assigned_to_technician_id = v_tech, assigned_by_supervisor_id = v_by, version = version + 1, updated_at = now() WHERE id = v_id;
      INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
      VALUES (gen_random_uuid(), v_id, 'ASSIGNED', v_by, now(), now(), 'open', 'assigned', jsonb_build_object('technician_id', v_tech, 'auto', true));
    EXCEPTION WHEN raise_exception THEN NULL;  -- the path asks for an approval first: the order waits as new
    END;
  END IF;
  RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION private.pm_open_order(p_plan uuid, p_machine text)
 RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT w.id FROM public.work_orders w WHERE w.pm_template_id = p_plan AND w.machine_id = p_machine AND w.status IN ('open', 'assigned', 'inProgress', 'pendingParts') ORDER BY w.created_at DESC LIMIT 1 $$;

CREATE OR REPLACE FUNCTION private.pm_run(p_actor uuid DEFAULT NULL)
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_plan public.pm_templates;
  s public.pm_schedule;
  v_today date := (now() AT TIME ZONE 'Africa/Cairo')::date;
  v_hours_due boolean;
  v_count int := 0;
BEGIN
  -- Two runs at the same moment must not make the same order twice.
  PERFORM pg_advisory_xact_lock(hashtext('pm_run'));
  FOR v_plan IN SELECT * FROM public.pm_templates WHERE is_active AND archived_at IS NULL ORDER BY created_at LOOP
    BEGIN
      PERFORM private.pm_sync(v_plan);
      FOR s IN SELECT * FROM public.pm_schedule WHERE template_id = v_plan.id ORDER BY machine_id LOOP
        CONTINUE WHEN p_actor IS NOT NULL AND NOT private.can_access_machine(s.machine_id);
        v_hours_due := v_plan.run_hours IS NOT NULL AND private.machine_run_hours(s.machine_id, s.hours_from) >= v_plan.run_hours;
        CONTINUE WHEN NOT v_hours_due AND (v_plan.every_count IS NULL OR s.next_due - v_plan.lead_days > v_today);
        CONTINUE WHEN private.pm_open_order(v_plan.id, s.machine_id) IS NOT NULL;
        IF v_hours_due AND s.next_due > v_today THEN
          UPDATE public.pm_schedule SET next_due = v_today WHERE template_id = v_plan.id AND machine_id = s.machine_id;
          s.next_due := v_today;
        END IF;
        IF private.pm_make_order(v_plan, s.machine_id, greatest(s.next_due, v_today), p_actor, CASE WHEN v_hours_due THEN 'running_hours' ELSE 'date' END) IS NOT NULL THEN v_count := v_count + 1; END IF;
      END LOOP;
      UPDATE public.pm_templates SET last_generated_at = now() WHERE id = v_plan.id
        AND EXISTS (SELECT 1 FROM public.work_orders w WHERE w.pm_template_id = v_plan.id AND w.created_at >= now());
    EXCEPTION WHEN others THEN
      IF p_actor IS NOT NULL THEN RAISE; END IF;
      RAISE WARNING 'preventive plan %: %', v_plan.id, SQLERRM;  -- one bad plan does not stop the others
    END;
  END LOOP;
  RETURN v_count;
END $$;

-- The work is done: the machine gets its next date, and what failed becomes a repair order.
CREATE OR REPLACE FUNCTION private.pm_order_done()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_plan public.pm_templates;
  s public.pm_schedule;
  v_today date := (now() AT TIME ZONE 'Africa/Cairo')::date;
  v_next date;
  v_found text;
  v_id uuid;
BEGIN
  SELECT * INTO v_plan FROM public.pm_templates WHERE id = NEW.pm_template_id;
  SELECT * INTO s FROM public.pm_schedule WHERE template_id = NEW.pm_template_id AND machine_id = NEW.machine_id FOR UPDATE;
  IF s.template_id IS NOT NULL AND s.last_order_id IS DISTINCT FROM NEW.id THEN
    v_next := s.next_due;
    IF v_plan.every_count IS NOT NULL THEN
      IF v_plan.from_completion THEN v_next := (v_today + private.pm_step(v_plan))::date;
      ELSE
        LOOP v_next := (v_next + private.pm_step(v_plan))::date; EXIT WHEN v_next > v_today; END LOOP;
      END IF;
    ELSE v_next := v_today + 3650;  -- only by running hours
    END IF;
    UPDATE public.pm_schedule SET next_due = v_next, hours_from = now(), last_done_at = now(), last_order_id = NEW.id
    WHERE template_id = s.template_id AND machine_id = s.machine_id;
  END IF;

  IF v_plan.follow_up AND NOT EXISTS (SELECT 1 FROM public.work_order_events e WHERE e.event_type = 'WORK_ORDER_CREATED' AND e.payload ->> 'source_order' = NEW.id::text) THEN
    SELECT string_agg('- ' || i.label_ar || CASE WHEN r.numeric_value IS NOT NULL
        THEN ': ' || trim_scale(r.numeric_value) || ' ' || coalesce(i.unit, '') || ' (المسموح ' || trim_scale(i.min_value) || ' لـ ' || trim_scale(i.max_value) || ')' ELSE '' END
        || CASE WHEN r.comment <> '' THEN ' - ' || r.comment ELSE '' END, E'\n' ORDER BY i.position)
    INTO v_found FROM public.pm_readings r JOIN public.pm_template_items i ON i.id = r.item_id WHERE r.work_order_id = NEW.id AND r.is_exception;
    IF v_found IS NOT NULL THEN
      v_id := gen_random_uuid();
      INSERT INTO public.work_orders (id, machine_id, title, description, priority, type, status, reported_by)
      VALUES (v_id, NEW.machine_id, left('متابعة فحص: ' || v_plan.name_ar, 200), left('اتلاحظ في الفحص ' || NEW.code || E':\n' || v_found, 2000), 'high', 'corrective', 'open',
              coalesce(NEW.assigned_to_technician_id, NEW.reported_by));
      INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, new_status, payload)
      VALUES (gen_random_uuid(), v_id, 'WORK_ORDER_CREATED', coalesce(auth.uid(), NEW.reported_by), now(), now(), 'open', jsonb_build_object('source', 'preventive_check', 'source_order', NEW.id, 'source_code', NEW.code));
    END IF;
  END IF;
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS trg_pm_order_done ON public.work_orders;
CREATE TRIGGER trg_pm_order_done AFTER UPDATE OF status ON public.work_orders FOR EACH ROW
  WHEN (NEW.pm_template_id IS NOT NULL AND NEW.status IN ('completed', 'verified', 'verifiedClosed') AND OLD.status NOT IN ('completed', 'verified', 'verifiedClosed'))
  EXECUTE FUNCTION private.pm_order_done();
CREATE INDEX IF NOT EXISTS idx_wo_events_source_order ON public.work_order_events ((payload ->> 'source_order')) WHERE payload ? 'source_order';

-- ---------------------------------------------------------------------------
-- 3. What the apps call
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.assert_planner()
 RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  IF NOT private.can('pm_manage') THEN RAISE EXCEPTION 'FORBIDDEN: pm_manage' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
END $$;

-- Same name as before: "make what is due now".
CREATE OR REPLACE FUNCTION public.rpc_generate_due_pm()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  PERFORM private.assert_planner();
  RETURN private.pm_run(auth.uid());
END $$;

-- The whole plan in one save: machines, timing, checks and parts.
CREATE OR REPLACE FUNCTION public.rpc_pm_save_plan(p jsonb)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_id uuid := nullif(p ->> 'id', '')::uuid;
  v_old public.pm_templates;
  v public.pm_templates;
  v_machines text[] := ARRAY(SELECT jsonb_array_elements_text(coalesce(p -> 'machine_ids', '[]')));
  v_every int := nullif(p ->> 'every_count', '')::int;
  v_hours numeric := nullif(p ->> 'run_hours', '')::numeric;
  v_unit text := coalesce(nullif(p ->> 'every_unit', ''), 'day');
  v_name text := btrim(coalesce(p ->> 'name', ''));
  i jsonb;
  v_pos int := 0;
  v_item uuid;
  v_keep uuid[] := '{}';
BEGIN
  PERFORM private.assert_planner();
  IF length(v_name) NOT BETWEEN 2 AND 160 THEN RAISE EXCEPTION 'VALIDATION: pm_name' USING ERRCODE = '22023'; END IF;
  IF v_every IS NULL AND v_hours IS NULL THEN RAISE EXCEPTION 'VALIDATION: pm_every' USING ERRCODE = '22023'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.factory_departments WHERE code = p ->> 'department') OR NOT private.can_access_department(p ->> 'department') THEN
    RAISE EXCEPTION 'VALIDATION: pm_department' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_machines) m WHERE NOT EXISTS (SELECT 1 FROM public.machines x WHERE x.id = m AND x.department = p ->> 'department')) THEN
    RAISE EXCEPTION 'VALIDATION: pm_machines' USING ERRCODE = '22023';
  END IF;
  IF nullif(p ->> 'technician_id', '') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.user_profiles u WHERE u.id = (p ->> 'technician_id')::uuid AND u.is_active AND private.role_has(u.role, 'order_execute')) THEN
    RAISE EXCEPTION 'VALIDATION: pm_technician' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(coalesce(p -> 'items', '[]')) <> 'array' OR jsonb_array_length(coalesce(p -> 'items', '[]')) > 100 THEN RAISE EXCEPTION 'VALIDATION: pm_items' USING ERRCODE = '22023'; END IF;

  IF v_id IS NOT NULL THEN
    SELECT * INTO v_old FROM public.pm_templates WHERE id = v_id AND archived_at IS NULL FOR UPDATE;
    IF NOT FOUND OR NOT private.can_access_department(v_old.department) THEN RAISE EXCEPTION 'NOT_FOUND: plan' USING ERRCODE = 'P0002'; END IF;
  ELSE v_id := gen_random_uuid(); END IF;

  INSERT INTO public.pm_templates (id, name_ar, name_en, department, machine_ids, frequency_days, every_count, every_unit, run_hours, starts_on, from_completion, lead_days, priority, minutes,
    technician_id, instructions, needs_stop, follow_up, is_active)
  VALUES (v_id, v_name, coalesce(nullif(btrim(p ->> 'name_en'), ''), v_name), p ->> 'department', v_machines,
    -- The old column, in days, for anything that still reads it.
    CASE v_unit WHEN 'month' THEN 30 WHEN 'week' THEN 7 ELSE 1 END * coalesce(v_every, 3650), v_every, v_unit, v_hours,
    coalesce(nullif(p ->> 'starts_on', '')::date, (now() AT TIME ZONE 'Africa/Cairo')::date), coalesce((p ->> 'from_completion')::boolean, true), coalesce((p ->> 'lead_days')::int, 2),
    coalesce(p ->> 'priority', 'medium'), nullif(p ->> 'minutes', '')::int, nullif(p ->> 'technician_id', '')::uuid, left(btrim(coalesce(p ->> 'instructions', '')), 2000),
    coalesce((p ->> 'needs_stop')::boolean, false), coalesce((p ->> 'follow_up')::boolean, true), coalesce((p ->> 'is_active')::boolean, true))
  ON CONFLICT (id) DO UPDATE SET name_ar = EXCLUDED.name_ar, name_en = EXCLUDED.name_en, department = EXCLUDED.department, machine_ids = EXCLUDED.machine_ids, machine_id = NULL,
    frequency_days = EXCLUDED.frequency_days, every_count = EXCLUDED.every_count, every_unit = EXCLUDED.every_unit, run_hours = EXCLUDED.run_hours, starts_on = EXCLUDED.starts_on,
    from_completion = EXCLUDED.from_completion, lead_days = EXCLUDED.lead_days, priority = EXCLUDED.priority, minutes = EXCLUDED.minutes, technician_id = EXCLUDED.technician_id,
    instructions = EXCLUDED.instructions, needs_stop = EXCLUDED.needs_stop, follow_up = EXCLUDED.follow_up, is_active = EXCLUDED.is_active
  RETURNING * INTO v;

  FOR i IN SELECT * FROM jsonb_array_elements(coalesce(p -> 'items', '[]')) LOOP
    v_pos := v_pos + 1;
    v_item := (SELECT x.id FROM public.pm_template_items x WHERE x.id = nullif(i ->> 'id', '')::uuid AND x.template_id = v_id);
    -- A check that already has readings keeps its meaning: changing its kind or limits makes a new one.
    IF v_item IS NOT NULL AND EXISTS (SELECT 1 FROM public.pm_readings r WHERE r.item_id = v_item)
       AND EXISTS (SELECT 1 FROM public.pm_template_items x WHERE x.id = v_item AND (x.item_type, x.min_value, x.max_value) IS DISTINCT FROM
                   (i ->> 'type', nullif(i ->> 'min', '')::numeric, nullif(i ->> 'max', '')::numeric)) THEN
      v_item := NULL;
    END IF;
    IF length(btrim(coalesce(i ->> 'label', ''))) NOT BETWEEN 1 AND 200 OR coalesce(i ->> 'type', '') NOT IN ('numeric', 'pass_fail')
       OR (i ->> 'type' = 'numeric' AND (nullif(i ->> 'min', '') IS NULL OR nullif(i ->> 'max', '') IS NULL OR (i ->> 'min')::numeric > (i ->> 'max')::numeric)) THEN
      RAISE EXCEPTION 'VALIDATION: pm_item %', v_pos USING ERRCODE = '22023';
    END IF;
    IF v_item IS NULL THEN
      INSERT INTO public.pm_template_items (template_id, position, label_ar, label_en, item_type, unit, min_value, max_value, is_required)
      VALUES (v_id, v_pos, btrim(i ->> 'label'), coalesce(nullif(btrim(i ->> 'label_en'), ''), btrim(i ->> 'label')), i ->> 'type',
              CASE WHEN i ->> 'type' = 'numeric' THEN nullif(btrim(i ->> 'unit'), '') END,
              CASE WHEN i ->> 'type' = 'numeric' THEN (i ->> 'min')::numeric END, CASE WHEN i ->> 'type' = 'numeric' THEN (i ->> 'max')::numeric END, coalesce((i ->> 'required')::boolean, true))
      RETURNING id INTO v_item;
    ELSE
      UPDATE public.pm_template_items SET position = v_pos, label_ar = btrim(i ->> 'label'), label_en = coalesce(nullif(btrim(i ->> 'label_en'), ''), btrim(i ->> 'label')), item_type = i ->> 'type',
        unit = CASE WHEN i ->> 'type' = 'numeric' THEN nullif(btrim(i ->> 'unit'), '') END,
        min_value = CASE WHEN i ->> 'type' = 'numeric' THEN (i ->> 'min')::numeric END, max_value = CASE WHEN i ->> 'type' = 'numeric' THEN (i ->> 'max')::numeric END,
        is_required = coalesce((i ->> 'required')::boolean, true), archived_at = NULL WHERE id = v_item;
    END IF;
    v_keep := v_keep || v_item;
  END LOOP;
  DELETE FROM public.pm_template_items x WHERE x.template_id = v_id AND x.id <> ALL (v_keep) AND NOT EXISTS (SELECT 1 FROM public.pm_readings r WHERE r.item_id = x.id);
  UPDATE public.pm_template_items SET archived_at = coalesce(archived_at, now()) WHERE template_id = v_id AND id <> ALL (v_keep);

  DELETE FROM public.pm_plan_parts WHERE template_id = v_id;
  INSERT INTO public.pm_plan_parts (template_id, spare_part_id, quantity)
  SELECT v_id, (x ->> 'id')::uuid, (x ->> 'quantity')::numeric FROM jsonb_array_elements(coalesce(p -> 'parts', '[]')) x;

  PERFORM private.pm_sync(v);
  -- A new first date moves the machines that never had this work done.
  IF v_old.id IS NULL OR v_old.starts_on IS DISTINCT FROM v.starts_on THEN
    UPDATE public.pm_schedule SET next_due = greatest(v.starts_on, (now() AT TIME ZONE 'Africa/Cairo')::date) WHERE template_id = v_id AND last_done_at IS NULL AND v.every_count IS NOT NULL;
  END IF;
  IF v.every_count IS NULL THEN
    UPDATE public.pm_schedule SET next_due = (now() AT TIME ZONE 'Africa/Cairo')::date + 3650 WHERE template_id = v_id AND private.pm_open_order(v_id, machine_id) IS NULL;
  ELSIF v_old.id IS NOT NULL AND (v_old.every_count, v_old.every_unit) IS DISTINCT FROM (v.every_count, v.every_unit) THEN
    -- A new interval counts from the last time it was done.
    UPDATE public.pm_schedule SET next_due = greatest((now() AT TIME ZONE 'Africa/Cairo')::date, ((last_done_at AT TIME ZONE 'Africa/Cairo')::date + private.pm_step(v))::date)
    WHERE template_id = v_id AND last_done_at IS NOT NULL;
  END IF;
  PERFORM private.admin_log(auth.uid(), CASE WHEN v_old.id IS NULL THEN 'pm.create' ELSE 'pm.update' END, NULL,
    jsonb_build_object('what', v.name_ar, 'before', CASE WHEN v_old.id IS NOT NULL THEN to_jsonb(v_old) END, 'after', to_jsonb(v)));
  RETURN v_id;
END $$;

-- On / off, or put away for good. Orders already made stay.
CREATE OR REPLACE FUNCTION public.rpc_pm_set_plan(p_id uuid, p_active boolean, p_archive boolean DEFAULT false)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE v public.pm_templates;
BEGIN
  PERFORM private.assert_planner();
  SELECT * INTO v FROM public.pm_templates WHERE id = p_id AND archived_at IS NULL FOR UPDATE;
  IF NOT FOUND OR NOT private.can_access_department(v.department) THEN RAISE EXCEPTION 'NOT_FOUND: plan' USING ERRCODE = 'P0002'; END IF;
  UPDATE public.pm_templates SET is_active = p_active AND NOT p_archive, archived_at = CASE WHEN p_archive THEN now() END WHERE id = p_id;
  -- Dates that passed while the plan was off do not all fall due at once.
  IF p_active AND NOT v.is_active THEN
    PERFORM private.pm_sync(v);
    UPDATE public.pm_schedule SET next_due = (now() AT TIME ZONE 'Africa/Cairo')::date WHERE template_id = p_id AND next_due < (now() AT TIME ZONE 'Africa/Cairo')::date;
    UPDATE public.pm_schedule SET hours_from = now() WHERE template_id = p_id AND last_done_at IS NULL;
  END IF;
  PERFORM private.admin_log(auth.uid(), CASE WHEN p_archive THEN 'pm.delete' WHEN p_active THEN 'pm.on' ELSE 'pm.off' END, NULL, jsonb_build_object('what', v.name_ar));
END $$;

-- Another date for one machine, with the reason.
CREATE OR REPLACE FUNCTION public.rpc_pm_move(p_id uuid, p_machine_id text, p_date date, p_reason text)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE v_old date;
BEGIN
  PERFORM private.assert_planner();
  IF NOT private.can_access_machine(p_machine_id) THEN RAISE EXCEPTION 'FORBIDDEN: factory' USING ERRCODE = '42501'; END IF;
  IF p_date IS NULL OR p_date < (now() AT TIME ZONE 'Africa/Cairo')::date OR p_date > (now() AT TIME ZONE 'Africa/Cairo')::date + 1100 THEN RAISE EXCEPTION 'VALIDATION: pm_date' USING ERRCODE = '22023'; END IF;
  IF btrim(coalesce(p_reason, '')) = '' THEN RAISE EXCEPTION 'VALIDATION: reason_required' USING ERRCODE = '22023'; END IF;
  SELECT next_due INTO v_old FROM public.pm_schedule WHERE template_id = p_id AND machine_id = p_machine_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: plan' USING ERRCODE = 'P0002'; END IF;
  UPDATE public.pm_schedule SET next_due = p_date WHERE template_id = p_id AND machine_id = p_machine_id;
  UPDATE public.work_orders SET due_at = ((p_date + 1)::timestamp AT TIME ZONE 'Africa/Cairo') - interval '1 second', updated_at = now(), version = version + 1
  WHERE id = private.pm_open_order(p_id, p_machine_id);
  PERFORM private.admin_log(auth.uid(), 'pm.move', NULL, jsonb_build_object('what', (SELECT name_ar FROM public.pm_templates WHERE id = p_id) || ' - ' || p_machine_id,
    'before', v_old, 'after', p_date, 'reason', left(p_reason, 300)));
END $$;

-- Do not wait for the date.
CREATE OR REPLACE FUNCTION public.rpc_pm_order_now(p_id uuid, p_machine_id text)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v public.pm_templates;
  v_open uuid;
BEGIN
  PERFORM private.assert_planner();
  IF NOT private.can_access_machine(p_machine_id) THEN RAISE EXCEPTION 'FORBIDDEN: factory' USING ERRCODE = '42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('pm_run'));
  SELECT * INTO v FROM public.pm_templates WHERE id = p_id AND archived_at IS NULL;
  IF NOT FOUND OR p_machine_id NOT IN (SELECT private.pm_machines(v)) THEN RAISE EXCEPTION 'NOT_FOUND: plan' USING ERRCODE = 'P0002'; END IF;
  PERFORM private.pm_sync(v);
  v_open := private.pm_open_order(p_id, p_machine_id);
  RETURN coalesce(v_open, private.pm_make_order(v, p_machine_id, (now() AT TIME ZONE 'Africa/Cairo')::date, auth.uid(), 'by_hand'));
END $$;

-- Everything the page shows: plans, one line for each machine, and how much is done on time.
CREATE OR REPLACE FUNCTION public.rpc_pm_board()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE v_mine text[];
BEGIN
  IF NOT (private.can('page_pm') OR private.can('pm_manage')) OR private.must_change_password() THEN RAISE EXCEPTION 'FORBIDDEN: page_pm' USING ERRCODE = '42501'; END IF;
  v_mine := ARRAY(SELECT private.my_machine_ids());
  RETURN jsonb_build_object(
    'today', (now() AT TIME ZONE 'Africa/Cairo')::date,
    'plans', (SELECT coalesce(jsonb_agg(to_jsonb(t) - 'machine_id' - 'frequency_days' || jsonb_build_object(
        'items', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'label', i.label_ar, 'label_en', i.label_en, 'type', i.item_type, 'unit', i.unit, 'min', i.min_value, 'max', i.max_value, 'required', i.is_required) ORDER BY i.position), '[]')
                  FROM public.pm_template_items i WHERE i.template_id = t.id AND i.archived_at IS NULL),
        'parts', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'code', p.part_code, 'name', p.name, 'unit', p.unit, 'quantity', x.quantity, 'on_hand', p.quantity_on_hand) ORDER BY p.part_code), '[]')
                  FROM public.pm_plan_parts x JOIN public.spare_parts p ON p.id = x.spare_part_id WHERE x.template_id = t.id),
        'technician', (SELECT full_name FROM public.user_profiles WHERE id = t.technician_id))
      ORDER BY t.is_active DESC, t.name_ar), '[]')
      FROM public.pm_templates t WHERE t.archived_at IS NULL AND private.can_access_department(t.department)),
    'schedule', (SELECT coalesce(jsonb_agg(jsonb_build_object('plan', s.template_id, 'machine', s.machine_id, 'code', m.code, 'machine_name', m.name, 'department', m.department,
        'due', s.next_due, 'done_at', s.last_done_at, 'run_hours', CASE WHEN t.run_hours IS NOT NULL THEN round(private.machine_run_hours(s.machine_id, s.hours_from)) END,
        'order', o.id, 'order_code', o.code, 'order_status', o.status, 'technician', (SELECT full_name FROM public.user_profiles WHERE id = o.assigned_to_technician_id))
      ORDER BY s.next_due, m.code), '[]')
      FROM public.pm_schedule s JOIN public.pm_templates t ON t.id = s.template_id JOIN public.machines m ON m.id = s.machine_id
      LEFT JOIN public.work_orders o ON o.id = private.pm_open_order(s.template_id, s.machine_id)
      WHERE t.is_active AND t.archived_at IS NULL AND s.machine_id = ANY (v_mine)),
    -- Of what fell due in the last 90 days: done, and done by its date.
    'done', (SELECT jsonb_build_object('due', count(*), 'done', count(*) FILTER (WHERE w.completed_at IS NOT NULL),
        'on_time', count(*) FILTER (WHERE w.completed_at <= w.due_at))
      FROM public.work_orders w WHERE w.type = 'preventive' AND w.pm_template_id IS NOT NULL AND w.machine_id = ANY (v_mine)
        AND w.due_at > now() - interval '90 days' AND (w.due_at < now() OR w.completed_at IS NOT NULL)));
END $$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['rpc_generate_due_pm()', 'rpc_pm_save_plan(jsonb)', 'rpc_pm_set_plan(uuid, boolean, boolean)', 'rpc_pm_move(uuid, text, date, text)', 'rpc_pm_order_now(uuid, text)', 'rpc_pm_board()'] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION public.' || f || ' FROM PUBLIC, anon';
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.' || f || ' TO authenticated';
  END LOOP;
END $$;

-- ---------------------------------------------------------------------------
-- 4. The rest of the system follows
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.every_five_minutes()
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  PERFORM private.auto_close_orders();
  PERFORM private.queue_daily_reports();
  -- Once an hour is enough for plans counted in days.
  IF extract(minute FROM now()) < 5 THEN PERFORM private.pm_run(); END IF;
END $$;

DO $$
DECLARE d text; n text;
BEGIN
  -- Checks that were put away are not asked for.
  d := pg_get_functiondef('public.rpc_complete_work_order(uuid,uuid,integer,text,text,jsonb,text,text,text,timestamptz,text,integer,text[])'::regprocedure);
  IF position('i.archived_at IS NULL' IN d) = 0 THEN
    n := replace(d, 'WHERE i.template_id = v_current_wo.pm_template_id', 'WHERE i.template_id = v_current_wo.pm_template_id AND i.archived_at IS NULL');
    IF n = d THEN RAISE EXCEPTION 'rpc_complete_work_order is not the expected version'; END IF;
    EXECUTE n;
  END IF;
  -- The cost of a repair leaves out what was given back.
  d := pg_get_functiondef('public.rpc_breakdown_report(timestamptz,timestamptz,text)'::regprocedure);
  IF position('returned_quantity' IN d) = 0 THEN
    n := replace(d, 'wop.quantity', '(wop.quantity - wop.returned_quantity)');
    IF n = d THEN RAISE EXCEPTION 'rpc_breakdown_report is not the expected version'; END IF;
    EXECUTE n;
  END IF;
END $$;

-- The older way of counting running hours is replaced by the one above.
DROP TRIGGER IF EXISTS trg_sync_pm_machine_state_on_complete ON public.work_orders;

NOTIFY pgrst, 'reload schema';
