-- Down migration for 20261208000002_failure_categories_and_wo_rpcs.sql

DROP FUNCTION IF EXISTS public.rpc_create_work_order(
  UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT[]
);

CREATE OR REPLACE FUNCTION public.rpc_create_work_order(
  p_command_id UUID, p_wo_id UUID, p_title TEXT, p_description TEXT,
  p_machine_id TEXT, p_type TEXT, p_priority TEXT,
  p_voice_note_url TEXT DEFAULT NULL, p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL, p_occurred_at TIMESTAMPTZ DEFAULT NOW()
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_dept TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;
  IF v_caller_id IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501'; END IF;
  SELECT role, department INTO v_role, v_dept FROM public.user_profiles WHERE id = v_caller_id;
  SELECT department INTO v_machine_dept FROM public.machines WHERE id = p_machine_id;
  IF v_machine_dept IS NULL THEN RAISE EXCEPTION 'NOT_FOUND: Machine % does not exist', p_machine_id USING errcode = 'P0002'; END IF;
  IF v_role = 'OPERATOR' THEN
    IF v_dept IS DISTINCT FROM v_machine_dept THEN
      RAISE EXCEPTION 'FORBIDDEN: Operators can only report for their own department machines' USING errcode = '42501';
    END IF;
  ELSIF v_role NOT IN ('SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
                       'PRODUCTION_SUPERVISOR', 'production_supervisor', 'ADMIN', 'admin', 'PLANT_MANAGER', 'plant_manager') THEN
    RAISE EXCEPTION 'FORBIDDEN: Role % cannot create work orders', v_role USING errcode = '42501';
  END IF;
  INSERT INTO public.work_orders (
    id, title, description, machine_id, type, status, priority,
    reported_by, created_at, version, updated_at, voice_note_url
  ) VALUES (
    p_wo_id, p_title, p_description, p_machine_id, p_type, 'open', p_priority,
    v_caller_id, v_server_time, 1, v_server_time, p_voice_note_url
  );
  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPORTED', v_caller_id,
    p_occurred_at, v_server_time, NULL, 'open',
    jsonb_build_object('title', p_title, 'type', p_type, 'priority', p_priority, 'voice_note_url', p_voice_note_url),
    p_device_id, p_app_version
  );
  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CREATE_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );
  RETURN v_result;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.rpc_create_work_order(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_create_work_order(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ) TO authenticated;

DROP FUNCTION IF EXISTS public.rpc_complete_work_order(
  UUID, UUID, INT, TEXT, TEXT, JSONB, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT, INT, TEXT[]
);

CREATE OR REPLACE FUNCTION public.rpc_complete_work_order(
  p_command_id UUID, p_wo_id UUID, p_expected_version INT,
  p_root_cause TEXT, p_actions_taken TEXT, p_repair_steps JSONB DEFAULT '[]'::jsonb,
  p_repair_voice_url TEXT DEFAULT NULL, p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL, p_occurred_at TIMESTAMPTZ DEFAULT NOW(),
  p_failure_code TEXT DEFAULT NULL, p_downtime_minutes INT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_steps JSONB := COALESCE(p_repair_steps, '[]'::jsonb);
  v_voice_url TEXT := NULLIF(TRIM(COALESCE(p_repair_voice_url, '')), '');
  v_failure_code TEXT := NULLIF(TRIM(COALESCE(p_failure_code, '')), '');
BEGIN
  IF v_caller_id IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501'; END IF;
  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;
  IF v_role NOT IN ('TECHNICIAN', 'technician', 'MAINTENANCE_TECH', 'maintenance_tech') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance Technicians can complete repair' USING errcode = '42501';
  END IF;
  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;
  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002'; END IF;
  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version USING errcode = '40001';
  END IF;
  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;
  IF v_current_wo.status NOT IN ('inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot complete repair from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;
  IF NULLIF(TRIM(COALESCE(p_root_cause, '')), '') IS NULL THEN RAISE EXCEPTION 'INVALID_ARGUMENT: root_cause_required' USING errcode = 'P0001'; END IF;
  IF NULLIF(TRIM(COALESCE(p_actions_taken, '')), '') IS NULL THEN RAISE EXCEPTION 'INVALID_ARGUMENT: actions_taken_required' USING errcode = 'P0001'; END IF;
  IF v_current_wo.type IN ('breakdown', 'corrective') THEN
    IF v_failure_code IS NULL THEN RAISE EXCEPTION 'INVALID_ARGUMENT: failure_code_required' USING errcode = 'P0001'; END IF;
    IF p_downtime_minutes IS NULL OR p_downtime_minutes < 0 THEN RAISE EXCEPTION 'INVALID_ARGUMENT: downtime_required' USING errcode = 'P0001'; END IF;
  END IF;
  IF v_failure_code IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.failure_codes WHERE code = v_failure_code) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_code (%)' , v_failure_code USING errcode = 'P0001';
  END IF;
  UPDATE public.work_orders
  SET status = 'completed', root_cause = TRIM(p_root_cause), actions_taken = TRIM(p_actions_taken),
      repair_steps = v_steps, repair_voice_url = COALESCE(v_voice_url, repair_voice_url),
      failure_code = v_failure_code, downtime_minutes = p_downtime_minutes,
      completed_at = COALESCE(completed_at, v_server_time), version = version + 1, updated_at = v_server_time
  WHERE id = p_wo_id;
  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPAIR_COMPLETED', v_caller_id, p_occurred_at, v_server_time, v_current_wo.status, 'completed',
    jsonb_build_object('root_cause', TRIM(p_root_cause), 'actions_taken', TRIM(p_actions_taken), 'repair_steps', v_steps,
                       'repair_voice_url', v_voice_url, 'failure_code', v_failure_code, 'downtime_minutes', p_downtime_minutes),
    p_device_id, p_app_version
  );
  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (command_id, work_order_id, command_type, actor_id, created_at, processed_at, result)
  VALUES (p_command_id, p_wo_id, 'COMPLETE_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result);
  RETURN v_result;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.rpc_complete_work_order(UUID, UUID, INT, TEXT, TEXT, JSONB, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_complete_work_order(UUID, UUID, INT, TEXT, TEXT, JSONB, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT, INT) TO authenticated;

ALTER TABLE public.work_orders DROP CONSTRAINT IF EXISTS chk_wo_failure_categories_valid;
ALTER TABLE public.work_orders DROP COLUMN IF EXISTS failure_categories;
DROP FUNCTION IF EXISTS private.are_valid_failure_categories(TEXT[]);
