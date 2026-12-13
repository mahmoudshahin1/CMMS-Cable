-- Milestone F: Server-side permissions hardening for specialty tracks & maintenance leads.
-- - Validates assignee is active and has a maintenance role in rpc_assign_specialty_track
-- - Blocks assigning an already-completed specialty track
-- - Records TRACK_REASSIGNED vs TRACK_ASSIGNED when reassigning
-- - Allows maintenance leads (MAINTENANCE_SUPERVISOR / MAINTENANCE_ENGINEER) and track assignees
--   to record spare parts in rpc_add_work_order_part (matching "everything a technician can do")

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
  v_assignee_role TEXT;
  v_assignee_active BOOLEAN;
  v_event_type TEXT;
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

  IF v_track.status = 'completed' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot assign completed % track', v_track.specialty USING errcode = 'P0001';
  END IF;

  SELECT role, is_active INTO v_assignee_role, v_assignee_active
  FROM public.user_profiles WHERE id = p_assignee_id;

  IF NOT FOUND OR NOT COALESCE(v_assignee_active, FALSE) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: assignee_not_active' USING errcode = 'P0001';
  END IF;

  IF NOT private.is_maintenance_assignee_role(v_assignee_role) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_assignee_role (%)' , v_assignee_role USING errcode = 'P0001';
  END IF;

  v_event_type := CASE
    WHEN v_track.assigned_to IS NOT NULL AND v_track.assigned_to IS DISTINCT FROM p_assignee_id THEN 'TRACK_REASSIGNED'
    ELSE 'TRACK_ASSIGNED'
  END;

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
    gen_random_uuid(), p_wo_id, p_command_id, v_event_type, v_caller_id, v_now, v_now,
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

CREATE OR REPLACE FUNCTION public.rpc_add_work_order_part(
  p_command_id UUID,
  p_part_id UUID,
  p_wo_id UUID,
  p_part_code TEXT,
  p_part_name TEXT,
  p_quantity NUMERIC,
  p_unit_cost NUMERIC DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW(),
  p_spare_part_id UUID DEFAULT NULL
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
  v_catalog_part RECORD;
  v_final_code TEXT := p_part_code;
  v_final_name TEXT := p_part_name;
  v_final_cost NUMERIC := p_unit_cost;
  v_shortfall NUMERIC(12,2) := 0;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  IF NOT private.is_maintenance_assignee_role(v_role) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance staff can record spare parts' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_quantity - Quantity must be positive' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id
     AND NOT EXISTS (
       SELECT 1 FROM public.work_order_specialty_tracks t
       WHERE t.work_order_id = p_wo_id AND t.assigned_to = v_caller_id
     )
     AND NOT private.is_maintenance_lead()
  THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.status NOT IN ('inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot add parts when ticket status is %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  IF p_spare_part_id IS NOT NULL THEN
    SELECT * INTO v_catalog_part
    FROM public.spare_parts
    WHERE id = p_spare_part_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'NOT_FOUND: part_not_found (%)' , p_spare_part_id USING errcode = 'P0002';
    END IF;

    IF v_catalog_part.unit = 'piece' AND p_quantity <> TRUNC(p_quantity) THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_quantity - Fractional quantity not allowed for piece parts'
        USING errcode = 'P0001';
    END IF;

    v_final_code := v_catalog_part.part_code;
    v_final_name := v_catalog_part.name;
    v_final_cost := v_catalog_part.unit_cost;
    v_shortfall := GREATEST(0, p_quantity - v_catalog_part.quantity_on_hand);

    UPDATE public.spare_parts
    SET quantity_on_hand = GREATEST(0, quantity_on_hand - p_quantity)
    WHERE id = p_spare_part_id;
  END IF;

  INSERT INTO public.work_order_parts (
    id, work_order_id, command_id, spare_part_id, part_code, part_name,
    quantity, unit_cost, stock_shortfall, added_by, occurred_at, received_at
  ) VALUES (
    p_part_id, p_wo_id, p_command_id, p_spare_part_id, v_final_code, v_final_name,
    p_quantity, v_final_cost, v_shortfall, v_caller_id, p_occurred_at, v_server_time
  );

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'SPARE_PART_ADDED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, v_current_wo.status,
    jsonb_build_object(
      'spare_part_id', p_spare_part_id,
      'part_name', v_final_name,
      'part_code', v_final_code,
      'quantity', p_quantity,
      'unit_cost', v_final_cost,
      'stock_shortfall', v_shortfall
    ),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(p) INTO v_result
  FROM public.work_order_parts p
  WHERE p.id = p_part_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ADD_WORK_ORDER_PART', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;

NOTIFY pgrst, 'reload schema';
