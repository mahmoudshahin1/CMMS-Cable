-- Run it in one transaction: psql -1. After 20270103000002's down file.
-- Goes back to the fixed path with its list of approval steps.
-- The steps themselves and what was approved are not brought back from the drawings: take them from the backup made before the update.
DROP TRIGGER IF EXISTS trg_forget_flow_runs ON public.machine_internal_stops;
DROP TRIGGER IF EXISTS trg_forget_flow_runs ON public.requests;
DROP TRIGGER IF EXISTS trg_forget_flow_runs ON public.work_orders;
DROP TRIGGER IF EXISTS trg_request_flow ON public.requests;
DROP TRIGGER IF EXISTS trg_request_flow_done ON public.requests;
DROP TRIGGER IF EXISTS trg_stop_flow ON public.machine_internal_stops;
DROP TRIGGER IF EXISTS trg_task_over ON public.flow_tasks;
DROP TRIGGER IF EXISTS trg_order_notify ON public.work_orders;
DROP POLICY IF EXISTS wo_select_asked ON public.work_orders;
DO $$ BEGIN
  PERFORM cron.unschedule('cmms-flow-tick');
EXCEPTION WHEN others THEN
  NULL;
END $$;
DO $$ BEGIN
  PERFORM cron.schedule('cmms-clean-notifications', '40 2 * * *', $c$DELETE FROM public.notifications WHERE created_at < now() - interval '30 days'$c$);
EXCEPTION WHEN others THEN
  RAISE WARNING 'pg_cron is not available (%).', SQLERRM;
END $$;
DELETE FROM public.notifications WHERE work_order_id IS NULL OR kind IN ('flow', 'flow_task');
ALTER TABLE public.notifications DROP COLUMN flow_run_id, DROP COLUMN flow_task_id, DROP COLUMN subject, DROP COLUMN subject_id, DROP COLUMN whatsapp;
ALTER TABLE public.notifications ALTER COLUMN work_order_id SET NOT NULL;
ALTER TABLE public.notifications DROP CONSTRAINT IF EXISTS notifications_kind_check;
ALTER TABLE public.notifications ADD CONSTRAINT notifications_kind_check CHECK (kind IN ('new_order', 'transferred', 'done', 'came_back'));
-- The tables the steps were in.
CREATE TABLE public.order_approval_steps (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name_ar text NOT NULL,
    name_en text DEFAULT ''::text NOT NULL,
    before_status text NOT NULL,
    roles text[] NOT NULL,
    order_types text[] DEFAULT '{}'::text[] NOT NULL,
    breakdown_types text[] DEFAULT '{}'::text[] NOT NULL,
    priorities text[] DEFAULT '{}'::text[] NOT NULL,
    departments text[] DEFAULT '{}'::text[] NOT NULL,
    note_required boolean DEFAULT false NOT NULL,
    sort integer DEFAULT 0 NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT order_approval_steps_before_status_check CHECK ((before_status = ANY (ARRAY['assigned'::text, 'inProgress'::text, 'completed'::text, 'verifiedClosed'::text]))),
    CONSTRAINT order_approval_steps_name_ar_check CHECK (((char_length(btrim(name_ar)) >= 2) AND (char_length(btrim(name_ar)) <= 80))),
    CONSTRAINT order_approval_steps_roles_check CHECK ((cardinality(roles) > 0))
);
CREATE TABLE public.work_order_approvals (
    work_order_id uuid NOT NULL,
    step_id uuid NOT NULL,
    approved_by uuid NOT NULL,
    approved_at timestamp with time zone DEFAULT now() NOT NULL,
    note text DEFAULT ''::text NOT NULL
);
ALTER TABLE ONLY public.order_approval_steps
    ADD CONSTRAINT order_approval_steps_pkey PRIMARY KEY (id);
ALTER TABLE ONLY public.work_order_approvals
    ADD CONSTRAINT work_order_approvals_pkey PRIMARY KEY (work_order_id, step_id);
CREATE TRIGGER trg_log_setup_change AFTER INSERT OR DELETE OR UPDATE ON public.order_approval_steps FOR EACH ROW EXECUTE FUNCTION private.log_setup_change();
ALTER TABLE ONLY public.work_order_approvals
    ADD CONSTRAINT work_order_approvals_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES auth.users(id);
ALTER TABLE ONLY public.work_order_approvals
    ADD CONSTRAINT work_order_approvals_step_id_fkey FOREIGN KEY (step_id) REFERENCES public.order_approval_steps(id) ON DELETE CASCADE;
ALTER TABLE ONLY public.work_order_approvals
    ADD CONSTRAINT work_order_approvals_work_order_id_fkey FOREIGN KEY (work_order_id) REFERENCES public.work_orders(id) ON DELETE CASCADE;
CREATE POLICY approval_steps_admin ON public.order_approval_steps TO authenticated USING (( SELECT private.is_admin() AS is_admin)) WITH CHECK (( SELECT private.is_admin() AS is_admin));
CREATE POLICY approval_steps_read ON public.order_approval_steps FOR SELECT TO authenticated USING (true);
CREATE POLICY approvals_read ON public.work_order_approvals FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.work_orders w
  WHERE (w.id = work_order_approvals.work_order_id))));
ALTER TABLE public.order_approval_steps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.work_order_approvals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_approval_steps, public.work_order_approvals FROM anon, authenticated;
GRANT ALL ON TABLE public.order_approval_steps TO service_role;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.order_approval_steps TO authenticated;
GRANT ALL ON TABLE public.work_order_approvals TO service_role;
GRANT SELECT ON TABLE public.work_order_approvals TO authenticated;
SET check_function_bodies = off;
-- As they were before.
CREATE OR REPLACE FUNCTION private.approval_steps_for(p_type text, p_breakdown_type text, p_priority text, p_machine_id text)
 RETURNS SETOF order_approval_steps
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT s.* FROM public.order_approval_steps s
  WHERE s.is_active
    AND (s.order_types = '{}' OR p_type = ANY (s.order_types))
    AND (s.breakdown_types = '{}' OR p_breakdown_type = ANY (s.breakdown_types))
    AND (s.priorities = '{}' OR p_priority = ANY (s.priorities))
    AND (s.departments = '{}' OR private.machine_department(p_machine_id) = ANY (s.departments))
  ORDER BY s.sort, s.created_at
$function$;
CREATE OR REPLACE FUNCTION private.auto_close_orders()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
END $function$;
CREATE OR REPLACE FUNCTION private.can_see_request(p_request requests)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT private.is_admin() OR (
    EXISTS (SELECT 1 FROM public.request_flows f WHERE f.id = p_request.flow_id AND f.status IN ('active', 'hidden'))
    AND (
      (p_request.created_by = auth.uid() AND EXISTS (SELECT 1 FROM public.user_profiles u WHERE u.id = auth.uid() AND u.is_active))
      OR upper(coalesce(private.current_app_role(), '')) = 'PLANT_MANAGER'
      OR EXISTS (SELECT 1 FROM public.request_flow_steps s
                 WHERE s.flow_id = p_request.flow_id AND s.actor <> 'requester'
                   AND private.may_do_step(auth.uid(), s, p_request.department, p_request.workshop_id, p_request.created_by))))
$function$;
CREATE OR REPLACE FUNCTION private.can_view_work_order(p_wo_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.work_orders w
    WHERE w.id = p_wo_id
      AND private.can_access_machine(w.machine_id)
      AND (
        upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER')
        OR private.is_maintenance_lead()
        OR private.is_production_side()
        OR (
          upper(coalesce(private.current_app_role(), '')) = 'OPERATOR'
          AND private.user_owns_department(auth.uid(), private.machine_department(w.machine_id))
        )
        OR (
          upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')
          AND (w.assigned_to_technician_id = auth.uid() OR w.id IN (SELECT private.my_track_order_ids()))
        )
      )
  );
$function$;
CREATE OR REPLACE FUNCTION private.flow_flag(p_option text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT coalesce(private.flow_text(p_option)::boolean, true) $function$;
CREATE OR REPLACE FUNCTION private.flow_text(p_option text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT private.setting('order_flow')::jsonb ->> p_option $function$;
CREATE OR REPLACE FUNCTION private.hold_order_flow()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
END $function$;
CREATE OR REPLACE FUNCTION private.may_approve(p_roles text[], p_machine_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT coalesce((
    SELECT upper(u.role) = 'ADMIN' OR (
      upper(u.role) = ANY (p_roles)
      AND (upper(private.effective_role(u.role)) NOT IN ('OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER')
           OR private.user_owns_department(u.id, private.machine_department(p_machine_id))))
    FROM public.user_profiles u WHERE u.id = auth.uid() AND u.is_active), false)
$function$;
CREATE OR REPLACE FUNCTION private.notify_order(p_wo work_orders, p_kind text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_trades text[];
  v_to uuid[];
  v_department text;
  v_title text;
BEGIN
  SELECT m.department, m.code || ' · ' || m.name INTO v_department, v_title
  FROM public.machines m WHERE m.id = p_wo.machine_id;

  IF p_kind = 'done' THEN
    SELECT array_agg(u.id) INTO v_to FROM public.user_profiles u
    WHERE u.is_active
      AND ((upper(private.effective_role(u.role)) = 'PRODUCTION_SUPERVISOR' AND private.user_owns_department(u.id, v_department))
           OR u.id = p_wo.reported_by);
  ELSE
    -- An order nobody has given a trade yet (a corrective one) is told to both.
    v_trades := CASE WHEN p_wo.breakdown_type IN ('mechanical', 'electrical') THEN ARRAY[p_wo.breakdown_type]
                     ELSE ARRAY['mechanical', 'electrical'] END;
    SELECT array_agg(u.id) INTO v_to FROM public.user_profiles u
    WHERE u.is_active
      AND upper(private.effective_role(u.role)) IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR')
      -- No speciality on an account means both trades, as for starting a repair.
      AND lower(btrim(coalesce(u.specialty, ''))) = ANY (v_trades || ARRAY['both', '']);
    -- A trade with nobody in it: the engineers hear of it, so no fault goes unannounced.
    IF v_to IS NULL THEN
      SELECT array_agg(u.id) INTO v_to FROM public.user_profiles u
      WHERE u.is_active AND upper(private.effective_role(u.role)) = 'MAINTENANCE_ENGINEER';
    END IF;
  END IF;

  INSERT INTO public.notifications (user_id, kind, work_order_id, title, body)
  SELECT t.id, p_kind, p_wo.id, coalesce(v_title, ''), coalesce(p_wo.title, '')
  FROM unnest(v_to) AS t(id)
  WHERE t.id IS DISTINCT FROM auth.uid();
END $function$;
CREATE OR REPLACE FUNCTION private.on_order_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  c_open constant text[] := ARRAY['open', 'assigned', 'inProgress', 'pendingParts'];
  c_done constant text[] := ARRAY['completed', 'verified', 'closed', 'verifiedClosed'];
  v_kind text;
BEGIN
  IF NEW.type NOT IN ('breakdown', 'corrective') THEN
    RETURN NULL;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status = ANY (c_open) THEN v_kind := 'new_order'; END IF;
  ELSIF OLD.status = ANY (c_done) AND NEW.status = ANY (c_open) THEN
    v_kind := 'came_back';
  ELSIF OLD.status = ANY (c_open) AND NEW.status = ANY (c_done) THEN
    v_kind := 'done';
  ELSIF NEW.status = ANY (c_open) AND NEW.breakdown_type IS DISTINCT FROM OLD.breakdown_type
        AND coalesce(OLD.breakdown_type, '') <> 'mechanical_electrical' THEN
    -- Also an order that had no trade yet, handed to one.
    v_kind := 'transferred';
  END IF;
  IF v_kind IS NULL THEN RETURN NULL; END IF;
  BEGIN
    PERFORM private.notify_order(NEW, v_kind);
  EXCEPTION WHEN others THEN
    RAISE WARNING 'notification for order % not written: %', NEW.id, SQLERRM;
  END;
  -- A new fault's message waits for the end of the transaction (below).
  IF v_kind = 'new_order' THEN RETURN NULL; END IF;
  BEGIN
    PERFORM private.whatsapp_order(NEW, v_kind);
  EXCEPTION WHEN others THEN
    RAISE WARNING 'whatsapp for order % not sent: %', NEW.id, SQLERRM;
  END;
  RETURN NULL;
END $function$;
CREATE OR REPLACE FUNCTION private.step_is_next(p_before text, p_status text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ SELECT CASE p_before WHEN 'assigned' THEN p_status = 'open' WHEN 'inProgress' THEN p_status IN ('open', 'assigned')
  WHEN 'completed' THEN p_status IN ('inProgress', 'pendingParts') ELSE p_status IN ('completed', 'verified') END $function$;
CREATE OR REPLACE FUNCTION private.whatsapp_order(p_wo work_orders, p_kind text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v private.whatsapp;
  v_machine text;
  v_department text;
  v_params text[];
  v_to text;
  v_request bigint;
  v_when timestamptz := now();
BEGIN
  SELECT * INTO v FROM private.whatsapp;
  IF NOT v.orders_enabled OR p_kind NOT IN ('new_order', 'transferred', 'came_back') THEN RETURN; END IF;
  SELECT m.code || ' ' || m.name, coalesce(d.name_ar, m.department, '') INTO v_machine, v_department
  FROM public.machines m LEFT JOIN public.factory_departments d ON d.code = m.department
  WHERE m.id = p_wo.machine_id;
  -- When the machine failed (a report written offline arrives later); when it came back.
  IF p_kind <> 'came_back' THEN
    v_when := least(now(), coalesce((SELECT min(e.occurred_at) FROM public.work_order_events e
                                     WHERE e.work_order_id = p_wo.id AND e.event_type = 'REPORTED'), p_wo.created_at));
  END IF;
  v_params := ARRAY[
    v_machine, v_department,
    CASE p_wo.breakdown_type WHEN 'electrical' THEN 'كهربا' WHEN 'mechanical' THEN 'ميكانيكا' ELSE 'صيانة' END
      || CASE p_kind WHEN 'transferred' THEN ' (محوّل)' WHEN 'came_back' THEN ' (العطل رجع)' ELSE '' END,
    coalesce((SELECT full_name FROM public.user_profiles WHERE id = p_wo.reported_by), '-'),
    to_char(v_when AT TIME ZONE 'Africa/Cairo', 'HH24:MI DD/MM')];
  -- Those the bell has just told (in this same transaction), and the admin's numbers.
  FOR v_to IN
    SELECT DISTINCT private.wa_number(x.phone) FROM (
      SELECT c.phone FROM public.notifications n JOIN public.user_contacts c ON c.user_id = n.user_id
      WHERE n.work_order_id = p_wo.id AND n.kind = p_kind AND n.created_at = now()
      UNION ALL
      SELECT unnest(v.extra_numbers)) x
    WHERE private.wa_number(x.phone) IS NOT NULL
  LOOP
    v_request := private.whatsapp_send_to(v_to, v.order_template, v_params);
    IF v_request IS NULL THEN RETURN; END IF;
    INSERT INTO private.whatsapp_log (to_number, kind, work_order_id, machine, request_id)
    VALUES (v_to, p_kind, p_wo.id, v_machine, v_request);
  END LOOP;
END $function$;
CREATE OR REPLACE FUNCTION public.rpc_admin_update_order(p_wo_id uuid, p_patch jsonb, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
END $function$;
CREATE OR REPLACE FUNCTION public.rpc_approve_order_step(p_wo_id uuid, p_step_id uuid, p_note text DEFAULT ''::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  IF NOT private.step_is_next(v_step.before_status, v_wo.status) THEN RAISE EXCEPTION 'ILLEGAL_STATE: step_too_early' USING ERRCODE = 'P0001'; END IF;
  IF v_step.note_required AND v_note = '' THEN RAISE EXCEPTION 'INVALID_ARGUMENT: note_required' USING ERRCODE = 'P0001'; END IF;

  INSERT INTO public.work_order_approvals (work_order_id, step_id, approved_by, note)
  VALUES (p_wo_id, p_step_id, auth.uid(), v_note) ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN; END IF;
  UPDATE public.work_orders SET updated_at = now(), version = version + 1 WHERE id = p_wo_id;
  INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
  VALUES (gen_random_uuid(), p_wo_id, 'STEP_APPROVED', auth.uid(), now(), now(), v_wo.status, v_wo.status,
          jsonb_build_object('step_id', p_step_id, 'summary', v_step.name_ar, 'note', v_note));
END $function$;
CREATE OR REPLACE FUNCTION public.rpc_close_work_order(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_comments text DEFAULT NULL::text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_is_cover BOOLEAN := FALSE;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_close') THEN
    RAISE EXCEPTION 'FORBIDDEN: Your role cannot approve and close work orders' USING errcode = '42501';
  END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF private.flow_flag('reviewer_must_differ')
     AND (v_current_wo.assigned_to_technician_id = v_caller_id
          OR EXISTS (SELECT 1 FROM public.work_order_specialty_tracks t WHERE t.work_order_id = p_wo_id AND v_caller_id IN (t.assigned_to, t.completed_by))) THEN
    RAISE EXCEPTION 'FORBIDDEN: reviewer_must_differ' USING errcode = '42501';
  END IF;

  SELECT department INTO v_machine_dept FROM public.machines WHERE id = v_current_wo.machine_id;

  IF private.is_production_side() OR upper(coalesce(v_role, '')) = 'OPERATOR' THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: department_mismatch — Production leads can only close work orders in their own or delegated department'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.work_order_specialty_tracks
    WHERE work_order_id = p_wo_id AND status <> 'completed'
  ) THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: incomplete_specialty_tracks' USING errcode = 'P0001';
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;
  IF v_current_wo.status NOT IN ('completed', 'verified') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot close ticket in status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'verifiedClosed',
      closed_at = v_server_time,
      closed_by = v_caller_id,
      review_note = COALESCE(NULLIF(TRIM(p_comments), ''), review_note),
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'CLOSED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'verifiedClosed',
    jsonb_build_object('comments', p_comments, 'is_cover', v_is_cover),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CLOSE_WORK_ORDER', v_caller_id,
    p_occurred_at, v_server_time, v_result
  );
  RETURN v_result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.rpc_complete_specialty_track(p_command_id uuid, p_wo_id uuid, p_specialty text, p_root_cause text, p_actions_taken text, p_failure_code text DEFAULT NULL::text, p_duration_minutes integer DEFAULT NULL::integer, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_existing JSONB;
  v_track public.work_order_specialty_tracks;
  v_wo public.work_orders;
  v_now TIMESTAMPTZ := NOW();
  v_duration INT;
  v_incomplete INT;
  v_wo_new_status TEXT;
  v_result JSONB;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  SELECT result INTO v_existing FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing IS NOT NULL THEN RETURN v_existing; END IF;

  IF NULLIF(TRIM(COALESCE(p_root_cause, '')), '') IS NULL AND private.flow_flag('require_root_cause') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: root_cause_required' USING errcode = 'P0001';
  END IF;
  IF p_duration_minutes IS NOT NULL AND p_duration_minutes < 0 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: negative_duration' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  SELECT * INTO v_track
  FROM public.work_order_specialty_tracks
  WHERE work_order_id = p_wo_id AND specialty = lower(trim(p_specialty))
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Specialty track % not found on work order %', p_specialty, p_wo_id USING errcode = 'P0002';
  END IF;

  PERFORM private.assert_can_manage_specialty_track(v_caller_id, v_track.specialty, v_track.assigned_to, 'execute');

  IF v_wo.status NOT IN ('inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: start the repair first (order is %)', v_wo.status USING errcode = 'P0001';
  END IF;
  IF v_wo.type IN ('breakdown', 'corrective') AND private.flow_flag('require_failure_code') AND NULLIF(TRIM(COALESCE(p_failure_code, '')), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: failure_code_required' USING errcode = 'P0001';
  END IF;

  IF v_track.status = 'completed' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Track % is already completed', v_track.specialty USING errcode = 'P0001';
  END IF;

  v_duration := COALESCE(
    p_duration_minutes,
    GREATEST(0, ROUND(EXTRACT(EPOCH FROM (v_now - COALESCE(v_track.started_at, v_wo.created_at))) / 60.0)::INT)
  );

  UPDATE public.work_order_specialty_tracks
  SET status = 'completed',
      assigned_to = COALESCE(assigned_to, v_caller_id),
      started_at = COALESCE(started_at, v_now),
      completed_at = v_now,
      completed_by = v_caller_id,
      duration_minutes = v_duration,
      root_cause = NULLIF(TRIM(COALESCE(p_root_cause, '')), ''),
      actions_taken = NULLIF(TRIM(COALESCE(p_actions_taken, '')), ''),
      failure_code = NULLIF(TRIM(COALESCE(p_failure_code, '')), ''),
      notes = NULLIF(TRIM(COALESCE(p_notes, '')), ''),
      updated_at = v_now
  WHERE id = v_track.id
  RETURNING * INTO v_track;

  SELECT COUNT(*) INTO v_incomplete
  FROM public.work_order_specialty_tracks
  WHERE work_order_id = p_wo_id AND status <> 'completed';

  IF v_incomplete = 0 THEN
    v_wo_new_status := 'completed';
    UPDATE public.work_orders
    SET status = 'completed',
        assigned_to_technician_id = COALESCE(assigned_to_technician_id, v_track.assigned_to, v_caller_id),
        completed_at = v_now,
        root_cause = COALESCE(NULLIF(TRIM(COALESCE(root_cause, '')), ''), NULLIF(TRIM(COALESCE(p_root_cause, '')), '')),
        actions_taken = COALESCE(NULLIF(TRIM(COALESCE(actions_taken, '')), ''), NULLIF(TRIM(COALESCE(p_actions_taken, '')), '')),
        failure_code = COALESCE(failure_code, NULLIF(TRIM(COALESCE(p_failure_code, '')), '')),
        downtime_minutes = COALESCE(
          downtime_minutes,
          GREATEST(0, ROUND(EXTRACT(EPOCH FROM (v_now - v_wo.created_at)) / 60.0)::INT)
        ),
        version = version + 1,
        updated_at = v_now
    WHERE id = p_wo_id;
  ELSE
    v_wo_new_status := CASE WHEN v_wo.status IN ('open', 'assigned') THEN 'inProgress' ELSE v_wo.status END;
    UPDATE public.work_orders
    SET status = v_wo_new_status,
        started_at = COALESCE(started_at, v_now),
        version = version + 1,
        updated_at = v_now
    WHERE id = p_wo_id;
  END IF;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at,
    old_status, new_status, payload
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'TRACK_COMPLETED', v_caller_id, v_now, v_now,
    v_wo.status, v_wo_new_status,
    jsonb_build_object(
      'specialty', v_track.specialty,
      'duration_minutes', v_duration,
      'root_cause', TRIM(p_root_cause),
      'failure_code', p_failure_code,
      'notes', p_notes,
      'remaining_tracks', v_incomplete
    )
  );

  v_result := jsonb_build_object(
    'track', to_jsonb(v_track),
    'work_order_status', v_wo_new_status,
    'remaining_tracks', v_incomplete
  );

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'COMPLETE_SPECIALTY_TRACK', v_caller_id, v_now, v_now, v_result
  );

  RETURN v_result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.rpc_complete_work_order(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_root_cause text, p_actions_taken text, p_repair_steps jsonb DEFAULT '[]'::jsonb, p_repair_voice_url text DEFAULT NULL::text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now(), p_failure_code text DEFAULT NULL::text, p_downtime_minutes integer DEFAULT NULL::integer, p_failure_categories text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_completed_at TIMESTAMPTZ;
  v_steps JSONB := COALESCE(p_repair_steps, '[]'::jsonb);
  v_voice_url TEXT := NULLIF(TRIM(COALESCE(p_repair_voice_url, '')), '');
  v_failure_code TEXT := NULLIF(TRIM(COALESCE(p_failure_code, '')), '');
  v_fc_category TEXT;
  v_effective_cats TEXT[];
  v_downtime INT;
  v_root_cause TEXT := NULLIF(TRIM(COALESCE(p_root_cause, '')), '');
  v_missing_required INT := 0;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_execute') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance staff can complete repair' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;

  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.status NOT IN ('inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot complete repair from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  -- root_cause is required for breakdown/corrective; optional for preventive/inspection
  IF v_current_wo.type NOT IN ('preventive', 'inspection') AND v_root_cause IS NULL AND private.flow_flag('require_root_cause') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: root_cause_required' USING errcode = 'P0001';
  END IF;

  -- Where a cause is asked, it is enough. A round or an inspection has no cause: it says what was done.
  IF v_current_wo.type IN ('preventive', 'inspection') AND NULLIF(TRIM(COALESCE(p_actions_taken, '')), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: actions_taken_required' USING errcode = 'P0001';
  END IF;

  -- PM checklist required items check
  IF v_current_wo.pm_template_id IS NOT NULL THEN
    SELECT COUNT(*) INTO v_missing_required
    FROM public.pm_template_items i
    WHERE i.template_id = v_current_wo.pm_template_id AND i.archived_at IS NULL
      AND i.is_required = TRUE
      AND NOT EXISTS (
        SELECT 1 FROM public.pm_readings r
        WHERE r.work_order_id = p_wo_id AND r.item_id = i.id
      );

    IF v_missing_required > 0 THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: pm_checklist_incomplete (% required items missing)', v_missing_required
        USING errcode = 'P0001';
    END IF;
  END IF;

  IF p_failure_categories IS NOT NULL THEN
    SELECT COALESCE(array_agg(DISTINCT lower(trim(c))), '{}'::text[])
    INTO v_effective_cats
    FROM unnest(p_failure_categories) AS c
    WHERE nullif(trim(c), '') IS NOT NULL;

    IF NOT private.are_valid_failure_categories(v_effective_cats) THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_category' USING errcode = 'P0001';
    END IF;
  ELSE
    v_effective_cats := COALESCE(v_current_wo.failure_categories, '{}'::text[]);
  END IF;

  IF v_current_wo.type IN ('breakdown', 'corrective') AND v_failure_code IS NULL AND private.flow_flag('require_failure_code') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: failure_code_required' USING errcode = 'P0001';
  END IF;

  IF v_failure_code IS NOT NULL THEN
    SELECT category INTO v_fc_category
    FROM public.failure_codes
    WHERE code = v_failure_code;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_code (%)' , v_failure_code USING errcode = 'P0001';
    END IF;

    IF coalesce(array_length(v_effective_cats, 1), 0) = 0 THEN
      v_effective_cats := ARRAY[v_fc_category];
    ELSIF NOT (v_fc_category = ANY(v_effective_cats)) THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: failure_code_category_mismatch' USING errcode = 'P0001';
    END IF;
  END IF;

  v_completed_at := COALESCE(v_current_wo.completed_at, v_server_time);

  IF p_downtime_minutes IS NOT NULL THEN
    IF p_downtime_minutes < 0 THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_downtime' USING errcode = 'P0001';
    END IF;
    v_downtime := p_downtime_minutes;
  ELSE
    v_downtime := GREATEST(0, ROUND(EXTRACT(EPOCH FROM (v_completed_at - v_current_wo.created_at)) / 60.0)::INT);
  END IF;

  UPDATE public.work_orders
  SET status = 'completed',
      root_cause = v_root_cause,
      actions_taken = NULLIF(TRIM(COALESCE(p_actions_taken, '')), ''),
      repair_steps = v_steps,
      repair_voice_url = COALESCE(v_voice_url, repair_voice_url),
      failure_code = v_failure_code,
      failure_categories = v_effective_cats,
      downtime_minutes = v_downtime,
      completed_at = v_completed_at,
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPAIR_COMPLETED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'completed',
    jsonb_build_object(
      'root_cause', v_root_cause,
      'actions_taken', NULLIF(TRIM(COALESCE(p_actions_taken, '')), ''),
      'repair_steps', v_steps,
      'repair_voice_url', v_voice_url,
      'failure_code', v_failure_code,
      'failure_categories', v_effective_cats,
      'downtime_minutes', v_downtime
    ),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'COMPLETE_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.rpc_confirm_test_run(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_outcome text DEFAULT 'fixed'::text, p_comments text DEFAULT NULL::text, p_confirmed_downtime_minutes integer DEFAULT NULL::integer, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_department TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_next_status TEXT;
  v_check_entry JSONB;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF private.flow_text('test_run') = 'off' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: the production test step is switched off' USING errcode = 'P0001';
  END IF;
  IF NOT private.can('order_test') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Line Operators, Production Supervisors, or Production Engineers can confirm field test runs'
      USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF p_outcome NOT IN ('fixed', 'needs_followup', 'not_fixed') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: p_outcome must be fixed, needs_followup, or not_fixed'
      USING errcode = 'P0001';
  END IF;

  IF p_outcome IN ('needs_followup', 'not_fixed')
     AND NULLIF(TRIM(COALESCE(p_comments, '')), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: Comments are required when outcome is needs_followup or not_fixed'
      USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  SELECT department INTO v_machine_department
  FROM public.machines WHERE id = v_current_wo.machine_id;
  IF v_machine_department IS NULL
     OR (upper(coalesce(v_role, '')) IN ('OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER')
         AND NOT private.user_owns_department(v_caller_id, v_machine_department)) THEN
    RAISE EXCEPTION 'FORBIDDEN: You can only confirm test runs for machines in your own department'
      USING errcode = '42501';
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;
  IF v_current_wo.status <> 'completed' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot confirm test run when status is % (must be completed)', v_current_wo.status
      USING errcode = 'P0001';
  END IF;

  v_next_status := CASE WHEN p_outcome = 'fixed' THEN 'verified' ELSE 'inProgress' END;
  v_check_entry := jsonb_build_object(
    'at', v_server_time, 'by', v_caller_id, 'outcome', p_outcome,
    'notes', p_comments, 'confirmed_downtime_minutes', p_confirmed_downtime_minutes
  );

  UPDATE public.work_orders
  SET status = v_next_status, checks = checks || v_check_entry,
      version = version + 1, updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id,
    CASE WHEN p_outcome = 'fixed' THEN 'TEST_RUN_PASSED' ELSE 'TEST_RUN_REJECTED' END,
    v_caller_id, p_occurred_at, v_server_time, 'completed', v_next_status,
    v_check_entry, p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CONFIRM_TEST_RUN', v_caller_id,
    p_occurred_at, v_server_time, v_result
  );
  RETURN v_result;
END;
$function$;
DROP FUNCTION IF EXISTS public.rpc_order_approvals(uuid);
CREATE OR REPLACE FUNCTION public.rpc_order_approvals(p_wo_id uuid)
 RETURNS TABLE(step_id uuid, name_ar text, name_en text, before_status text, roles text[], note_required boolean, approved_at timestamp with time zone, approved_by_name text, note text, can_approve boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT s.id, s.name_ar, coalesce(nullif(s.name_en, ''), s.name_ar), s.before_status, s.roles, s.note_required,
         a.approved_at, p.full_name, a.note,
         a.approved_at IS NULL AND private.step_is_next(s.before_status, w.status) AND private.may_approve(s.roles, w.machine_id)
  FROM public.work_orders w
  CROSS JOIN LATERAL private.approval_steps_for(w.type, w.breakdown_type, w.priority, w.machine_id) s
  LEFT JOIN public.work_order_approvals a ON a.work_order_id = w.id AND a.step_id = s.id
  LEFT JOIN public.user_profiles p ON p.id = a.approved_by
  WHERE w.id = p_wo_id AND private.can_view_work_order(w.id) AND NOT private.must_change_password()
$function$;
REVOKE ALL ON FUNCTION public.rpc_order_approvals(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_order_approvals(uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.rpc_order_approvals(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_order_approvals(uuid) TO service_role;
CREATE OR REPLACE FUNCTION public.rpc_reject_completion(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_reason text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
  v_is_cover BOOLEAN := FALSE;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_close') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Supervisors or Engineers can reject repair completion'
      USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_reason IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: reason_required' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  v_machine_dept := private.machine_department(v_current_wo.machine_id);

  IF private.is_production_side() OR upper(coalesce(v_role, '')) = 'OPERATOR' THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: department_mismatch - Production can only reject work orders in their own or delegated department'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  END IF;

  IF private.flow_flag('reviewer_must_differ') AND v_caller_id = v_current_wo.assigned_to_technician_id THEN
    RAISE EXCEPTION 'FORBIDDEN: reviewer_must_differ - Assignee cannot reject their own work order' USING errcode = '42501';
  END IF;
  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;
  IF v_current_wo.status NOT IN ('completed', 'verified') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot reject completion from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'inProgress',
      review_note = v_reason,
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'COMPLETION_REJECTED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'inProgress',
    jsonb_build_object('reason', v_reason, 'is_cover', v_is_cover),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'REJECT_COMPLETION', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.rpc_transfer_order_trade(p_command_id uuid, p_wo_id uuid, p_to text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := auth.uid();
  v_role text;
  v_spec text;
  v_from text;
  v_old public.work_orders;
  v_done jsonb;
  v_now timestamptz := now();
  v_code text;
  v_title text;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_me IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT result INTO v_done FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_done IS NOT NULL THEN RETURN v_done; END IF;
  IF p_to IS NULL OR p_to NOT IN ('mechanical', 'electrical') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: trade' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_old FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND OR NOT private.can_view_work_order(p_wo_id) THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING ERRCODE = 'P0002';
  END IF;
  v_from := coalesce(v_old.breakdown_type,
                     CASE WHEN 'electrical' = ANY (v_old.failure_categories) THEN 'electrical' ELSE 'mechanical' END);

  v_role := private.current_app_role();
  SELECT lower(btrim(coalesce(specialty, ''))) INTO v_spec FROM public.user_profiles WHERE id = v_me;
  -- The engineer moves either way; a supervisor hands over only their own trade's faults.
  IF NOT private.can('order_execute') OR NOT private.is_maintenance_lead()
     OR (v_role <> 'MAINTENANCE_ENGINEER' AND v_spec IN ('mechanical', 'electrical') AND v_spec <> v_from) THEN
    RAISE EXCEPTION 'FORBIDDEN: only the trade that has the fault, or the engineer, can hand it over' USING ERRCODE = '42501';
  END IF;

  IF v_old.status NOT IN ('open', 'assigned', 'inProgress', 'pendingParts') OR v_old.type NOT IN ('breakdown', 'corrective') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: a % order in status % cannot change trade', v_old.type, v_old.status USING ERRCODE = 'P0001';
  END IF;
  IF v_from = 'mechanical_electrical' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: an old order with both trades is finished by each of them' USING ERRCODE = 'P0001';
  END IF;
  IF p_to = v_from THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: the fault is already with %', p_to USING ERRCODE = 'P0001';
  END IF;

  -- A report sent with no text is titled after its trade ("DR01: ميكانيكي"): the title follows.
  -- A title somebody typed is left alone.
  SELECT code INTO v_code FROM public.machines WHERE id = v_old.machine_id;
  v_title := CASE v_old.title
    WHEN v_code || ': ' || CASE v_from WHEN 'electrical' THEN 'كهربائي' ELSE 'ميكانيكي' END
      THEN v_code || ': ' || CASE p_to WHEN 'electrical' THEN 'كهربائي' ELSE 'ميكانيكي' END
    WHEN v_code || ': ' || CASE v_from WHEN 'electrical' THEN 'Electrical' ELSE 'Mechanical' END
      THEN v_code || ': ' || CASE p_to WHEN 'electrical' THEN 'Electrical' ELSE 'Mechanical' END
    ELSE v_old.title END;

  -- The old trade's tracks and helpers go first: the new trade starts clean.
  DELETE FROM public.work_order_specialty_tracks WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_helpers WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_approvals WHERE work_order_id = p_wo_id;

  -- created_at and down_since stay, so the stop keeps counting from the first report.
  UPDATE public.work_orders
  SET breakdown_type = p_to,
      title = v_title,
      failure_categories = ARRAY[p_to],
      failure_code = NULL,
      status = 'open',
      assigned_to_technician_id = NULL,
      assigned_by_supervisor_id = NULL,
      started_at = NULL,
      acknowledged_at = NULL,
      acknowledged_by = NULL,
      -- A partial run ends here; the earlier stop is already on record.
      running_percent = NULL,
      partial_since = NULL,
      down_since = CASE WHEN v_old.partial_since IS NOT NULL THEN v_now ELSE down_since END,
      version = version + 1,
      updated_at = v_now
  WHERE id = p_wo_id;
  PERFORM private.sync_wo_specialty_tracks(p_wo_id, p_to);
  -- Nobody is working on it now, unless another order on the machine is.
  -- An order that was running in part had set the machine's state too, started or not.
  IF v_old.status IN ('inProgress', 'pendingParts') OR v_old.running_percent IS NOT NULL THEN
    UPDATE public.machines m
    SET status = CASE
          -- Somebody is still on another order that has the machine stopped.
          WHEN EXISTS (SELECT 1 FROM public.work_orders o
                 WHERE o.machine_id = m.id AND o.id <> p_wo_id AND o.running_percent IS NULL
                   AND o.status IN ('inProgress', 'pendingParts')) THEN 'underRepair'
          WHEN v_old.type = 'breakdown' OR EXISTS (SELECT 1 FROM public.work_orders o
                 WHERE o.machine_id = m.id AND o.type = 'breakdown' AND o.running_percent IS NULL
                   AND o.status IN ('open', 'assigned')) THEN 'downtimeMaintenance'
          -- A corrective order does not stop a machine once nobody is on it.
          WHEN EXISTS (SELECT 1 FROM public.work_orders o
                 WHERE o.machine_id = m.id AND o.running_percent IS NOT NULL
                   AND o.status IN ('open', 'assigned', 'inProgress', 'pendingParts')) THEN 'partial'
          ELSE 'running' END,
        updated_at = v_now
    WHERE m.id = v_old.machine_id;
  END IF;

  INSERT INTO public.work_order_events (id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload, shift)
  VALUES (gen_random_uuid(), p_wo_id, p_command_id, 'TRADE_CHANGED', v_me, v_now, v_now, v_old.status, 'open',
          jsonb_strip_nulls(jsonb_build_object('from', v_from, 'to', p_to, 'note', nullif(btrim(coalesce(p_note, '')), ''))),
          private.cairo_shift_at(v_now));

  SELECT to_jsonb(w) INTO v_done FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (command_id, work_order_id, command_type, actor_id, created_at, processed_at, result)
  VALUES (p_command_id, p_wo_id, 'TRANSFER_TRADE', v_me, v_now, v_now, v_done);
  RETURN v_done;
END $function$;
CREATE OR REPLACE FUNCTION public.set_default_work_order_due_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_hours numeric;
BEGIN
  IF NEW.due_at IS NULL THEN
    v_hours := coalesce((private.setting('due_hours')::jsonb ->> lower(coalesce(NEW.priority, 'medium')))::numeric, 72);
    NEW.due_at := coalesce(NEW.created_at, now()) + v_hours * interval '1 hour';
  END IF;
  RETURN NEW;
END $function$;
CREATE TRIGGER trg_order_notify AFTER INSERT OR UPDATE OF status, breakdown_type ON public.work_orders FOR EACH ROW EXECUTE FUNCTION private.on_order_notify();
DROP FUNCTION IF EXISTS private.can_see_flow_of(text,uuid) CASCADE;
DROP FUNCTION IF EXISTS private.flow_act(public.flow_runs,jsonb,jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_answer(uuid,text,text,uuid) CASCADE;
DROP FUNCTION IF EXISTS private.flow_asks(uuid,public.flow_tasks) CASCADE;
DROP FUNCTION IF EXISTS private.flow_begin(public.flows,boolean,uuid,boolean,boolean) CASCADE;
DROP FUNCTION IF EXISTS private.flow_end(public.flow_runs,text,text) CASCADE;
DROP FUNCTION IF EXISTS private.flow_facts(text,uuid) CASCADE;
DROP FUNCTION IF EXISTS private.flow_fill(text,jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_fire(text,text,uuid,boolean) CASCADE;
DROP FUNCTION IF EXISTS private.flow_gate(uuid,text) CASCADE;
DROP FUNCTION IF EXISTS private.flow_includes(uuid,jsonb,jsonb,boolean) CASCADE;
DROP FUNCTION IF EXISTS private.flow_is(public.user_profiles,jsonb,jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_last_no(uuid) CASCADE;
DROP FUNCTION IF EXISTS private.flow_next(jsonb,text,text) CASCADE;
DROP FUNCTION IF EXISTS private.flow_node(jsonb,text) CASCADE;
DROP FUNCTION IF EXISTS private.flow_note(uuid,text,text,jsonb,uuid) CASCADE;
DROP FUNCTION IF EXISTS private.flow_order_event(public.work_orders,text,text,uuid,jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_people(jsonb,jsonb,boolean) CASCADE;
DROP FUNCTION IF EXISTS private.flow_pick(public.flows,boolean) CASCADE;
DROP FUNCTION IF EXISTS private.flow_place(uuid,text,boolean) CASCADE;
DROP FUNCTION IF EXISTS private.flow_refuse_order(public.flow_runs) CASCADE;
DROP FUNCTION IF EXISTS private.flow_rules(jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_send_back(public.flow_runs,text) CASCADE;
DROP FUNCTION IF EXISTS private.flow_sent_twice(public.flow_tasks,text,uuid) CASCADE;
DROP FUNCTION IF EXISTS private.flow_settle(uuid,text,boolean) CASCADE;
DROP FUNCTION IF EXISTS private.flow_stage(jsonb,text) CASCADE;
DROP FUNCTION IF EXISTS private.flow_task_json(public.flow_tasks,boolean) CASCADE;
DROP FUNCTION IF EXISTS private.flow_tell(public.flow_runs,jsonb,uuid[],text,text,boolean,uuid) CASCADE;
DROP FUNCTION IF EXISTS private.flow_test(jsonb,jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_tick() CASCADE;
DROP FUNCTION IF EXISTS private.flow_title(jsonb,text) CASCADE;
DROP FUNCTION IF EXISTS private.forget_flow_runs() CASCADE;
DROP FUNCTION IF EXISTS private.is_tester(uuid) CASCADE;
DROP FUNCTION IF EXISTS private.live_rules() CASCADE;
DROP FUNCTION IF EXISTS private.may_answer(uuid,public.flow_tasks) CASCADE;
DROP FUNCTION IF EXISTS private.my_asked_orders() CASCADE;
DROP FUNCTION IF EXISTS private.on_request_flow() CASCADE;
DROP FUNCTION IF EXISTS private.on_stop_flow() CASCADE;
DROP FUNCTION IF EXISTS private.on_task_over() CASCADE;
DROP FUNCTION IF EXISTS private.on_trial_machine(text) CASCADE;
DROP FUNCTION IF EXISTS private.order_rule(uuid,text) CASCADE;
DROP FUNCTION IF EXISTS private.order_rules(uuid) CASCADE;
DROP FUNCTION IF EXISTS private.order_run(uuid) CASCADE;
DROP FUNCTION IF EXISTS private.reaches_factory(public.user_profiles,text) CASCADE;
DROP FUNCTION IF EXISTS private.stage_optional(jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.stage_rank(text) CASCADE;
DROP FUNCTION IF EXISTS private.was_asked(text,uuid) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_answer(uuid,text,text) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_of(text,uuid) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_my_flow_tasks() CASCADE;
DROP TABLE IF EXISTS public.flow_log, public.flow_tasks, public.flow_runs, public.flow_testers, public.flow_versions, public.flows CASCADE;
ALTER TABLE public.machines DROP COLUMN IF EXISTS is_trial;

RESET check_function_bodies;
-- So that the next update puts it in again.
DO $$ BEGIN IF to_regclass('factory_meta.schema_migrations') IS NOT NULL THEN DELETE FROM factory_meta.schema_migrations WHERE version = '20270103000001'; END IF; END $$;
NOTIFY pgrst, 'reload schema';
