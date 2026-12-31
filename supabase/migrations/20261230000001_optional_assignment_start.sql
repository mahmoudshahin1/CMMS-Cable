-- A maintenance lead (supervisor or engineer) starts a reported fault straight away.
-- Assignment stays available, but it is no longer a step that must happen first.
-- Whoever starts the repair is bound to it so completion and the rest of the flow work.

CREATE OR REPLACE FUNCTION public.rpc_start_work_order(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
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
  v_can_assign BOOLEAN;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_execute') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance staff can start repair' USING errcode = '42501';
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

  IF v_current_wo.status NOT IN ('open', 'assigned') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot start ticket in status % (must be open or assigned)', v_current_wo.status
      USING errcode = 'P0001';
  END IF;

  v_can_assign := private.can('order_assign');

  IF v_current_wo.status = 'open' THEN
    IF NOT v_can_assign THEN
      RAISE EXCEPTION 'FORBIDDEN: Only Maintenance Leads can start an unassigned work order' USING errcode = '42501';
    END IF;
  ELSIF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id AND NOT v_can_assign THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;

  UPDATE public.work_orders
  SET status = 'inProgress',
      assigned_to_technician_id = v_caller_id,
      assigned_by_supervisor_id = CASE
        WHEN v_current_wo.assigned_to_technician_id = v_caller_id
             AND v_current_wo.assigned_by_supervisor_id IS NOT NULL
          THEN v_current_wo.assigned_by_supervisor_id
        ELSE v_caller_id
      END,
      started_at = COALESCE(started_at, v_server_time),
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPAIR_STARTED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'inProgress', '{}'::jsonb,
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'START_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;
