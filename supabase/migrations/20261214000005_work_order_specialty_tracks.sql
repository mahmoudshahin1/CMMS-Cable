-- ==============================================================================
-- 20261214000005_work_order_specialty_tracks.sql
-- Milestone E: Combined mechanical/electrical workflow as ONE work order with
-- independent per-specialty tracking (`work_order_specialty_tracks`).
-- ==============================================================================

CREATE TABLE IF NOT EXISTS public.work_order_specialty_tracks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  work_order_id UUID NOT NULL REFERENCES public.work_orders(id) ON DELETE CASCADE,
  specialty TEXT NOT NULL CHECK (specialty IN ('mechanical', 'electrical')),
  status TEXT NOT NULL DEFAULT 'open'
    CHECK (status IN ('open', 'assigned', 'inProgress', 'pendingParts', 'completed')),
  assigned_to UUID REFERENCES auth.users(id),
  assigned_by UUID REFERENCES auth.users(id),
  started_at TIMESTAMPTZ,
  completed_at TIMESTAMPTZ,
  completed_by UUID REFERENCES auth.users(id),
  duration_minutes INT CHECK (duration_minutes IS NULL OR duration_minutes >= 0),
  root_cause TEXT,
  actions_taken TEXT,
  failure_code TEXT,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (work_order_id, specialty)
);

CREATE INDEX IF NOT EXISTS idx_wo_tracks_wo_id
  ON public.work_order_specialty_tracks (work_order_id);

CREATE INDEX IF NOT EXISTS idx_wo_tracks_specialty_status
  ON public.work_order_specialty_tracks (specialty, status);

ALTER TABLE public.work_order_specialty_tracks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS wo_tracks_select ON public.work_order_specialty_tracks;
CREATE POLICY wo_tracks_select ON public.work_order_specialty_tracks
  FOR SELECT TO authenticated
  USING (private.can_view_work_order(work_order_id));

DROP POLICY IF EXISTS block_until_password_changed ON public.work_order_specialty_tracks;
CREATE POLICY block_until_password_changed ON public.work_order_specialty_tracks
  AS RESTRICTIVE FOR ALL TO authenticated
  USING (NOT private.must_change_password())
  WITH CHECK (NOT private.must_change_password());

GRANT SELECT ON public.work_order_specialty_tracks TO authenticated;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'work_order_specialty_tracks'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.work_order_specialty_tracks;
  END IF;
END $$;

-- Helper: create tracks automatically for a breakdown_type
CREATE OR REPLACE FUNCTION private.sync_wo_specialty_tracks(
  p_wo_id UUID,
  p_breakdown_type TEXT
) RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_breakdown_type IN ('mechanical', 'mechanical_electrical') THEN
    INSERT INTO public.work_order_specialty_tracks (work_order_id, specialty, status)
    VALUES (p_wo_id, 'mechanical', 'open')
    ON CONFLICT (work_order_id, specialty) DO NOTHING;
  END IF;
  IF p_breakdown_type IN ('electrical', 'mechanical_electrical') THEN
    INSERT INTO public.work_order_specialty_tracks (work_order_id, specialty, status)
    VALUES (p_wo_id, 'electrical', 'open')
    ON CONFLICT (work_order_id, specialty) DO NOTHING;
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION private.sync_wo_specialty_tracks(UUID, TEXT) FROM public, anon;

-- Backfill existing breakdown work orders that have breakdown_type
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN SELECT id, breakdown_type FROM public.work_orders WHERE type = 'breakdown' AND breakdown_type IS NOT NULL LOOP
    PERFORM private.sync_wo_specialty_tracks(r.id, r.breakdown_type);
  END LOOP;
END $$;

-- Helper: enforce specialty authority for maintenance supervisors vs engineers/admins/techs
CREATE OR REPLACE FUNCTION private.assert_can_manage_specialty_track(
  p_caller_id UUID,
  p_track_specialty TEXT,
  p_track_assigned_to UUID,
  p_action TEXT -- 'assign' | 'execute'
) RETURNS VOID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_role TEXT;
  v_spec TEXT;
BEGIN
  SELECT upper(coalesce(role, '')), lower(nullif(trim(coalesce(specialty, '')), ''))
  INTO v_role, v_spec
  FROM public.user_profiles
  WHERE id = p_caller_id AND is_active;

  IF v_role IS NULL THEN
    RAISE EXCEPTION 'FORBIDDEN: Inactive or missing user profile' USING errcode = '42501';
  END IF;

  IF v_role IN ('ADMIN', 'PLANT_MANAGER', 'MAINTENANCE_ENGINEER') THEN
    RETURN;
  END IF;

  IF v_role IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR') THEN
    IF v_spec IS NOT NULL AND v_spec <> 'both' AND v_spec <> p_track_specialty THEN
      RAISE EXCEPTION 'FORBIDDEN: Maintenance supervisor (%) cannot manage % track', v_spec, p_track_specialty
        USING errcode = '42501';
    END IF;
    RETURN;
  END IF;

  IF p_action = 'execute' AND v_role IN ('TECHNICIAN', 'MAINTENANCE_TECH') THEN
    IF p_track_assigned_to IS DISTINCT FROM p_caller_id THEN
      RAISE EXCEPTION 'FORBIDDEN: Technician is not assigned to this % track', p_track_specialty
        USING errcode = '42501';
    END IF;
    RETURN;
  END IF;

  RAISE EXCEPTION 'FORBIDDEN: Role % cannot % % track', v_role, p_action, p_track_specialty
    USING errcode = '42501';
END;
$$;

REVOKE EXECUTE ON FUNCTION private.assert_can_manage_specialty_track(UUID, TEXT, UUID, TEXT) FROM public, anon;

-- Update rpc_create_work_order to populate work_order_specialty_tracks on breakdown creation
CREATE OR REPLACE FUNCTION public.rpc_create_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_title TEXT,
  p_description TEXT,
  p_machine_id TEXT,
  p_type TEXT,
  p_priority TEXT,
  p_voice_note_url TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW(),
  p_failure_categories TEXT[] DEFAULT NULL,
  p_breakdown_type TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_cats TEXT[] := '{}'::text[];
  v_breakdown_type TEXT := NULLIF(lower(trim(coalesce(p_breakdown_type, ''))), '');
  v_is_cover BOOLEAN := FALSE;
BEGIN
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  SELECT department INTO v_machine_dept FROM public.machines WHERE id = p_machine_id;
  IF v_machine_dept IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Machine % does not exist', p_machine_id USING errcode = 'P0002';
  END IF;

  IF upper(coalesce(v_role, '')) = 'OPERATOR' OR private.is_production_side() THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: Production users can only report for their own or delegated department machines'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  ELSIF NOT (
    private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Role % cannot create work orders', v_role USING errcode = '42501';
  END IF;

  IF v_breakdown_type IS NOT NULL
     AND v_breakdown_type NOT IN ('mechanical', 'electrical', 'mechanical_electrical') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_breakdown_type' USING errcode = 'P0001';
  END IF;

  IF p_failure_categories IS NOT NULL THEN
    SELECT COALESCE(array_agg(DISTINCT lower(trim(c))), '{}'::text[])
    INTO v_cats
    FROM unnest(p_failure_categories) AS c
    WHERE nullif(trim(c), '') IS NOT NULL;
  END IF;

  IF v_breakdown_type IS NOT NULL AND coalesce(array_length(v_cats, 1), 0) = 0 THEN
    v_cats := CASE v_breakdown_type
      WHEN 'mechanical' THEN ARRAY['mechanical']::text[]
      WHEN 'electrical' THEN ARRAY['electrical']::text[]
      WHEN 'mechanical_electrical' THEN ARRAY['mechanical', 'electrical']::text[]
      ELSE '{}'::text[]
    END;
  ELSIF v_breakdown_type IS NULL AND p_type = 'breakdown' AND coalesce(array_length(v_cats, 1), 0) > 0 THEN
    IF 'mechanical' = ANY(v_cats) AND 'electrical' = ANY(v_cats) THEN
      v_breakdown_type := 'mechanical_electrical';
    ELSIF 'electrical' = ANY(v_cats) THEN
      v_breakdown_type := 'electrical';
    ELSIF 'mechanical' = ANY(v_cats) THEN
      v_breakdown_type := 'mechanical';
    END IF;
  END IF;

  IF NOT private.are_valid_failure_categories(v_cats) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_category' USING errcode = 'P0001';
  END IF;

  IF p_type = 'breakdown'
     AND private.is_production_side()
     AND coalesce(array_length(v_cats, 1), 0) = 0 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: failure_categories_required' USING errcode = 'P0001';
  END IF;

  INSERT INTO public.work_orders (
    id, title, description, machine_id, type, status, priority,
    reported_by, created_at, version, updated_at, voice_note_url, failure_categories, breakdown_type
  ) VALUES (
    p_wo_id, p_title, p_description, p_machine_id, p_type, 'open', p_priority,
    v_caller_id, v_server_time, 1, v_server_time, p_voice_note_url, v_cats, v_breakdown_type
  );

  IF p_type = 'breakdown' AND v_breakdown_type IS NOT NULL THEN
    PERFORM private.sync_wo_specialty_tracks(p_wo_id, v_breakdown_type);
  END IF;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPORTED', v_caller_id,
    p_occurred_at, v_server_time, NULL, 'open',
    jsonb_build_object(
      'title', p_title,
      'type', p_type,
      'priority', p_priority,
      'voice_note_url', p_voice_note_url,
      'failure_categories', v_cats,
      'breakdown_type', v_breakdown_type,
      'is_cover', v_is_cover
    ),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CREATE_WORK_ORDER', v_caller_id,
    p_occurred_at, v_server_time, v_result
  );
  RETURN v_result;
END;
$$;

-- Track RPC 1: assign
CREATE OR REPLACE FUNCTION public.rpc_assign_specialty_track(
  p_command_id UUID,
  p_wo_id UUID,
  p_specialty TEXT,
  p_assignee_id UUID
) RETURNS public.work_order_specialty_tracks
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_existing JSONB;
  v_track public.work_order_specialty_tracks;
  v_wo public.work_orders;
  v_now TIMESTAMPTZ := NOW();
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  SELECT result INTO v_existing FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing IS NOT NULL THEN
    SELECT * INTO v_track FROM public.work_order_specialty_tracks WHERE work_order_id = p_wo_id AND specialty = lower(trim(p_specialty));
    RETURN v_track;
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

  PERFORM private.assert_can_manage_specialty_track(v_caller_id, v_track.specialty, v_track.assigned_to, 'assign');

  UPDATE public.work_order_specialty_tracks
  SET status = CASE WHEN status = 'open' THEN 'assigned' ELSE status END,
      assigned_to = p_assignee_id,
      assigned_by = v_caller_id,
      updated_at = v_now
  WHERE id = v_track.id
  RETURNING * INTO v_track;

  IF v_wo.status = 'open' THEN
    UPDATE public.work_orders
    SET status = 'assigned',
        assigned_to_technician_id = COALESCE(assigned_to_technician_id, p_assignee_id),
        assigned_by_supervisor_id = COALESCE(assigned_by_supervisor_id, v_caller_id),
        version = version + 1,
        updated_at = v_now
    WHERE id = p_wo_id;
  END IF;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at,
    old_status, new_status, payload
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'TRACK_ASSIGNED', v_caller_id, v_now, v_now,
    v_wo.status, CASE WHEN v_wo.status = 'open' THEN 'assigned' ELSE v_wo.status END,
    jsonb_build_object('specialty', v_track.specialty, 'assignee_id', p_assignee_id)
  );

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ASSIGN_SPECIALTY_TRACK', v_caller_id, v_now, v_now, to_jsonb(v_track)
  );

  RETURN v_track;
END;
$$;

-- Track RPC 2: start
CREATE OR REPLACE FUNCTION public.rpc_start_specialty_track(
  p_command_id UUID,
  p_wo_id UUID,
  p_specialty TEXT
) RETURNS public.work_order_specialty_tracks
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_existing JSONB;
  v_track public.work_order_specialty_tracks;
  v_wo public.work_orders;
  v_now TIMESTAMPTZ := NOW();
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  SELECT result INTO v_existing FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing IS NOT NULL THEN
    SELECT * INTO v_track FROM public.work_order_specialty_tracks WHERE work_order_id = p_wo_id AND specialty = lower(trim(p_specialty));
    RETURN v_track;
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

  UPDATE public.work_order_specialty_tracks
  SET status = 'inProgress',
      assigned_to = COALESCE(assigned_to, v_caller_id),
      assigned_by = COALESCE(assigned_by, v_caller_id),
      started_at = COALESCE(started_at, v_now),
      updated_at = v_now
  WHERE id = v_track.id
  RETURNING * INTO v_track;

  IF v_wo.status IN ('open', 'assigned') THEN
    UPDATE public.work_orders
    SET status = 'inProgress',
        started_at = COALESCE(started_at, v_now),
        assigned_to_technician_id = COALESCE(assigned_to_technician_id, v_caller_id),
        version = version + 1,
        updated_at = v_now
    WHERE id = p_wo_id;
  END IF;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at,
    old_status, new_status, payload
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'TRACK_STARTED', v_caller_id, v_now, v_now,
    v_wo.status, CASE WHEN v_wo.status IN ('open', 'assigned') THEN 'inProgress' ELSE v_wo.status END,
    jsonb_build_object('specialty', v_track.specialty)
  );

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'START_SPECIALTY_TRACK', v_caller_id, v_now, v_now, to_jsonb(v_track)
  );

  RETURN v_track;
END;
$$;

-- Track RPC 3: complete (NEVER auto-closes; advances parent WO to 'completed' only when ALL tracks completed)
CREATE OR REPLACE FUNCTION public.rpc_complete_specialty_track(
  p_command_id UUID,
  p_wo_id UUID,
  p_specialty TEXT,
  p_root_cause TEXT,
  p_actions_taken TEXT,
  p_failure_code TEXT DEFAULT NULL,
  p_duration_minutes INT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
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
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  SELECT result INTO v_existing FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing IS NOT NULL THEN RETURN v_existing; END IF;

  IF NULLIF(TRIM(COALESCE(p_root_cause, '')), '') IS NULL THEN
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
      root_cause = TRIM(p_root_cause),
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
        root_cause = COALESCE(NULLIF(TRIM(COALESCE(root_cause, '')), ''), TRIM(p_root_cause)),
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
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_assign_specialty_track(UUID, UUID, TEXT, UUID) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.rpc_start_specialty_track(UUID, UUID, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.rpc_complete_specialty_track(UUID, UUID, TEXT, TEXT, TEXT, TEXT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_assign_specialty_track(UUID, UUID, TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_start_specialty_track(UUID, UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_complete_specialty_track(UUID, UUID, TEXT, TEXT, TEXT, TEXT, INT, TEXT) TO authenticated;

-- Update rpc_close_work_order: block closing if ANY specialty track is incomplete
CREATE OR REPLACE FUNCTION public.rpc_close_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_comments TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW()
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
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
  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF v_current_wo.assigned_to_technician_id IS NOT NULL
     AND v_current_wo.assigned_to_technician_id = v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: reviewer_must_differ' USING errcode = '42501';
  END IF;

  SELECT department INTO v_machine_dept FROM public.machines WHERE id = v_current_wo.machine_id;

  IF private.is_production_side() THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: department_mismatch — Production leads can only close work orders in their own or delegated department'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  ELSIF NOT (
    private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Supervisors or Engineers can approve and close work orders' USING errcode = '42501';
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
$$;

-- Sync specialty tracks when legacy rpc_complete_work_order is called, and reset tracks on reopen
CREATE OR REPLACE FUNCTION private.sync_tracks_on_wo_status()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_spec TEXT;
BEGIN
  IF OLD.status = 'verifiedClosed' AND NEW.status = 'open' THEN
    UPDATE public.work_order_specialty_tracks
    SET status = 'open',
        assigned_to = NULL,
        started_at = NULL,
        completed_at = NULL,
        completed_by = NULL,
        duration_minutes = NULL,
        updated_at = NOW()
    WHERE work_order_id = NEW.id;
  ELSIF NEW.status = 'completed' AND OLD.status <> 'completed' AND v_caller_id IS NOT NULL THEN
    SELECT upper(coalesce(role, '')), lower(nullif(trim(coalesce(specialty, '')), ''))
    INTO v_role, v_spec
    FROM public.user_profiles WHERE id = v_caller_id;

    IF v_role IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR')
       AND v_spec IN ('mechanical', 'electrical') THEN
      UPDATE public.work_order_specialty_tracks
      SET status = 'completed',
          completed_at = COALESCE(completed_at, NOW()),
          completed_by = COALESCE(completed_by, v_caller_id),
          duration_minutes = COALESCE(duration_minutes, NEW.downtime_minutes),
          root_cause = COALESCE(root_cause, NEW.root_cause),
          actions_taken = COALESCE(actions_taken, NEW.actions_taken),
          failure_code = COALESCE(failure_code, NEW.failure_code),
          updated_at = NOW()
      WHERE work_order_id = NEW.id
        AND specialty = v_spec
        AND status <> 'completed';
    ELSE
      UPDATE public.work_order_specialty_tracks
      SET status = 'completed',
          completed_at = COALESCE(completed_at, NOW()),
          completed_by = COALESCE(completed_by, v_caller_id),
          duration_minutes = COALESCE(duration_minutes, NEW.downtime_minutes),
          root_cause = COALESCE(root_cause, NEW.root_cause),
          actions_taken = COALESCE(actions_taken, NEW.actions_taken),
          failure_code = COALESCE(failure_code, NEW.failure_code),
          updated_at = NOW()
      WHERE work_order_id = NEW.id
        AND status <> 'completed';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_tracks_on_wo_status ON public.work_orders;
CREATE TRIGGER trg_sync_tracks_on_wo_status
  AFTER UPDATE OF status ON public.work_orders
  FOR EACH ROW EXECUTE FUNCTION private.sync_tracks_on_wo_status();

NOTIFY pgrst, 'reload schema';
