-- A repair is finished by writing its cause. What was done, the failure code, the minutes and the notes are optional.
-- The admin can still ask for the failure code from the order flow page.

UPDATE public.app_settings
SET value = (value::jsonb || '{"require_failure_code": false}')::text
WHERE key = 'order_flow';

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

-- A sound added to an order is written in its history as a sound, not as a photo.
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

  IF NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'work-order-attachments' AND o.name = v_clean_path) THEN
    RAISE EXCEPTION 'NOT_FOUND: file_not_uploaded' USING errcode = 'P0002';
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
    gen_random_uuid(), p_wo_id, p_command_id, CASE v_kind WHEN 'voice' THEN 'VOICE_NOTE_ATTACHED' ELSE 'PHOTO_ATTACHED' END, v_caller_id,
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
