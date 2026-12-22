-- Undoes 20261224000005_review_fixes.sql. Orders keep their history, but the stops of orders that were opened again are no longer kept apart.
-- The older, weaker rules on approvals, trades and files come back.
-- Run it in one transaction: psql -1 -f <this file>

SET LOCAL check_function_bodies = off;

DROP TRIGGER IF EXISTS trg_guard_stop_log_department ON public.downtime_logs;
DROP TRIGGER IF EXISTS trg_keep_order_facts ON public.work_orders;
DROP TRIGGER IF EXISTS trg_unlock_after_reset ON public.admin_audit_log;
DROP POLICY IF EXISTS "wo_select" ON public.work_orders;
DROP POLICY IF EXISTS "Authenticated users view work order attachments" ON storage.objects;
DROP POLICY IF EXISTS "Authorized staff update work order attachments" ON storage.objects;
DROP POLICY IF EXISTS "Request files: read" ON storage.objects;
DROP POLICY IF EXISTS "Supervisors and admins delete work order attachments" ON storage.objects;
DROP VIEW IF EXISTS public.v_machine_stops;
DROP TABLE IF EXISTS public.work_order_past_stops CASCADE;
DROP INDEX IF EXISTS public.idx_wo_tracks_assigned;
UPDATE storage.buckets SET allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp', 'audio/mp4', 'audio/mpeg', 'audio/aac', 'audio/wav', 'audio/ogg'] WHERE id = 'work-order-attachments';
DO $$ BEGIN ALTER PUBLICATION supabase_realtime DROP TABLE public.machine_internal_stops; EXCEPTION WHEN undefined_object THEN NULL; END $$;
DO $$ BEGIN ALTER PUBLICATION supabase_realtime DROP TABLE public.pm_schedule; EXCEPTION WHEN undefined_object THEN NULL; END $$;
DO $$ BEGIN ALTER PUBLICATION supabase_realtime DROP TABLE public.role_permissions; EXCEPTION WHEN undefined_object THEN NULL; END $$;

CREATE OR REPLACE FUNCTION private.can_access_factory(p_factory text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT p_factory IS NOT NULL AND (
    private.is_all_factories_role()
    OR EXISTS (SELECT 1 FROM public.user_factory_access a
               WHERE a.user_id = auth.uid() AND a.factory_code = p_factory)
    OR EXISTS (SELECT 1 FROM public.user_profiles up
               JOIN public.factory_departments d
                 ON d.code = up.department OR d.code = ANY (up.extra_departments)
               WHERE up.id = auth.uid() AND up.is_active AND d.factory_code = p_factory)
    OR EXISTS (SELECT 1 FROM public.department_delegations dd
               JOIN public.factory_departments d ON d.code = dd.department
               WHERE dd.delegate_user_id = auth.uid() AND dd.revoked_at IS NULL
                 AND now() >= dd.starts_at AND now() < dd.ends_at
                 AND d.factory_code = p_factory)
  );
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
          AND private.machine_department(w.machine_id) = private.current_app_department()
        )
        OR (
          upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')
          AND w.assigned_to_technician_id = auth.uid()
        )
      )
  );
$function$;

CREATE OR REPLACE FUNCTION private.can_write_wo_attachment(p_object_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.work_orders wo
    JOIN public.machines m ON m.id = wo.machine_id
    WHERE wo.id = private.attachment_work_order_id(p_object_name)
      AND private.can_access_factory(m.factory_code)
      AND (
        upper(coalesce(private.current_app_role(), '')) IN
          ('ADMIN', 'PLANT_MANAGER', 'SUPERVISOR', 'MAINTENANCE_SUPERVISOR')
        OR m.department = private.current_app_department()
        OR wo.assigned_to_technician_id = auth.uid()
        OR wo.reported_by = auth.uid()
      )
  );
$function$;

CREATE OR REPLACE FUNCTION private.is_assigned_to_machine(p_machine_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.work_orders
    WHERE machine_id = p_machine_id
      AND assigned_to_technician_id = auth.uid()
      AND status IN ('assigned', 'inProgress', 'pendingParts')
  );
$function$;

CREATE OR REPLACE FUNCTION private.unlock_after_reset()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  DELETE FROM private.login_guard WHERE user_id = NEW.target_user_id;
  RETURN NULL;
END $function$;

CREATE OR REPLACE FUNCTION public.rpc_add_work_order_attachment(p_command_id uuid, p_wo_id uuid, p_storage_path text, p_kind text DEFAULT 'photo'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_existing_cmd JSONB;
  v_clean_path TEXT := NULLIF(BTRIM(COALESCE(p_storage_path, '')), '');
  v_kind TEXT := LOWER(BTRIM(COALESCE(p_kind, '')));
  v_wo_status TEXT;
  v_att_row RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF v_kind NOT IN ('photo', 'voice') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_attachment_kind' USING errcode = 'P0001';
  END IF;

  IF v_clean_path IS NULL OR LEFT(v_clean_path, LENGTH(p_wo_id::TEXT) + 1) <> (p_wo_id::TEXT || '/') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: storage_path_prefix_mismatch' USING errcode = 'P0001';
  END IF;

  IF NOT private.can_write_wo_attachment(v_clean_path) THEN
    RAISE EXCEPTION 'FORBIDDEN: cannot_attach_to_work_order' USING errcode = '42501';
  END IF;

  SELECT status INTO v_wo_status FROM public.work_orders WHERE id = p_wo_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  INSERT INTO public.work_order_attachments (
    work_order_id, kind, storage_path, uploaded_by, created_at
  ) VALUES (
    p_wo_id, v_kind, v_clean_path, v_caller_id, v_server_time
  )
  ON CONFLICT (storage_path) DO NOTHING
  RETURNING * INTO v_att_row;

  IF v_att_row IS NULL THEN
    SELECT * INTO v_att_row
    FROM public.work_order_attachments
    WHERE storage_path = v_clean_path;
  END IF;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'PHOTO_ATTACHED', v_caller_id,
    v_server_time, v_server_time, v_wo_status, v_wo_status,
    jsonb_build_object(
      'attachment_id', v_att_row.id,
      'storage_path', v_clean_path,
      'kind', v_kind
    )
  );

  v_result := to_jsonb(v_att_row);

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ADD_ATTACHMENT', v_caller_id, v_server_time, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;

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
  IF v_step.note_required AND v_note = '' THEN RAISE EXCEPTION 'INVALID_ARGUMENT: note_required' USING ERRCODE = 'P0001'; END IF;

  INSERT INTO public.work_order_approvals (work_order_id, step_id, approved_by, note)
  VALUES (p_wo_id, p_step_id, auth.uid(), v_note) ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN; END IF;
  UPDATE public.work_orders SET updated_at = now(), version = version + 1 WHERE id = p_wo_id;
  INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
  VALUES (gen_random_uuid(), p_wo_id, 'STEP_APPROVED', auth.uid(), now(), now(), v_wo.status, v_wo.status,
          jsonb_build_object('step_id', p_step_id, 'summary', v_step.name_ar, 'note', v_note));
END $function$;

CREATE OR REPLACE FUNCTION public.rpc_attach_work_order_voice_note(p_command_id uuid, p_wo_id uuid, p_voice_note_url text, p_occurred_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_existing_cmd JSONB;
  v_work_order public.work_orders%ROWTYPE;
  v_result JSONB;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF p_voice_note_url IS NULL OR
     split_part(p_voice_note_url, '/', 1) <> p_wo_id::text THEN
    RAISE EXCEPTION 'FORBIDDEN: Voice note path does not match work order' USING errcode = '42501';
  END IF;

  SELECT * INTO v_work_order
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order does not exist' USING errcode = 'P0002';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM storage.objects
    WHERE bucket_id = 'work-order-attachments'
      AND name = p_voice_note_url
  ) THEN
    RAISE EXCEPTION 'NOT_FOUND: Uploaded voice note does not exist' USING errcode = 'P0002';
  END IF;

  IF v_work_order.reported_by <> v_caller_id
     AND v_work_order.assigned_to_technician_id <> v_caller_id
     AND private.current_app_role() NOT IN (
       'ADMIN', 'admin', 'PLANT_MANAGER', 'plant_manager', 'SUPERVISOR',
       'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor'
     ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Caller cannot attach voice note to work order' USING errcode = '42501';
  END IF;

  UPDATE public.work_orders
  SET voice_note_url = p_voice_note_url,
      updated_at = NOW()
  WHERE id = p_wo_id;

  SELECT to_jsonb(w) INTO v_result
  FROM public.work_orders w
  WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'VOICE_NOTE_ATTACHED', v_caller_id,
    p_occurred_at, NOW(), v_work_order.status, v_work_order.status,
    jsonb_build_object('voice_note_url', p_voice_note_url)
  );

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ATTACH_WORK_ORDER_VOICE_NOTE', v_caller_id,
    p_occurred_at, NOW(), v_result
  );

  RETURN v_result;
END;
$function$;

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
     AND v_current_wo.assigned_to_technician_id IS NOT NULL
     AND v_current_wo.assigned_to_technician_id = v_caller_id THEN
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

CREATE OR REPLACE FUNCTION public.rpc_create_facility_request(p_command_id uuid, p_kind text, p_unit_id uuid, p_location_text text, p_description text, p_urgent boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_uid uuid := auth.uid(); v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED' USING errcode = '42501'; END IF;
  IF private.must_change_password() THEN RAISE EXCEPTION 'PASSWORD_CHANGE_REQUIRED' USING errcode = '42501'; END IF;
  IF p_kind NOT IN ('forklift','ac') THEN RAISE EXCEPTION 'VALIDATION: bad kind' USING errcode = '22023'; END IF;
  IF p_unit_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.facility_units WHERE id = p_unit_id AND kind = p_kind) THEN
    RAISE EXCEPTION 'VALIDATION: unit does not match kind' USING errcode = '22023';
  END IF;
  IF p_command_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(p_command_id::text, 0));
    SELECT id INTO v_id FROM public.facility_requests WHERE command_id = p_command_id;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;
  INSERT INTO public.facility_requests (command_id, kind, unit_id, location_text, description, urgent, requested_by)
  VALUES (p_command_id, p_kind, p_unit_id, left(coalesce(p_location_text,''), 200), left(coalesce(p_description,''), 1000), coalesce(p_urgent,false), v_uid)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_machine_period_report(p_machine_id text, p_from timestamp with time zone, p_to timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine RECORD;
  v_period_hours NUMERIC;
  v_breakdown_count INT := 0;
  v_total_wos INT := 0;
  v_closed_count INT := 0;
  v_total_dt INT := 0;
  v_breakdown_dt INT := 0;
  v_mttr NUMERIC;
  v_mtbf NUMERIC;
  v_work_orders JSONB;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  IF p_from IS NULL OR p_to IS NULL OR p_from >= p_to THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: p_from must be strictly before p_to' USING errcode = 'P0001';
  END IF;

  SELECT id, code, name, department, status
  INTO v_machine
  FROM public.machines
  WHERE id = p_machine_id OR code = p_machine_id
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Machine % not found', p_machine_id USING errcode = 'P0002';
  END IF;

  IF NOT private.can_access_machine(v_machine.id) THEN
    RAISE EXCEPTION 'FORBIDDEN: machine belongs to a factory you cannot access' USING errcode = '42501';
  END IF;

  SELECT upper(coalesce(role, '')) INTO v_role FROM public.user_profiles WHERE id = v_caller_id;
  IF v_role = 'OPERATOR' AND NOT private.user_owns_department(v_caller_id, v_machine.department) THEN
    RAISE EXCEPTION 'FORBIDDEN: Operators can only read machines in their own department' USING errcode = '42501';
  END IF;

  v_period_hours := GREATEST(EXTRACT(EPOCH FROM (p_to - p_from)) / 3600.0, 0.0);

  SELECT
    count(*)::int,
    count(*) FILTER (WHERE w.type = 'breakdown')::int,
    count(*) FILTER (WHERE w.status = 'verifiedClosed')::int,
    COALESCE(sum(w.downtime_minutes) FILTER (WHERE w.downtime_minutes IS NOT NULL), 0)::int,
    COALESCE(sum(w.downtime_minutes) FILTER (WHERE w.type = 'breakdown' AND w.downtime_minutes IS NOT NULL), 0)::int,
    ROUND(AVG(w.downtime_minutes) FILTER (WHERE w.status IN ('completed', 'verified', 'verifiedClosed') AND w.downtime_minutes IS NOT NULL)::numeric, 1)
  INTO v_total_wos, v_breakdown_count, v_closed_count, v_total_dt, v_breakdown_dt, v_mttr
  FROM public.work_orders w
  WHERE w.machine_id = v_machine.id
    AND w.created_at >= p_from
    AND w.created_at < p_to;

  IF v_breakdown_count > 0 THEN
    v_mtbf := ROUND(GREATEST(v_period_hours - (v_breakdown_dt / 60.0), 0.0)::numeric / v_breakdown_count, 1);
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', w.id,
        'title', w.title,
        'description', w.description,
        'type', w.type,
        'status', w.status,
        'priority', w.priority,
        'failure_categories', w.failure_categories,
        'failure_code', w.failure_code,
        'root_cause', w.root_cause,
        'actions_taken', w.actions_taken,
        'downtime_minutes', w.downtime_minutes,
        'created_at', w.created_at,
        'started_at', w.started_at,
        'completed_at', w.completed_at,
        'closed_at', w.closed_at,
        'reported_by_name', rep.full_name,
        'assigned_to_name', tech.full_name,
        'closed_by_name', cls.full_name,
        'events', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'event_type', e.event_type,
              'actor_name', act.full_name,
              'shift', e.shift,
              'is_cover', e.is_cover,
              'occurred_at', e.occurred_at,
              'old_status', e.old_status,
              'new_status', e.new_status,
              'payload', e.payload
            ) ORDER BY e.received_at ASC, e.id ASC
          )
          FROM public.work_order_events e
          LEFT JOIN public.user_profiles act ON act.id = e.actor_id
          WHERE e.work_order_id = w.id
        ), '[]'::jsonb)
      ) ORDER BY w.created_at DESC
    ),
    '[]'::jsonb
  )
  INTO v_work_orders
  FROM public.work_orders w
  LEFT JOIN public.user_profiles rep ON rep.id = w.reported_by
  LEFT JOIN public.user_profiles tech ON tech.id = w.assigned_to_technician_id
  LEFT JOIN public.user_profiles cls ON cls.id = w.closed_by
  WHERE w.machine_id = v_machine.id
    AND w.created_at >= p_from
    AND w.created_at < p_to;

  RETURN jsonb_build_object(
    'machine', jsonb_build_object(
      'id', v_machine.id,
      'code', v_machine.code,
      'name', v_machine.name,
      'department', v_machine.department,
      'status', v_machine.status
    ),
    'period_from', p_from,
    'period_to', p_to,
    'total_work_orders', v_total_wos,
    'breakdown_count', v_breakdown_count,
    'closed_count', v_closed_count,
    'total_downtime_minutes', v_total_dt,
    'mtbf_hours', v_mtbf,
    'mttr_minutes', v_mttr,
    'work_orders', v_work_orders
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_machine_report(p_from timestamp with time zone, p_to timestamp with time zone, p_department text DEFAULT NULL::text)
 RETURNS TABLE(machine_id text, code text, name text, department text, status text, calendar_hours numeric, running_hours numeric, downtime_hours numeric, breakdown_count integer, mechanical_count integer, electrical_count integer, both_count integer, internal_stop_hours numeric, internal_stop_count integer, finished_count integer, finished_hours numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  WITH win AS (
    SELECT p_from AS ws, p_to AS we, tstzrange(p_from, greatest(p_from, least(now(), p_to))) AS period
  ), merged AS (
    SELECT s.machine_id,
           range_agg(s.span * w.period) AS all_spans,
           range_agg(s.span * w.period) FILTER (WHERE s.kind = 'breakdown') AS breakdown_spans,
           range_agg(s.span * w.period) FILTER (WHERE s.kind = 'internal') AS internal_spans,
           count(*) FILTER (WHERE s.kind = 'internal') AS internal_cnt
    FROM public.v_machine_stops s CROSS JOIN win w
    WHERE s.span && w.period
    GROUP BY s.machine_id
  ), wo AS (
    SELECT o.machine_id, count(*) AS total,
           count(*) FILTER (WHERE o.breakdown_type = 'mechanical') AS mech,
           count(*) FILTER (WHERE o.breakdown_type = 'electrical') AS elec,
           count(*) FILTER (WHERE o.breakdown_type = 'mechanical_electrical') AS both
    FROM public.work_orders o CROSS JOIN win w
    WHERE o.type = 'breakdown' AND o.created_at >= w.ws AND o.created_at < w.we
    GROUP BY o.machine_id
  ), fin AS (
    SELECT f.machine_id, count(*) AS total, sum(extract(epoch FROM f.done_at - f.created_at)) / 3600.0 AS hours
    FROM (
      SELECT o.machine_id, o.created_at, coalesce(o.completed_at, o.closed_at, o.updated_at) AS done_at
      FROM public.work_orders o
      WHERE o.type = 'breakdown' AND o.status IN ('completed', 'verified', 'verifiedClosed')
    ) f CROSS JOIN win w
    WHERE f.done_at >= greatest(w.ws, f.created_at) AND f.done_at < w.we
    GROUP BY f.machine_id
  )
  SELECT m.id, m.code, m.name, m.department, m.status,
    round(c.cal_h, 2),
    round(greatest(c.cal_h - coalesce(public.span_hours(g.all_spans), 0), 0), 2),
    round(coalesce(public.span_hours(g.breakdown_spans), 0), 2),
    coalesce(wo.total, 0)::int, coalesce(wo.mech, 0)::int, coalesce(wo.elec, 0)::int, coalesce(wo.both, 0)::int,
    round(coalesce(public.span_hours(g.internal_spans), 0), 2), coalesce(g.internal_cnt, 0)::int,
    coalesce(fin.total, 0)::int, round(coalesce(fin.hours, 0), 2)
  FROM public.machines m
  CROSS JOIN win w
  CROSS JOIN LATERAL (
    SELECT coalesce(extract(epoch FROM upper(w.period) - lower(w.period)), 0) / 3600.0 AS cal_h
  ) c
  LEFT JOIN merged g ON g.machine_id = m.id
  LEFT JOIN wo ON wo.machine_id = m.id
  LEFT JOIN fin ON fin.machine_id = m.id
  WHERE p_department IS NULL OR m.department = p_department
  ORDER BY m.department, m.code;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_order_approvals(p_wo_id uuid)
 RETURNS TABLE(step_id uuid, name_ar text, name_en text, before_status text, roles text[], note_required boolean, approved_at timestamp with time zone, approved_by_name text, note text, can_approve boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT s.id, s.name_ar, coalesce(nullif(s.name_en, ''), s.name_ar), s.before_status, s.roles, s.note_required,
         a.approved_at, p.full_name, a.note,
         a.approved_at IS NULL AND private.may_approve(s.roles, w.machine_id)
  FROM public.work_orders w
  CROSS JOIN LATERAL private.approval_steps_for(w.type, w.breakdown_type, w.priority, w.machine_id) s
  LEFT JOIN public.work_order_approvals a ON a.work_order_id = w.id AND a.step_id = s.id
  LEFT JOIN public.user_profiles p ON p.id = a.approved_by
  WHERE w.id = p_wo_id AND private.can_view_work_order(w.id) AND NOT private.must_change_password()
$function$;

CREATE OR REPLACE FUNCTION public.rpc_request_create(p_id uuid, p_flow_id uuid, p_title text, p_description text DEFAULT ''::text, p_department text DEFAULT NULL::text, p_machine_id text DEFAULT NULL::text, p_unit_id uuid DEFAULT NULL::uuid, p_workshop_id uuid DEFAULT NULL::uuid, p_urgent boolean DEFAULT false, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_flow public.request_flows;
  v_step uuid;
  v_dept text := p_department;
  v_code text;
  v_data jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  -- The same request sent twice by a weak connection is one request.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_id::text, 0));
  SELECT code INTO v_code FROM public.requests WHERE id = p_id AND created_by = v_uid;
  IF FOUND THEN RETURN v_code; END IF;

  SELECT * INTO v_flow FROM public.request_flows WHERE id = p_flow_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: flow' USING ERRCODE = 'P0002'; END IF;
  IF NOT private.may_send_request(v_uid, v_flow) THEN RAISE EXCEPTION 'FORBIDDEN: Your role cannot send this request' USING ERRCODE = '42501'; END IF;
  IF p_machine_id IS NOT NULL THEN
    v_dept := private.machine_department(p_machine_id);
    IF v_dept IS NULL THEN RAISE EXCEPTION 'NOT_FOUND: machine' USING ERRCODE = 'P0002'; END IF;
  ELSIF v_dept IS NULL THEN
    v_dept := private.current_app_department();
  END IF;
  IF v_flow.target = 'machine' AND p_machine_id IS NULL AND v_dept IS NULL THEN
    RAISE EXCEPTION 'VALIDATION: department_required' USING ERRCODE = '22023';
  END IF;
  IF p_unit_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.request_units WHERE id = p_unit_id AND flow_id = p_flow_id) THEN
    RAISE EXCEPTION 'VALIDATION: unit' USING ERRCODE = '22023';
  END IF;
  -- A workshop technician sends for the departments their workshop serves.
  IF v_flow.creator_workshop AND NOT private.is_admin() AND NOT EXISTS (
       SELECT 1 FROM public.workshop_members m JOIN public.workshop_departments d ON d.workshop_id = m.workshop_id
       WHERE m.user_id = v_uid AND d.department = v_dept)
     AND NOT upper((SELECT role FROM public.user_profiles WHERE id = v_uid)) = ANY (v_flow.creator_roles) THEN
    RAISE EXCEPTION 'FORBIDDEN: this department is not served by your workshop' USING ERRCODE = '42501';
  END IF;
  v_data := private.request_answers(v_flow.fields, '', coalesce(p_data, '{}'));
  SELECT s.id INTO v_step FROM public.request_flow_steps s WHERE s.flow_id = p_flow_id AND s.route IS NULL ORDER BY s.position LIMIT 1;
  IF v_step IS NULL THEN RAISE EXCEPTION 'VALIDATION: flow_has_no_steps' USING ERRCODE = '22023'; END IF;

  UPDATE public.request_flows SET last_number = last_number + 1 WHERE id = p_flow_id RETURNING last_number INTO v_flow.last_number;
  v_code := v_flow.code || '-' || lpad(v_flow.last_number::text, greatest(3, length(v_flow.last_number::text)), '0');
  INSERT INTO public.requests (id, code, flow_id, department, machine_id, unit_id, workshop_id, title, description, data, urgent, step_id, created_by)
  VALUES (p_id, v_code, p_flow_id, v_dept, p_machine_id, p_unit_id, p_workshop_id, btrim(p_title), left(btrim(coalesce(p_description, '')), 2000), v_data, coalesce(p_urgent, false), v_step, v_uid);
  INSERT INTO public.request_events (request_id, action, actor_id) VALUES (p_id, 'created', v_uid);
  RETURN v_code;
END $function$;

CREATE OR REPLACE FUNCTION public.rpc_stop_events(p_from timestamp with time zone, p_to timestamp with time zone)
 RETURNS TABLE(event_id uuid, work_order_id uuid, work_order_code text, machine_id text, code text, name text, department text, kind text, title text, cause text, action_taken text, technician text, status text, started_at timestamp with time zone, ended_at timestamp with time zone, hours numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  WITH events AS (
    SELECT o.id AS event_id, o.id AS work_order_id, o.code AS work_order_code, o.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical')
                THEN o.breakdown_type ELSE 'unspecified' END AS kind,
           o.title, o.root_cause AS cause, o.actions_taken AS action_taken, o.assigned_to_technician_id AS person, o.status,
           o.created_at AS started_at,
           CASE WHEN o.status IN ('completed', 'verified', 'verifiedClosed')
                THEN greatest(o.created_at, coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at
    FROM public.work_orders o
    WHERE o.type = 'breakdown'
    UNION ALL
    SELECT s.id, NULL, NULL, s.machine_id, 'internal', s.reason, s.category, NULL, NULL, 'closed', s.started_at, s.ended_at
    FROM public.machine_internal_stops s
    UNION ALL
    -- Old downtime log entries that never became a work order.
    SELECT l.id, NULL, NULL, l.machine_id,
           CASE l.category WHEN 'mechanicalBreakdown' THEN 'mechanical' WHEN 'electricalBreakdown' THEN 'electrical'
                ELSE CASE WHEN l.is_maintenance_requested OR l.category = 'utilityFailure' THEN 'unspecified' ELSE 'internal' END END,
           l.reason, NULL, NULL, NULL, CASE WHEN l.ended_at IS NULL THEN 'open' ELSE 'closed' END, l.started_at, l.ended_at
    FROM public.downtime_logs l
    WHERE l.work_order_id IS NULL
  )
  SELECT e.event_id, e.work_order_id, e.work_order_code, m.id, m.code, m.name, m.department,
         e.kind, coalesce(e.title, ''), coalesce(e.cause, ''), coalesce(e.action_taken, ''), coalesce(p.full_name, ''), e.status,
         e.started_at, e.ended_at,
         round(extract(epoch FROM least(coalesce(e.ended_at, now()), p_to, now()) - greatest(e.started_at, p_from))::numeric / 3600, 2)
  FROM events e
  JOIN public.machines m ON m.id = e.machine_id
  LEFT JOIN public.user_profiles p ON p.id = e.person
  WHERE e.started_at < p_to AND e.started_at <= now() AND coalesce(e.ended_at, now()) >= p_from
  ORDER BY e.started_at DESC
  LIMIT 1000;
$function$;

CREATE OR REPLACE FUNCTION public.sync_machine_from_work_order()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_has_active_breakdown BOOLEAN;
BEGIN
  -- When a breakdown work order is created, machine enters maintenance downtime
  IF TG_OP = 'INSERT' AND NEW.type = 'breakdown' THEN
    UPDATE public.machines
    SET status = 'downtimeMaintenance',
        updated_at = NOW()
    WHERE id = NEW.machine_id;

  -- When work order moves to inProgress, machine enters underRepair
  ELSIF NEW.status = 'inProgress' AND (TG_OP = 'INSERT' OR OLD.status <> 'inProgress') THEN
    UPDATE public.machines
    SET status = 'underRepair',
        updated_at = NOW()
    WHERE id = NEW.machine_id;

  -- When work order is completed or closed, check if ANY OTHER active breakdown ticket exists
  ELSIF (NEW.status IN ('completed', 'verified', 'verifiedClosed'))
        AND (TG_OP = 'UPDATE' AND OLD.status NOT IN ('completed', 'verified', 'verifiedClosed')) THEN

    -- Check if any other active breakdown ticket exists for this machine
    SELECT EXISTS (
      SELECT 1 FROM public.work_orders
      WHERE machine_id = NEW.machine_id
        AND id <> NEW.id
        AND type = 'breakdown'
        AND status IN ('open', 'assigned', 'inProgress', 'pendingParts')
    ) INTO v_has_active_breakdown;

    -- Only restore running status if NO OTHER active breakdown remains
    IF NOT v_has_active_breakdown THEN
      UPDATE public.machines
      SET status = 'running',
          last_maintenance_at = COALESCE(NEW.closed_at, NEW.completed_at, NOW()),
          updated_at = NOW()
      WHERE id = NEW.machine_id;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

DROP FUNCTION IF EXISTS private.guard_stop_log_department() CASCADE;
DROP FUNCTION IF EXISTS private.keep_order_facts() CASCADE;
DROP FUNCTION IF EXISTS private.my_track_order_ids() CASCADE;
DROP FUNCTION IF EXISTS private.step_is_next(text, text) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_admin_set_factories(uuid, text[]) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_people_names(uuid[]) CASCADE;
ALTER TABLE public.work_orders DROP COLUMN IF EXISTS down_since;
GRANT INSERT, UPDATE ON TABLE public.downtime_logs TO authenticated;

CREATE VIEW public.v_machine_stops WITH (security_invoker=true) AS
 SELECT o.machine_id,
    'breakdown'::text AS kind,
    tstzrange(o.created_at, GREATEST(o.created_at,
        CASE
            WHEN (o.status = ANY (ARRAY['completed'::text, 'verified'::text, 'verifiedClosed'::text])) THEN COALESCE(o.completed_at, o.closed_at, o.updated_at)
            ELSE now()
        END)) AS span
   FROM work_orders o
  WHERE (o.type = 'breakdown'::text)
UNION ALL
 SELECT l.machine_id,
        CASE
            WHEN (l.is_maintenance_requested OR (l.category = ANY (ARRAY['mechanicalBreakdown'::text, 'electricalBreakdown'::text, 'utilityFailure'::text]))) THEN 'breakdown'::text
            ELSE 'process'::text
        END AS kind,
    tstzrange(l.started_at, GREATEST(l.started_at, COALESCE(l.ended_at, now()))) AS span
   FROM downtime_logs l
UNION ALL
 SELECT s.machine_id,
    'internal'::text AS kind,
    tstzrange(s.started_at, s.ended_at) AS span
   FROM machine_internal_stops s;
REVOKE ALL ON public.v_machine_stops FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.v_machine_stops TO authenticated;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.v_machine_stops TO service_role;

CREATE POLICY wo_select ON public.work_orders AS PERMISSIVE FOR SELECT TO authenticated
  USING ((( SELECT ((upper(COALESCE(private.current_app_role(), ''::text)) = ANY (ARRAY['ADMIN'::text, 'PLANT_MANAGER'::text])) OR private.is_maintenance_lead() OR private.is_production_side())) OR (( SELECT (upper(COALESCE(private.current_app_role(), ''::text)) = 'OPERATOR'::text)) AND (machine_id IN ( SELECT private.my_department_machine_ids() AS my_department_machine_ids))) OR (( SELECT (upper(COALESCE(private.current_app_role(), ''::text)) = ANY (ARRAY['TECHNICIAN'::text, 'MAINTENANCE_TECH'::text]))) AND (assigned_to_technician_id = ( SELECT auth.uid() AS uid)))));

CREATE POLICY "Authenticated users view work order attachments" ON storage.objects AS PERMISSIVE FOR SELECT TO authenticated
  USING (((bucket_id = 'work-order-attachments'::text) AND private.can_read_wo_attachment(name)));

CREATE POLICY "Authorized staff update work order attachments" ON storage.objects AS PERMISSIVE FOR UPDATE TO authenticated
  USING (((bucket_id = 'work-order-attachments'::text) AND private.can_write_wo_attachment(name)))
  WITH CHECK (((bucket_id = 'work-order-attachments'::text) AND private.can_write_wo_attachment(name)));

CREATE POLICY "Request files: read" ON storage.objects AS PERMISSIVE FOR SELECT TO authenticated
  USING (((bucket_id = 'request-files'::text) AND private.can_see_request_file(name)));

CREATE POLICY "Supervisors and admins delete work order attachments" ON storage.objects AS PERMISSIVE FOR DELETE TO authenticated
  USING (((bucket_id = 'work-order-attachments'::text) AND (upper(COALESCE(current_user_role(), ''::text)) = ANY (ARRAY['ADMIN'::text, 'PLANT_MANAGER'::text, 'SUPERVISOR'::text, 'MAINTENANCE_SUPERVISOR'::text]))));
CREATE TRIGGER trg_unlock_after_reset AFTER INSERT ON public.admin_audit_log FOR EACH ROW WHEN ((new.action = 'user.reset_password'::text)) EXECUTE FUNCTION private.unlock_after_reset();
