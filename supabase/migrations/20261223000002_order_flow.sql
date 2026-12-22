-- =============================================================================
-- The admin shapes the path a repair order follows, and edits what is on it.
--
--   app_settings.order_flow   switches and step names of the built-in path
--   order_approval_steps      extra steps ("the engineer approves before closing")
--   app_settings.due_hours    how long each priority has
--   app_settings.shifts       when each shift starts
--   app_settings.common_faults, internal_stop_reasons, features
--
-- One trigger on work_orders holds the path, so the web, the phone and an old
-- version of the phone app all follow it.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. Settings: who reads them, what they may contain, first values
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.is_public_setting(p_key text)
 RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO ''
AS $$ SELECT p_key IN ('admin_contact_email', 'idle_timeout_minutes', 'order_flow', 'due_hours', 'shifts',
                       'common_faults', 'internal_stop_reasons', 'features') $$;

DROP POLICY IF EXISTS app_settings_select_auth ON public.app_settings;
CREATE POLICY app_settings_select_auth ON public.app_settings FOR SELECT TO authenticated
  USING (private.is_public_setting(key) OR (SELECT private.is_admin()));

CREATE OR REPLACE FUNCTION private.check_setting()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO ''
AS $$
DECLARE
  v jsonb;
  k text;
BEGIN
  NEW.updated_at := now();
  IF NEW.key = 'idle_timeout_minutes' AND NEW.value !~ '^(0|[1-9][0-9]{0,3})$' THEN
    RAISE EXCEPTION 'VALIDATION: idle_timeout_minutes' USING ERRCODE = '22023';
  END IF;
  IF NEW.key NOT IN ('order_flow', 'due_hours', 'shifts', 'common_faults', 'internal_stop_reasons', 'features', 'daily_report') THEN
    RETURN NEW;
  END IF;
  BEGIN
    v := NEW.value::jsonb;
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION 'VALIDATION: % is not valid', NEW.key USING ERRCODE = '22023';
  END;
  IF NEW.key IN ('common_faults', 'internal_stop_reasons') THEN
    IF jsonb_typeof(v) <> 'array' OR jsonb_array_length(v) > 200 THEN
      RAISE EXCEPTION 'VALIDATION: % must be a list', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF jsonb_typeof(v) <> 'object' THEN
    RAISE EXCEPTION 'VALIDATION: % is not valid', NEW.key USING ERRCODE = '22023';
  END IF;
  IF NEW.key = 'due_hours' THEN
    FOREACH k IN ARRAY ARRAY['critical', 'high', 'medium', 'low'] LOOP
      IF coalesce(jsonb_typeof(v -> k), '') <> 'number' OR (v ->> k)::numeric NOT BETWEEN 0.25 AND 8760 THEN
        RAISE EXCEPTION 'VALIDATION: due_hours %', k USING ERRCODE = '22023';
      END IF;
    END LOOP;
  ELSIF NEW.key = 'shifts' THEN
    FOREACH k IN ARRAY ARRAY['shift1', 'shift2', 'shift3'] LOOP
      IF coalesce(v ->> k, '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
        RAISE EXCEPTION 'VALIDATION: shifts %', k USING ERRCODE = '22023';
      END IF;
    END LOOP;
  ELSIF NEW.key = 'order_flow' THEN
    IF coalesce(v ->> 'test_run', 'optional') NOT IN ('off', 'optional', 'required')
       OR coalesce(v ->> 'auto_close_hours', '0') !~ '^[0-9]{1,4}$' THEN
      RAISE EXCEPTION 'VALIDATION: order_flow' USING ERRCODE = '22023';
    END IF;
    FOREACH k IN ARRAY ARRAY['require_root_cause', 'require_failure_code', 'require_photo', 'reviewer_must_differ', 'allow_pending_parts'] LOOP
      IF v ? k AND jsonb_typeof(v -> k) <> 'boolean' THEN
        RAISE EXCEPTION 'VALIDATION: order_flow %', k USING ERRCODE = '22023';
      END IF;
    END LOOP;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_check_setting ON public.app_settings;
CREATE TRIGGER trg_check_setting BEFORE INSERT OR UPDATE ON public.app_settings FOR EACH ROW EXECUTE FUNCTION private.check_setting();

INSERT INTO public.app_settings (key, value) VALUES
  ('idle_timeout_minutes', '60'),
  ('order_flow', '{"test_run":"optional","require_root_cause":true,"require_failure_code":true,"require_photo":false,"reviewer_must_differ":true,"allow_pending_parts":true,"auto_close_hours":0,"names":{}}'),
  ('due_hours', '{"critical":4,"high":24,"medium":72,"low":168}'),
  ('shifts', '{"shift1":"07:30","shift2":"15:30","shift3":"23:30"}'),
  ('features', '{"internal_stops":"trial"}'),
  ('internal_stop_reasons', '["تغيير طلبية","تغيير مقاس","ضبط الماكينة","انتظار خامة","تنظيف وتشحيم"]'),
  ('common_faults', '[
    {"kind":"mechanical","ar":"قطع سلك في الكابستان","en":"Wire break on the capstan"},
    {"kind":"electrical","ar":"حمل زائد على المحرك","en":"Motor overload, inverter trip"},
    {"kind":"mechanical","ar":"انزلاق سير الجر","en":"Capstan belt slip"},
    {"kind":"electrical","ar":"ارتفاع حرارة سخان المنطقة 3","en":"Zone 3 heater too hot"},
    {"kind":"electrical","ar":"قوس كهربي في جهاز اختبار الشرر","en":"Spark tester arc"},
    {"kind":"mechanical","ar":"انخفاض ضغط رأس البثق","en":"Extruder head pressure drop"},
    {"kind":"mechanical","ar":"وصول ذراع الشد للحد الأقصى","en":"Dancer arm at its limit"},
    {"kind":"mechanical","ar":"انحشار ميكانيزم التوزيع","en":"Traverse mechanism jam"},
    {"kind":"mechanical","ar":"فصل طلمبة مياه حوض التبريد","en":"Cooling pump trip"}
  ]')
ON CONFLICT (key) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 2. Shift hours and due times follow the settings
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.cairo_shift_at(p_ts timestamp with time zone DEFAULT now())
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  -- The last shift that has started today; before the first one, last night's.
  SELECT s.name
  FROM (SELECT coalesce(private.setting('shifts')::jsonb, '{"shift1":"07:30","shift2":"15:30","shift3":"23:30"}'::jsonb) AS v) c,
       LATERAL (VALUES ('shift1'), ('shift2'), ('shift3')) AS s(name),
       LATERAL (SELECT (c.v ->> s.name)::time AS starts, (coalesce(p_ts, now()) AT TIME ZONE 'Africa/Cairo')::time AS clock) t
  ORDER BY (t.starts <= t.clock) DESC, t.starts DESC
  LIMIT 1
$$;

CREATE OR REPLACE FUNCTION public.set_default_work_order_due_at()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_hours numeric;
BEGIN
  IF NEW.due_at IS NULL THEN
    v_hours := coalesce((private.setting('due_hours')::jsonb ->> lower(coalesce(NEW.priority, 'medium')))::numeric, 72);
    NEW.due_at := coalesce(NEW.created_at, now()) + v_hours * interval '1 hour';
  END IF;
  RETURN NEW;
END $$;

-- ---------------------------------------------------------------------------
-- 3. Extra approval steps
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.order_approval_steps (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name_ar TEXT NOT NULL CHECK (char_length(btrim(name_ar)) BETWEEN 2 AND 80),
  name_en TEXT NOT NULL DEFAULT '',
  -- The order cannot move to this status before the step is approved.
  before_status TEXT NOT NULL CHECK (before_status IN ('assigned', 'inProgress', 'completed', 'verifiedClosed')),
  roles TEXT[] NOT NULL CHECK (cardinality(roles) > 0),
  -- Empty means every order.
  order_types TEXT[] NOT NULL DEFAULT '{}',
  breakdown_types TEXT[] NOT NULL DEFAULT '{}',
  priorities TEXT[] NOT NULL DEFAULT '{}',
  departments TEXT[] NOT NULL DEFAULT '{}',
  note_required BOOLEAN NOT NULL DEFAULT false,
  sort INT NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.work_order_approvals (
  work_order_id UUID NOT NULL REFERENCES public.work_orders(id) ON DELETE CASCADE,
  step_id UUID NOT NULL REFERENCES public.order_approval_steps(id) ON DELETE CASCADE,
  approved_by UUID NOT NULL REFERENCES auth.users(id),
  approved_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  note TEXT NOT NULL DEFAULT '',
  PRIMARY KEY (work_order_id, step_id)
);
ALTER TABLE public.order_approval_steps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_order_approvals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_approval_steps, public.work_order_approvals FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.order_approval_steps TO authenticated;
GRANT SELECT ON public.work_order_approvals TO authenticated;
GRANT ALL ON public.order_approval_steps, public.work_order_approvals TO service_role;
DROP POLICY IF EXISTS approval_steps_read ON public.order_approval_steps;
CREATE POLICY approval_steps_read ON public.order_approval_steps FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS approval_steps_admin ON public.order_approval_steps;
CREATE POLICY approval_steps_admin ON public.order_approval_steps FOR ALL TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));
DROP POLICY IF EXISTS approvals_read ON public.work_order_approvals;
CREATE POLICY approvals_read ON public.work_order_approvals FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.work_orders w WHERE w.id = work_order_id));

CREATE OR REPLACE FUNCTION private.approval_steps_for(p_type text, p_breakdown_type text, p_priority text, p_machine_id text)
 RETURNS SETOF public.order_approval_steps LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT s.* FROM public.order_approval_steps s
  WHERE s.is_active
    AND (s.order_types = '{}' OR p_type = ANY (s.order_types))
    AND (s.breakdown_types = '{}' OR p_breakdown_type = ANY (s.breakdown_types))
    AND (s.priorities = '{}' OR p_priority = ANY (s.priorities))
    AND (s.departments = '{}' OR private.machine_department(p_machine_id) = ANY (s.departments))
  ORDER BY s.sort, s.created_at
$$;

-- Holds the order on the path the admin chose.
CREATE OR REPLACE FUNCTION private.hold_order_flow()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_step public.order_approval_steps;
BEGIN
  IF NEW.status = OLD.status OR current_setting('cmms.flow_override', true) = 'on' THEN
    RETURN NEW;
  END IF;

  -- Going back wipes the approvals that came after that point.
  IF NEW.status = 'open' THEN
    DELETE FROM public.work_order_approvals WHERE work_order_id = NEW.id;
  ELSIF NEW.status = 'inProgress' AND OLD.status IN ('completed', 'verified') THEN
    DELETE FROM public.work_order_approvals a USING public.order_approval_steps s
    WHERE a.work_order_id = NEW.id AND s.id = a.step_id AND s.before_status IN ('completed', 'verifiedClosed');
  END IF;

  IF NEW.status = 'pendingParts' AND NOT private.flow_flag('allow_pending_parts') THEN
    RAISE EXCEPTION 'FLOW: pending_parts_off' USING ERRCODE = 'P0001';
  END IF;
  IF NEW.status = 'completed' AND coalesce(private.flow_text('require_photo')::boolean, false)
     AND NOT EXISTS (SELECT 1 FROM public.work_order_attachments a WHERE a.work_order_id = NEW.id AND a.kind = 'photo') THEN
    RAISE EXCEPTION 'FLOW: photo_required' USING ERRCODE = 'P0001';
  END IF;
  IF NEW.status = 'verifiedClosed' AND OLD.status <> 'verified' AND NEW.type IN ('breakdown', 'corrective')
     AND private.flow_text('test_run') = 'required' THEN
    RAISE EXCEPTION 'FLOW: test_run_required' USING ERRCODE = 'P0001';
  END IF;

  -- A repair started straight from a new report also passes what is asked before assigning.
  SELECT s.* INTO v_step
  FROM private.approval_steps_for(NEW.type, NEW.breakdown_type, NEW.priority, NEW.machine_id) s
  WHERE (s.before_status = NEW.status OR (NEW.status = 'inProgress' AND OLD.status = 'open' AND s.before_status = 'assigned'))
    AND NOT EXISTS (SELECT 1 FROM public.work_order_approvals a WHERE a.work_order_id = NEW.id AND a.step_id = s.id)
  LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'FLOW_APPROVAL_REQUIRED: %', v_step.name_ar USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_hold_order_flow ON public.work_orders;
CREATE TRIGGER trg_hold_order_flow BEFORE UPDATE OF status ON public.work_orders FOR EACH ROW EXECUTE FUNCTION private.hold_order_flow();

CREATE OR REPLACE FUNCTION private.may_approve(p_roles text[], p_machine_id text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT coalesce((
    SELECT upper(u.role) = 'ADMIN' OR (
      upper(u.role) = ANY (p_roles)
      AND (upper(private.effective_role(u.role)) NOT IN ('OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER')
           OR private.user_owns_department(u.id, private.machine_department(p_machine_id))))
    FROM public.user_profiles u WHERE u.id = auth.uid() AND u.is_active), false)
$$;

-- The extra steps of one order, and where each stands.
CREATE OR REPLACE FUNCTION public.rpc_order_approvals(p_wo_id uuid)
 RETURNS TABLE (step_id uuid, name_ar text, name_en text, before_status text, roles text[], note_required boolean,
                approved_at timestamptz, approved_by_name text, note text, can_approve boolean)
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT s.id, s.name_ar, coalesce(nullif(s.name_en, ''), s.name_ar), s.before_status, s.roles, s.note_required,
         a.approved_at, p.full_name, a.note,
         a.approved_at IS NULL AND private.may_approve(s.roles, w.machine_id)
  FROM public.work_orders w
  CROSS JOIN LATERAL private.approval_steps_for(w.type, w.breakdown_type, w.priority, w.machine_id) s
  LEFT JOIN public.work_order_approvals a ON a.work_order_id = w.id AND a.step_id = s.id
  LEFT JOIN public.user_profiles p ON p.id = a.approved_by
  WHERE w.id = p_wo_id AND private.can_view_work_order(w.id) AND NOT private.must_change_password()
$$;

CREATE OR REPLACE FUNCTION public.rpc_approve_order_step(p_wo_id uuid, p_step_id uuid, p_note text DEFAULT '')
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_wo public.work_orders;
  v_step public.order_approval_steps;
  v_note text := left(btrim(coalesce(p_note, '')), 1000);
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT * INTO v_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND OR NOT private.can_view_work_order(p_wo_id) THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING ERRCODE = 'P0002';
  END IF;
  SELECT s.* INTO v_step FROM private.approval_steps_for(v_wo.type, v_wo.breakdown_type, v_wo.priority, v_wo.machine_id) s WHERE s.id = p_step_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: step' USING ERRCODE = 'P0002'; END IF;
  IF NOT private.may_approve(v_step.roles, v_wo.machine_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: Your role cannot approve this step' USING ERRCODE = '42501';
  END IF;
  IF v_wo.status = 'verifiedClosed' THEN RAISE EXCEPTION 'ILLEGAL_STATE: order is closed' USING ERRCODE = 'P0001'; END IF;
  IF v_step.note_required AND v_note = '' THEN RAISE EXCEPTION 'INVALID_ARGUMENT: note_required' USING ERRCODE = 'P0001'; END IF;

  INSERT INTO public.work_order_approvals (work_order_id, step_id, approved_by, note)
  VALUES (p_wo_id, p_step_id, auth.uid(), v_note) ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN; END IF;
  UPDATE public.work_orders SET updated_at = now(), version = version + 1 WHERE id = p_wo_id;
  INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
  VALUES (gen_random_uuid(), p_wo_id, 'STEP_APPROVED', auth.uid(), now(), now(), v_wo.status, v_wo.status,
          jsonb_build_object('step_id', p_step_id, 'summary', v_step.name_ar, 'note', v_note));
END $$;

-- ---------------------------------------------------------------------------
-- 4. The admin corrects or removes an order
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_audit_immutability()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  -- Only while the admin removes a whole order (rpc_admin_delete_order).
  IF TG_OP = 'DELETE' AND current_setting('cmms.admin_purge', true) = 'on' AND private.is_admin() THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION 'FORBIDDEN: Audit events and parts records are strictly immutable' USING ERRCODE = '42501';
END $$;

CREATE OR REPLACE FUNCTION public.rpc_admin_update_order(p_wo_id uuid, p_patch jsonb, p_reason text)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_old public.work_orders;
  v_new public.work_orders;
  v_key text;
  v_status text;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF btrim(coalesce(p_reason, '')) = '' THEN RAISE EXCEPTION 'VALIDATION: reason_required' USING ERRCODE = '22023'; END IF;
  FOR v_key IN SELECT jsonb_object_keys(p_patch) LOOP
    IF v_key NOT IN ('title', 'description', 'priority', 'breakdown_type', 'status', 'assigned_to_technician_id', 'due_at',
                     'created_at', 'completed_at', 'root_cause', 'actions_taken', 'failure_code') THEN
      RAISE EXCEPTION 'VALIDATION: % cannot be edited', v_key USING ERRCODE = '22023';
    END IF;
  END LOOP;
  SELECT * INTO v_old FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING ERRCODE = 'P0002'; END IF;

  v_new := jsonb_populate_record(v_old, p_patch);
  v_status := v_new.status;
  IF btrim(coalesce(v_new.title, '')) = '' THEN RAISE EXCEPTION 'VALIDATION: title' USING ERRCODE = '22023'; END IF;
  IF v_status <> 'open' AND v_new.assigned_to_technician_id IS NULL AND v_status IN ('assigned', 'inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'VALIDATION: technician_required' USING ERRCODE = '22023';
  END IF;
  -- Times that go with the status, unless given.
  IF v_status IN ('completed', 'verified', 'verifiedClosed') THEN
    v_new.completed_at := coalesce(v_new.completed_at, now());
  ELSE
    v_new.completed_at := NULL;
  END IF;
  IF v_new.created_at > now() + interval '5 minutes' OR v_new.completed_at < v_new.created_at OR v_new.completed_at > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'VALIDATION: times' USING ERRCODE = '22023';
  END IF;

  PERFORM set_config('cmms.flow_override', 'on', true);
  UPDATE public.work_orders SET
    title = btrim(v_new.title), description = coalesce(v_new.description, ''), priority = v_new.priority, breakdown_type = v_new.breakdown_type,
    failure_categories = CASE WHEN v_new.breakdown_type IS DISTINCT FROM v_old.breakdown_type THEN
      CASE v_new.breakdown_type WHEN 'mechanical' THEN '{mechanical}'::text[] WHEN 'electrical' THEN '{electrical}'::text[]
        WHEN 'mechanical_electrical' THEN '{mechanical,electrical}'::text[] ELSE '{}'::text[] END ELSE failure_categories END,
    status = v_status,
    assigned_to_technician_id = CASE WHEN v_status = 'open' THEN NULL ELSE v_new.assigned_to_technician_id END,
    due_at = v_new.due_at, created_at = v_new.created_at,
    started_at = CASE WHEN v_status IN ('open', 'assigned') THEN NULL ELSE coalesce(started_at, now()) END,
    completed_at = v_new.completed_at,
    downtime_minutes = CASE WHEN v_new.completed_at IS NULL THEN NULL
      WHEN v_new.completed_at IS DISTINCT FROM v_old.completed_at OR v_new.created_at <> v_old.created_at
        THEN round(extract(epoch FROM v_new.completed_at - v_new.created_at) / 60)::int ELSE downtime_minutes END,
    closed_at = CASE WHEN v_status = 'verifiedClosed' THEN coalesce(closed_at, now()) END,
    closed_by = CASE WHEN v_status = 'verifiedClosed' THEN coalesce(closed_by, auth.uid()) END,
    root_cause = nullif(btrim(coalesce(v_new.root_cause, '')), ''), actions_taken = nullif(btrim(coalesce(v_new.actions_taken, '')), ''),
    failure_code = nullif(v_new.failure_code, ''),
    version = version + 1, updated_at = now()
  WHERE id = p_wo_id;
  IF v_status = 'open' THEN DELETE FROM public.work_order_approvals WHERE work_order_id = p_wo_id; END IF;
  PERFORM set_config('cmms.flow_override', '', true);

  -- The mechanical / electrical halves follow the type and the status.
  IF v_old.type = 'breakdown' AND v_new.breakdown_type IS DISTINCT FROM v_old.breakdown_type THEN
    DELETE FROM public.work_order_specialty_tracks
    WHERE work_order_id = p_wo_id AND NOT (specialty = ANY (string_to_array(coalesce(v_new.breakdown_type, ''), '_')));
    PERFORM private.sync_wo_specialty_tracks(p_wo_id, v_new.breakdown_type);
  END IF;
  IF v_status IN ('completed', 'verified', 'verifiedClosed') THEN
    UPDATE public.work_order_specialty_tracks SET status = 'completed', completed_at = coalesce(completed_at, v_new.completed_at),
      completed_by = coalesce(completed_by, auth.uid()), updated_at = now()
    WHERE work_order_id = p_wo_id AND status <> 'completed';
  END IF;

  INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
  VALUES (gen_random_uuid(), p_wo_id, 'ADMIN_EDITED', auth.uid(), now(), now(), v_old.status, v_status,
          jsonb_build_object('summary', left(btrim(p_reason), 500), 'changes', p_patch));
  PERFORM private.admin_log(auth.uid(), 'order.edit', NULL, jsonb_build_object('order', v_old.code, 'reason', left(p_reason, 500), 'before',
    (SELECT jsonb_object_agg(k, to_jsonb(v_old) -> k) FROM jsonb_object_keys(p_patch) k), 'after', p_patch));
END $$;

CREATE OR REPLACE FUNCTION public.rpc_admin_delete_order(p_wo_id uuid, p_reason text)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_wo public.work_orders;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF btrim(coalesce(p_reason, '')) = '' THEN RAISE EXCEPTION 'VALIDATION: reason_required' USING ERRCODE = '22023'; END IF;
  SELECT * INTO v_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING ERRCODE = 'P0002'; END IF;

  -- What was removed stays in the admin log.
  PERFORM private.admin_log(auth.uid(), 'order.delete', NULL, jsonb_build_object('order', v_wo.code, 'reason', left(p_reason, 500), 'before', to_jsonb(v_wo)));
  PERFORM set_config('cmms.admin_purge', 'on', true);
  UPDATE public.downtime_logs SET work_order_id = NULL WHERE work_order_id = p_wo_id;
  DELETE FROM public.pm_readings WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_attachments WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_comments WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_parts WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_specialty_tracks WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_events WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_commands WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_orders WHERE id = p_wo_id;
  PERFORM set_config('cmms.admin_purge', '', true);

  UPDATE public.machines m SET status = 'running', updated_at = now()
  WHERE m.id = v_wo.machine_id AND m.status IN ('downtimeMaintenance', 'underRepair')
    AND NOT EXISTS (SELECT 1 FROM public.work_orders w WHERE w.machine_id = m.id AND w.type = 'breakdown'
                    AND w.status IN ('open', 'assigned', 'inProgress', 'pendingParts'));
END $$;

DROP POLICY IF EXISTS internal_stops_admin_edit ON public.machine_internal_stops;
CREATE POLICY internal_stops_admin_edit ON public.machine_internal_stops FOR UPDATE TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));
DROP POLICY IF EXISTS internal_stops_admin_delete ON public.machine_internal_stops;
CREATE POLICY internal_stops_admin_delete ON public.machine_internal_stops FOR DELETE TO authenticated USING ((SELECT private.is_admin()));
GRANT UPDATE (started_at, ended_at, category, reason), DELETE ON public.machine_internal_stops TO authenticated;

DROP POLICY IF EXISTS factory_departments_admin_delete ON public.factory_departments;
CREATE POLICY factory_departments_admin_delete ON public.factory_departments FOR DELETE TO authenticated USING ((SELECT private.is_admin()));
GRANT DELETE ON public.factory_departments TO authenticated;

-- A department somebody works in, or with machines, cannot be deleted.
CREATE OR REPLACE FUNCTION private.guard_department_delete()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.machines WHERE department = OLD.code)
     OR EXISTS (SELECT 1 FROM public.user_profiles WHERE department = OLD.code OR OLD.code = ANY (extra_departments)) THEN
    RAISE EXCEPTION 'VALIDATION: department_in_use' USING ERRCODE = '22023';
  END IF;
  RETURN OLD;
END $$;
DROP TRIGGER IF EXISTS trg_guard_department_delete ON public.factory_departments;
CREATE TRIGGER trg_guard_department_delete BEFORE DELETE ON public.factory_departments FOR EACH ROW EXECUTE FUNCTION private.guard_department_delete();

-- ---------------------------------------------------------------------------
-- 5. Repaired orders nobody closed
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.auto_close_orders()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_hours int := coalesce(private.flow_text('auto_close_hours')::int, 0);
  v_wo public.work_orders;
  v_count int := 0;
BEGIN
  IF v_hours <= 0 THEN RETURN 0; END IF;
  FOR v_wo IN
    SELECT w.* FROM public.work_orders w
    WHERE w.status IN ('completed', 'verified') AND w.updated_at < now() - v_hours * interval '1 hour'
      AND NOT EXISTS (SELECT 1 FROM public.work_order_specialty_tracks t WHERE t.work_order_id = w.id AND t.status <> 'completed')
    FOR UPDATE SKIP LOCKED LIMIT 500
  LOOP
    BEGIN
      -- Orders still waiting for a required test or approval are left alone.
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

-- ---------------------------------------------------------------------------
-- 6. Every change an admin makes to the setup is written down
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.log_setup_change()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_old jsonb := CASE WHEN TG_OP = 'INSERT' THEN '{}'::jsonb ELSE to_jsonb(OLD) END;
  v_new jsonb := CASE WHEN TG_OP = 'DELETE' THEN '{}'::jsonb ELSE to_jsonb(NEW) END;
  v_keys text[];
BEGIN
  IF NOT private.is_admin() THEN RETURN NULL; END IF;
  SELECT array_agg(k) INTO v_keys
  FROM (SELECT jsonb_object_keys(v_old || v_new) AS k) x
  WHERE v_old -> k IS DISTINCT FROM v_new -> k
    AND k NOT IN ('updated_at', 'created_at', 'status', 'last_maintenance_at', 'current_speed_mpm', 'total_meters_produced', 'last_generated_at', 'runtime_hours');
  IF v_keys IS NULL THEN RETURN NULL; END IF;
  PERFORM private.admin_log(auth.uid(), TG_TABLE_NAME || '.' || lower(TG_OP), NULL, jsonb_build_object(
    'what', coalesce(v_new ->> 'code', v_old ->> 'code', v_new ->> 'key', v_old ->> 'key', v_new ->> 'name_ar', v_old ->> 'name_ar',
                     v_new ->> 'role_code', v_old ->> 'role_code', v_new ->> 'id', v_old ->> 'id'),
    'before', (SELECT jsonb_object_agg(k, v_old -> k) FROM unnest(v_keys) k WHERE v_old ? k),
    'after', (SELECT jsonb_object_agg(k, v_new -> k) FROM unnest(v_keys) k WHERE v_new ? k)));
  RETURN NULL;
END $$;
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['app_settings', 'factory_roles', 'role_permissions', 'factory_departments', 'factories', 'machines',
                           'failure_codes', 'order_approval_steps', 'machine_internal_stops', 'user_machine_assignments'] LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_log_setup_change ON public.%I', t);
    EXECUTE format('CREATE TRIGGER trg_log_setup_change AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.log_setup_change()', t);
  END LOOP;
END $$;

REVOKE EXECUTE ON FUNCTION public.rpc_order_approvals(uuid), public.rpc_approve_order_step(uuid, uuid, text),
  public.rpc_admin_update_order(uuid, jsonb, text), public.rpc_admin_delete_order(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_order_approvals(uuid), public.rpc_approve_order_step(uuid, uuid, text),
  public.rpc_admin_update_order(uuid, jsonb, text), public.rpc_admin_delete_order(uuid, text) TO authenticated;
REVOKE EXECUTE ON FUNCTION private.auto_close_orders() FROM PUBLIC;

NOTIFY pgrst, 'reload schema';
