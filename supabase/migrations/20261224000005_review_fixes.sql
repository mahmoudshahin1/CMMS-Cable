-- =============================================================================
-- What a full review of the system found, corrected.
--
-- Small changes inside existing functions are made with a helper that replaces one
-- exact piece of text and stops when that piece is not there, so a server with a
-- different version is never half changed. The helper is dropped at the end.
-- =============================================================================

CREATE OR REPLACE FUNCTION private.patch_function(p_fn regprocedure, p_old text, p_new text)
 RETURNS void LANGUAGE plpgsql SET search_path TO ''
AS $$
DECLARE d text := pg_get_functiondef(p_fn);
BEGIN
  IF position(p_new IN d) > 0 THEN RETURN; END IF;       -- already done
  IF position(p_old IN d) = 0 THEN RAISE EXCEPTION '% is not the expected version (missing: %)', p_fn, left(p_old, 80); END IF;
  EXECUTE replace(d, p_old, p_new);
END $$;

-- ---------------------------------------------------------------------------
-- 0. Two older fixes that some servers recorded without running. Safe to repeat.
-- ---------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.admin_apply_profile(
  UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT
);

CREATE OR REPLACE FUNCTION public.admin_apply_profile(
  p_actor_id UUID, p_user_id UUID, p_email TEXT, p_full_name TEXT, p_role TEXT,
  p_department TEXT, p_specialty TEXT, p_employee_code TEXT, p_is_active BOOLEAN,
  p_action TEXT, p_extra_departments TEXT[] DEFAULT NULL
)
RETURNS public.user_profiles
LANGUAGE sql
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT * FROM private.admin_apply_profile(p_actor_id, p_user_id, p_email,
    p_full_name, p_role, p_department, p_specialty, p_employee_code,
    p_is_active, p_action, p_extra_departments);
$$;

REVOKE EXECUTE ON FUNCTION public.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT[])
  FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT[])
  TO service_role;

REVOKE EXECUTE ON FUNCTION private.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT[])
  FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.admin_apply_profile(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT[])
  TO service_role;

-- The new report page asks this view for sub_category. Whatever else the view has stays.
DO $$
DECLARE d text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'v_machine_status_live' AND column_name = 'sub_category') THEN
    PERFORM set_config('search_path', 'public', true);
    d := pg_get_viewdef('public.v_machine_status_live'::regclass, true);
    IF d !~ E'\n +FROM machines m\n' THEN RAISE EXCEPTION 'v_machine_status_live is not the expected version'; END IF;
    EXECUTE 'CREATE OR REPLACE VIEW public.v_machine_status_live WITH (security_invoker = true) AS ' || regexp_replace(d, E'\n +FROM machines m\n', E',\n m.sub_category\n FROM machines m\n');
    PERFORM set_config('search_path', '"$user", public, extensions', true);
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 1. A repair with two trades: the second technician sees the order and does
--    their own half; nobody finishes it for them
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.my_track_order_ids()
 RETURNS SETOF uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT t.work_order_id FROM public.work_order_specialty_tracks t WHERE t.assigned_to = auth.uid() $$;
CREATE INDEX IF NOT EXISTS idx_wo_tracks_assigned ON public.work_order_specialty_tracks (assigned_to) WHERE assigned_to IS NOT NULL;

ALTER POLICY wo_select ON public.work_orders USING (
  (SELECT upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER') OR private.is_maintenance_lead() OR private.is_production_side())
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) = 'OPERATOR') AND machine_id IN (SELECT private.my_department_machine_ids()))
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH'))
      AND (assigned_to_technician_id = (SELECT auth.uid()) OR id IN (SELECT private.my_track_order_ids())))
);
SELECT private.patch_function('private.can_view_work_order(uuid)', 'AND w.assigned_to_technician_id = auth.uid()',
  'AND (w.assigned_to_technician_id = auth.uid() OR w.id IN (SELECT private.my_track_order_ids()))');
SELECT private.patch_function('private.is_assigned_to_machine(text)', 'AND assigned_to_technician_id = auth.uid()',
  'AND (assigned_to_technician_id = auth.uid() OR id IN (SELECT private.my_track_order_ids()))');
SELECT private.patch_function('private.can_write_wo_attachment(text)', 'OR wo.assigned_to_technician_id = auth.uid()',
  'OR wo.assigned_to_technician_id = auth.uid() OR wo.id IN (SELECT private.my_track_order_ids())');
SELECT private.patch_function('private.can_write_wo_attachment(text)', '''SUPERVISOR'', ''MAINTENANCE_SUPERVISOR'')', '''SUPERVISOR'', ''MAINTENANCE_SUPERVISOR'', ''MAINTENANCE_ENGINEER'')');

-- A half is finished only while the order is being repaired, with the same answers the whole order needs.
SELECT private.patch_function('public.rpc_complete_specialty_track(uuid,uuid,text,text,text,text,integer,text)',
  E'  IF v_track.status = ''completed'' THEN\n    RAISE EXCEPTION ''ILLEGAL_STATE: Track % is already completed''',
  E'  IF v_wo.status NOT IN (''inProgress'', ''pendingParts'') THEN\n    RAISE EXCEPTION ''ILLEGAL_STATE: start the repair first (order is %)'', v_wo.status USING errcode = ''P0001'';\n  END IF;\n'
  '  IF NULLIF(TRIM(COALESCE(p_actions_taken, '''')), '''') IS NULL THEN\n    RAISE EXCEPTION ''INVALID_ARGUMENT: actions_taken_required'' USING errcode = ''P0001'';\n  END IF;\n'
  '  IF v_wo.type IN (''breakdown'', ''corrective'') AND private.flow_flag(''require_failure_code'') AND NULLIF(TRIM(COALESCE(p_failure_code, '''')), '''') IS NULL THEN\n    RAISE EXCEPTION ''INVALID_ARGUMENT: failure_code_required'' USING errcode = ''P0001'';\n  END IF;\n\n'
  '  IF v_track.status = ''completed'' THEN\n    RAISE EXCEPTION ''ILLEGAL_STATE: Track % is already completed''');
SELECT private.patch_function('public.rpc_complete_specialty_track(uuid,uuid,text,text,text,text,integer,text)',
  E'    SET status = ''completed'',\n        completed_at = v_now,\n', E'    SET status = ''completed'',\n        assigned_to_technician_id = COALESCE(assigned_to_technician_id, v_track.assigned_to, v_caller_id),\n        completed_at = v_now,\n');

-- Whoever repaired any part of it is not the one who reviews it.
SELECT private.patch_function('public.rpc_close_work_order(uuid,uuid,integer,text,text,text,timestamptz)',
  E'     AND v_current_wo.assigned_to_technician_id IS NOT NULL\n     AND v_current_wo.assigned_to_technician_id = v_caller_id THEN',
  E'     AND (v_current_wo.assigned_to_technician_id = v_caller_id\n          OR EXISTS (SELECT 1 FROM public.work_order_specialty_tracks t WHERE t.work_order_id = p_wo_id AND v_caller_id IN (t.assigned_to, t.completed_by))) THEN');

-- ---------------------------------------------------------------------------
-- 2. A repair that comes back: the machine is counted as stopped again
-- ---------------------------------------------------------------------------
-- The first stop is kept here; the order itself then counts from when it came back.
ALTER TABLE public.work_orders ADD COLUMN IF NOT EXISTS down_since TIMESTAMPTZ;
CREATE TABLE IF NOT EXISTS public.work_order_past_stops (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  work_order_id UUID NOT NULL REFERENCES public.work_orders(id) ON DELETE CASCADE,
  machine_id TEXT NOT NULL,
  started_at TIMESTAMPTZ NOT NULL,
  ended_at TIMESTAMPTZ NOT NULL,
  CHECK (ended_at >= started_at)
);
CREATE INDEX IF NOT EXISTS idx_wo_past_stops_order ON public.work_order_past_stops (work_order_id);
CREATE INDEX IF NOT EXISTS idx_wo_past_stops_machine ON public.work_order_past_stops (machine_id, started_at);
ALTER TABLE public.work_order_past_stops ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.work_order_past_stops FROM anon, authenticated;
GRANT SELECT ON public.work_order_past_stops TO authenticated;
GRANT ALL ON public.work_order_past_stops TO service_role;
DROP POLICY IF EXISTS past_stops_read ON public.work_order_past_stops;
CREATE POLICY past_stops_read ON public.work_order_past_stops FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.work_orders w WHERE w.id = work_order_id));

CREATE OR REPLACE FUNCTION private.keep_order_facts()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NEW.status = OLD.status OR current_setting('cmms.flow_override', true) = 'on' THEN RETURN NEW; END IF;

  IF OLD.status IN ('completed', 'verified', 'verifiedClosed') AND NEW.status IN ('open', 'assigned', 'inProgress', 'pendingParts') THEN
    IF NEW.type = 'breakdown' THEN
      INSERT INTO public.work_order_past_stops (work_order_id, machine_id, started_at, ended_at)
      VALUES (OLD.id, OLD.machine_id, coalesce(OLD.down_since, OLD.created_at),
              greatest(coalesce(OLD.down_since, OLD.created_at), coalesce(OLD.completed_at, OLD.closed_at, OLD.updated_at)));
      NEW.down_since := now();
    END IF;
    NEW.completed_at := NULL;
    NEW.closed_at := NULL;
    NEW.closed_by := NULL;
    NEW.downtime_minutes := NULL;
    -- Opened again: a lead gives it out again, like a new one.
    IF NEW.status = 'open' THEN NEW.assigned_to_technician_id := NULL; END IF;
  END IF;

  IF NEW.status = 'completed' AND EXISTS (SELECT 1 FROM public.work_order_specialty_tracks t
       WHERE t.work_order_id = NEW.id AND t.status <> 'completed' AND t.assigned_to IS NOT NULL AND t.assigned_to IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: incomplete_specialty_tracks' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_keep_order_facts ON public.work_orders;
CREATE TRIGGER trg_keep_order_facts BEFORE UPDATE OF status ON public.work_orders FOR EACH ROW EXECUTE FUNCTION private.keep_order_facts();

CREATE OR REPLACE VIEW public.v_machine_stops WITH (security_invoker = true) AS
SELECT o.machine_id, 'breakdown'::text AS kind,
  tstzrange(coalesce(o.down_since, o.created_at), greatest(coalesce(o.down_since, o.created_at),
    CASE WHEN o.status IN ('completed', 'verified', 'verifiedClosed') THEN coalesce(o.completed_at, o.closed_at, o.updated_at) ELSE now() END)) AS span
FROM public.work_orders o WHERE o.type = 'breakdown'
UNION ALL
SELECT p.machine_id, 'breakdown'::text, tstzrange(p.started_at, p.ended_at) FROM public.work_order_past_stops p
UNION ALL
SELECT l.machine_id,
  CASE WHEN l.is_maintenance_requested OR l.category IN ('mechanicalBreakdown', 'electricalBreakdown', 'utilityFailure') THEN 'breakdown'::text ELSE 'process'::text END,
  tstzrange(l.started_at, greatest(l.started_at, coalesce(l.ended_at, now())))
FROM public.downtime_logs l
UNION ALL
SELECT s.machine_id, 'internal'::text, tstzrange(s.started_at, s.ended_at) FROM public.machine_internal_stops s;

SELECT private.patch_function('public.rpc_stop_events(timestamptz,timestamptz)',
  E'           o.created_at AS started_at,\n           CASE WHEN o.status IN (''completed'', ''verified'', ''verifiedClosed'')\n                THEN greatest(o.created_at, coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at\n    FROM public.work_orders o\n    WHERE o.type = ''breakdown''\n',
  E'           coalesce(o.down_since, o.created_at) AS started_at,\n           CASE WHEN o.status IN (''completed'', ''verified'', ''verifiedClosed'')\n                THEN greatest(coalesce(o.down_since, o.created_at), coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at\n    FROM public.work_orders o\n    WHERE o.type = ''breakdown''\n'
  '    UNION ALL\n    -- The same order, before it came back.\n    SELECT s.id, o.id, o.code, s.machine_id,\n           CASE WHEN o.breakdown_type IN (''mechanical'', ''electrical'', ''mechanical_electrical'') THEN o.breakdown_type ELSE ''unspecified'' END,\n'
  '           o.title, o.root_cause, o.actions_taken, o.assigned_to_technician_id, ''completed'', s.started_at, s.ended_at\n    FROM public.work_order_past_stops s JOIN public.work_orders o ON o.id = s.work_order_id\n');
SELECT private.patch_function('public.rpc_machine_report(timestamptz,timestamptz,text)', 'SELECT o.machine_id, o.created_at, coalesce(o.completed_at',
  'SELECT o.machine_id, coalesce(o.down_since, o.created_at) AS created_at, coalesce(o.completed_at');

-- A breakdown opened again stops the machine again.
SELECT private.patch_function('public.sync_machine_from_work_order()', E'  IF TG_OP = ''INSERT'' AND NEW.type = ''breakdown'' THEN',
  E'  IF NEW.type = ''breakdown'' AND (TG_OP = ''INSERT'' OR (NEW.status = ''open'' AND OLD.status IN (''completed'', ''verified'', ''verifiedClosed''))) THEN');

-- ---------------------------------------------------------------------------
-- 3. Approvals are given when their turn comes
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.step_is_next(p_before text, p_status text)
 RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO ''
AS $$ SELECT CASE p_before WHEN 'assigned' THEN p_status = 'open' WHEN 'inProgress' THEN p_status IN ('open', 'assigned')
  WHEN 'completed' THEN p_status IN ('inProgress', 'pendingParts') ELSE p_status IN ('completed', 'verified') END $$;
SELECT private.patch_function('public.rpc_approve_order_step(uuid,uuid,text)', E'  IF v_step.note_required AND v_note = '''' THEN',
  E'  IF NOT private.step_is_next(v_step.before_status, v_wo.status) THEN RAISE EXCEPTION ''ILLEGAL_STATE: step_too_early'' USING ERRCODE = ''P0001''; END IF;\n  IF v_step.note_required AND v_note = '''' THEN');
SELECT private.patch_function('public.rpc_order_approvals(uuid)', 'a.approved_at IS NULL AND private.may_approve(s.roles, w.machine_id)',
  'a.approved_at IS NULL AND private.step_is_next(s.before_status, w.status) AND private.may_approve(s.roles, w.machine_id)');

-- ---------------------------------------------------------------------------
-- 4. Who may write what
-- ---------------------------------------------------------------------------
-- The stop log is written through its functions only, and by production for its own departments.
REVOKE INSERT, UPDATE, DELETE ON public.downtime_logs FROM anon, authenticated;
CREATE OR REPLACE FUNCTION private.guard_stop_log_department()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND private.is_production_side() AND NOT private.user_owns_department(auth.uid(), private.machine_department(NEW.machine_id)) THEN
    RAISE EXCEPTION 'FORBIDDEN: department_mismatch' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_guard_stop_log_department ON public.downtime_logs;
CREATE TRIGGER trg_guard_stop_log_department BEFORE INSERT OR UPDATE ON public.downtime_logs FOR EACH ROW EXECUTE FUNCTION private.guard_stop_log_department();

-- Photos and voice notes: only who sent a file may send it again, only the admin deletes.
ALTER POLICY "Authorized staff update work order attachments" ON storage.objects
  USING (bucket_id = 'work-order-attachments' AND owner_id = (SELECT auth.uid())::text AND private.can_write_wo_attachment(name))
  WITH CHECK (bucket_id = 'work-order-attachments' AND private.can_write_wo_attachment(name));
ALTER POLICY "Supervisors and admins delete work order attachments" ON storage.objects USING (bucket_id = 'work-order-attachments' AND (SELECT private.is_admin()));
-- The admin still finds the files of an order or a request that was deleted.
ALTER POLICY "Authenticated users view work order attachments" ON storage.objects
  USING (bucket_id = 'work-order-attachments' AND (private.can_read_wo_attachment(name) OR (SELECT private.is_admin())));
ALTER POLICY "Request files: read" ON storage.objects USING (bucket_id = 'request-files' AND (private.can_see_request_file(name) OR (SELECT private.is_admin())));
-- Browsers record voice as webm.
UPDATE storage.buckets SET allowed_mime_types = array_append(allowed_mime_types, 'audio/webm')
WHERE id = 'work-order-attachments' AND allowed_mime_types IS NOT NULL AND NOT 'audio/webm' = ANY (allowed_mime_types);

SELECT private.patch_function('public.rpc_add_work_order_attachment(uuid,uuid,text,text)', E'  IF NOT private.can_write_wo_attachment(v_clean_path) THEN',
  E'  IF NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = ''work-order-attachments'' AND o.name = v_clean_path) THEN\n    RAISE EXCEPTION ''NOT_FOUND: file_not_uploaded'' USING errcode = ''P0002'';\n  END IF;\n\n  IF NOT private.can_write_wo_attachment(v_clean_path) THEN');
SELECT private.patch_function('public.rpc_attach_work_order_voice_note(uuid,uuid,text,timestamptz)', 'v_work_order.assigned_to_technician_id <> v_caller_id', 'v_work_order.assigned_to_technician_id IS DISTINCT FROM v_caller_id');

-- An account that is switched off loses its factory at once, not when its session ends.
SELECT private.patch_function('private.can_access_factory(text)', E'    OR EXISTS (SELECT 1 FROM public.user_factory_access a\n               WHERE a.user_id = auth.uid() AND a.factory_code = p_factory)',
  E'    OR EXISTS (SELECT 1 FROM public.user_factory_access a JOIN public.user_profiles u ON u.id = a.user_id AND u.is_active\n               WHERE a.user_id = auth.uid() AND a.factory_code = p_factory)\n'
  '    -- A plant manager nobody tied to a department or a factory runs all of them.\n'
  '    OR EXISTS (SELECT 1 FROM public.user_profiles u WHERE u.id = auth.uid() AND u.is_active AND upper(coalesce(private.current_app_role(), '''')) = ''PLANT_MANAGER''\n'
  '               AND u.department IS NULL AND NOT EXISTS (SELECT 1 FROM public.user_factory_access x WHERE x.user_id = u.id))');
SELECT private.patch_function('public.rpc_machine_period_report(text,timestamptz,timestamptz)', E'  SELECT upper(coalesce(role, '''')) INTO v_role FROM public.user_profiles WHERE id = v_caller_id;',
  E'  PERFORM private.assert_password_changed();\n  v_role := upper(coalesce(private.current_app_role(), ''''));\n  IF v_role = '''' THEN RAISE EXCEPTION ''FORBIDDEN: account is switched off'' USING errcode = ''42501''; END IF;');

-- Production asks for its own departments, like everywhere else.
SELECT private.patch_function('public.rpc_request_create(uuid,uuid,text,text,text,text,uuid,uuid,boolean,jsonb)', E'  -- A workshop technician sends for the departments their workshop serves.',
  E'  IF v_dept IS NOT NULL AND (NOT private.can_access_department(v_dept) OR (private.is_production_side() AND NOT private.user_owns_department(v_uid, v_dept))) THEN\n    RAISE EXCEPTION ''FORBIDDEN: department_mismatch'' USING ERRCODE = ''42501'';\n  END IF;\n  -- A workshop technician sends for the departments their workshop serves.');

-- ---------------------------------------------------------------------------
-- 5. Passwords the admin sets are first passwords
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.unlock_after_reset()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  DELETE FROM private.login_guard WHERE user_id = NEW.target_user_id;
  IF NEW.target_user_id IS DISTINCT FROM NEW.actor_id THEN
    -- Off and on again: the password that must be changed is the new one.
    UPDATE public.user_profiles SET must_change_password = false WHERE id = NEW.target_user_id AND must_change_password;
    UPDATE public.user_profiles SET must_change_password = true WHERE id = NEW.target_user_id;
  END IF;
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS trg_unlock_after_reset ON public.admin_audit_log;
CREATE TRIGGER trg_unlock_after_reset AFTER INSERT ON public.admin_audit_log
  FOR EACH ROW WHEN (NEW.action IN ('user.reset_password', 'user.create')) EXECUTE FUNCTION private.unlock_after_reset();

-- ---------------------------------------------------------------------------
-- 6. Names. People see who did what without seeing the whole staff list.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_people_names(p_ids uuid[])
 RETURNS TABLE (id uuid, full_name text, role text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT u.id, u.full_name, upper(u.role) FROM public.user_profiles u
  WHERE u.id = ANY (p_ids[1:500]) AND NOT private.must_change_password() AND EXISTS (SELECT 1 FROM public.user_profiles me WHERE me.id = auth.uid() AND me.is_active)
$$;
REVOKE EXECUTE ON FUNCTION public.rpc_people_names(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_people_names(uuid[]) TO authenticated;

-- Which factories a plant manager (or a role like it) sees.
CREATE OR REPLACE FUNCTION public.rpc_admin_set_factories(p_user_id uuid, p_factories text[])
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF NOT EXISTS (SELECT 1 FROM public.user_profiles WHERE id = p_user_id) OR EXISTS (SELECT 1 FROM unnest(p_factories) f WHERE f NOT IN (SELECT code FROM public.factories)) THEN
    RAISE EXCEPTION 'NOT_FOUND: factory' USING ERRCODE = 'P0002';
  END IF;
  DELETE FROM public.user_factory_access WHERE user_id = p_user_id AND factory_code <> ALL (p_factories);
  INSERT INTO public.user_factory_access (user_id, factory_code) SELECT p_user_id, f FROM unnest(p_factories) f ON CONFLICT DO NOTHING;
  PERFORM private.admin_log(auth.uid(), 'user.factories', p_user_id, jsonb_build_object('after', to_jsonb(p_factories)));
END $$;
REVOKE EXECUTE ON FUNCTION public.rpc_admin_set_factories(uuid, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_admin_set_factories(uuid, text[]) TO authenticated;

-- ---------------------------------------------------------------------------
-- 7. Live updates and the old forklift / AC requests
-- ---------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['machine_internal_stops', 'role_permissions', 'pm_schedule'] LOOP
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
       AND NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = t) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
    END IF;
  END LOOP;
END $$;

DO $$
DECLARE r record; v_flow uuid; v_step uuid; v_n int; v_code text;
BEGIN
  FOR r IN SELECT * FROM public.facility_requests f WHERE f.status IN ('open', 'in_progress') AND f.requested_by IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.requests q WHERE q.id = f.id) ORDER BY f.created_at LOOP
    SELECT id, code INTO v_flow, v_code FROM public.request_flows WHERE code = CASE r.kind WHEN 'forklift' THEN 'FL' ELSE 'AC' END;
    SELECT s.id INTO v_step FROM public.request_flow_steps s WHERE s.flow_id = v_flow AND s.route IS NULL ORDER BY s.position LIMIT 1;
    CONTINUE WHEN v_step IS NULL;
    UPDATE public.request_flows SET last_number = last_number + 1 WHERE id = v_flow RETURNING last_number INTO v_n;
    INSERT INTO public.requests (id, code, flow_id, unit_id, title, description, urgent, step_id, created_by, created_at)
    VALUES (r.id, v_code || '-' || lpad(v_n::text, greatest(3, length(v_n::text)), '0'), v_flow, (SELECT u.id FROM public.request_units u WHERE u.id = r.unit_id),
            left(coalesce(nullif(btrim(r.location_text), ''), CASE r.kind WHEN 'forklift' THEN 'فورك ليفت' ELSE 'تكييف' END), 160), r.description, r.urgent, v_step, r.requested_by, r.created_at);
    INSERT INTO public.request_events (request_id, action, actor_id) VALUES (r.id, 'created', r.requested_by);
  END LOOP;
END $$;
CREATE OR REPLACE FUNCTION public.rpc_create_facility_request(p_command_id uuid, p_kind text, p_unit_id uuid, p_location_text text, p_description text, p_urgent boolean DEFAULT false)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN RAISE EXCEPTION 'نزّل نسخة التطبيق الجديدة عشان تبعت الطلب ده' USING ERRCODE = 'P0001'; END $$;

DROP FUNCTION private.patch_function(regprocedure, text, text);
NOTIFY pgrst, 'reload schema';
