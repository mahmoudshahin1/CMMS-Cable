-- ==============================================================================
-- 20261208000002_failure_categories_and_wo_rpcs.sql
-- Phase 1 (1.4 - 1.9):
--   1.4 work_orders.failure_categories + CHECK + rpc_create_work_order(..., p_failure_categories)
--   1.5 Create rules for PRODUCTION_ENGINEER (own dept) & MAINTENANCE_ENGINEER (any)
--   1.6 Assign rules: allow MAINTENANCE_ENGINEER; allow maintenance lead self-assign
--   1.7 Repair actions: start, add_part, set_pending_parts, resume accept tech OR maintenance lead
--   1.8 Complete: p_failure_categories, failure_code_category_mismatch, auto downtime when NULL
--   1.9 Close & Reject: production side scoped to own department (department_mismatch)
-- ==============================================================================

-- 1.4 failure_categories column & validation helper
CREATE OR REPLACE FUNCTION private.are_valid_failure_categories(p_cats TEXT[])
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT p_cats IS NOT NULL
     AND NOT (NULL = ANY(p_cats))
     AND p_cats <@ ARRAY['mechanical','electrical','hydraulic','pneumatic','process','other']::text[];
$$;

REVOKE EXECUTE ON FUNCTION private.are_valid_failure_categories(TEXT[]) FROM public, anon;
GRANT EXECUTE ON FUNCTION private.are_valid_failure_categories(TEXT[]) TO authenticated;

ALTER TABLE public.work_orders
  ADD COLUMN IF NOT EXISTS failure_categories TEXT[] NOT NULL DEFAULT '{}';

ALTER TABLE public.work_orders
  DROP CONSTRAINT IF EXISTS chk_wo_failure_categories_valid;

ALTER TABLE public.work_orders
  ADD CONSTRAINT chk_wo_failure_categories_valid
  CHECK (private.are_valid_failure_categories(failure_categories));

-- 1.4 + 1.5 rpc_create_work_order with trailing p_failure_categories TEXT[] DEFAULT NULL
DROP FUNCTION IF EXISTS public.rpc_create_work_order(
  UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ
);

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
  p_failure_categories TEXT[] DEFAULT NULL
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
  v_cats TEXT[] := '{}'::text[];
BEGIN
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role, department INTO v_role, v_dept
  FROM public.user_profiles WHERE id = v_caller_id;

  SELECT department INTO v_machine_dept
  FROM public.machines WHERE id = p_machine_id;
  IF v_machine_dept IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Machine % does not exist', p_machine_id USING errcode = 'P0002';
  END IF;

  IF upper(coalesce(v_role, '')) = 'OPERATOR' OR private.is_production_side() THEN
    IF v_dept IS DISTINCT FROM v_machine_dept THEN
      RAISE EXCEPTION 'FORBIDDEN: Production users can only report for their own department machines'
        USING errcode = '42501';
    END IF;
  ELSIF NOT (
    private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Role % cannot create work orders', v_role USING errcode = '42501';
  END IF;

  IF p_failure_categories IS NOT NULL THEN
    SELECT COALESCE(array_agg(DISTINCT lower(trim(c))), '{}'::text[])
    INTO v_cats
    FROM unnest(p_failure_categories) AS c
    WHERE nullif(trim(c), '') IS NOT NULL;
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
    reported_by, created_at, version, updated_at, voice_note_url, failure_categories
  ) VALUES (
    p_wo_id, p_title, p_description, p_machine_id, p_type, 'open', p_priority,
    v_caller_id, v_server_time, 1, v_server_time, p_voice_note_url, v_cats
  );

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPORTED', v_caller_id,
    p_occurred_at, v_server_time, NULL, 'open',
    jsonb_build_object(
      'title', p_title,
      'type', p_type,
      'priority', p_priority,
      'voice_note_url', p_voice_note_url,
      'failure_categories', v_cats
    ),
    p_device_id, p_app_version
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

REVOKE EXECUTE ON FUNCTION public.rpc_create_work_order(
  UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT[]
) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.rpc_create_work_order(
  UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT[]
) TO authenticated;

-- 1.6 rpc_assign_work_order: allow maintenance leads (incl. MAINTENANCE_ENGINEER) and self-assign
CREATE OR REPLACE FUNCTION public.rpc_assign_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_technician_id UUID,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW(),
  p_due_at TIMESTAMPTZ DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_assignee_role TEXT;
  v_assignee_active BOOLEAN;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  IF NOT (
    private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance Leads can assign work orders' USING errcode = '42501';
  END IF;

  SELECT role, is_active INTO v_assignee_role, v_assignee_active
  FROM public.user_profiles WHERE id = p_technician_id;

  IF NOT FOUND OR NOT COALESCE(v_assignee_active, FALSE) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: assignee_not_active' USING errcode = 'P0001';
  END IF;

  IF NOT private.is_maintenance_assignee_role(v_assignee_role) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_assignee_role (%)' , v_assignee_role USING errcode = 'P0001';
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
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot assign ticket in status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET assigned_to_technician_id = p_technician_id,
      assigned_by_supervisor_id = v_caller_id,
      status = 'assigned',
      due_at = COALESCE(p_due_at, due_at),
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'ASSIGNED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'assigned',
    jsonb_build_object(
      'technician_id', p_technician_id,
      'due_at', COALESCE(p_due_at, v_current_wo.due_at)
    ),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result
  FROM public.work_orders w
  WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ASSIGN_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;

-- 1.7 rpc_start_work_order: tech OR maintenance lead (must be assignee)
CREATE OR REPLACE FUNCTION public.rpc_start_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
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
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  IF NOT private.is_maintenance_assignee_role(v_role) THEN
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

  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.status <> 'assigned' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot start ticket in status % (must be assigned)', v_current_wo.status
      USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'inProgress',
      started_at = COALESCE(started_at, v_server_time),
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPAIR_STARTED', v_caller_id,
    p_occurred_at, v_server_time, 'assigned', 'inProgress', '{}'::jsonb,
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
$$;

-- 1.7 rpc_add_work_order_part: tech OR maintenance lead (must be assignee)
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

  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id THEN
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

-- 1.7 rpc_set_pending_parts: tech OR maintenance lead (must be assignee)
CREATE OR REPLACE FUNCTION public.rpc_set_pending_parts(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_note TEXT,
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
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_note TEXT := NULLIF(TRIM(COALESCE(p_note, '')), '');
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;
  IF NOT private.is_maintenance_assignee_role(v_role) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only assigned Maintenance staff can set waiting for parts' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_note IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: note_required' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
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
  IF v_current_wo.status <> 'inProgress' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot set pendingParts from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'pendingParts',
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'WAITING_FOR_PARTS', v_caller_id,
    p_occurred_at, v_server_time, 'inProgress', 'pendingParts',
    jsonb_build_object('note', v_note),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'SET_PENDING_PARTS', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;

-- 1.7 rpc_resume_work_order: assignee OR maintenance lead / admin / plant_manager
CREATE OR REPLACE FUNCTION public.rpc_resume_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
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
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;
  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;

  IF NOT (
    v_current_wo.assigned_to_technician_id = v_caller_id
    OR private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only assignee or maintenance lead can resume work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.status <> 'pendingParts' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot resume work order from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'inProgress',
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'PARTS_RECEIVED', v_caller_id,
    p_occurred_at, v_server_time, 'pendingParts', 'inProgress',
    '{}'::jsonb,
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'RESUME_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;

-- 1.8 rpc_complete_work_order with trailing p_failure_categories TEXT[] DEFAULT NULL
DROP FUNCTION IF EXISTS public.rpc_complete_work_order(
  UUID, UUID, INT, TEXT, TEXT, JSONB, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT, INT
);

CREATE OR REPLACE FUNCTION public.rpc_complete_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_root_cause TEXT,
  p_actions_taken TEXT,
  p_repair_steps JSONB DEFAULT '[]'::jsonb,
  p_repair_voice_url TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW(),
  p_failure_code TEXT DEFAULT NULL,
  p_downtime_minutes INT DEFAULT NULL,
  p_failure_categories TEXT[] DEFAULT NULL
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
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  IF NOT private.is_maintenance_assignee_role(v_role) THEN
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
  IF v_current_wo.type NOT IN ('preventive', 'inspection') AND v_root_cause IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: root_cause_required' USING errcode = 'P0001';
  END IF;

  IF NULLIF(TRIM(COALESCE(p_actions_taken, '')), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: actions_taken_required' USING errcode = 'P0001';
  END IF;

  -- PM checklist required items check
  IF v_current_wo.pm_template_id IS NOT NULL THEN
    SELECT COUNT(*) INTO v_missing_required
    FROM public.pm_template_items i
    WHERE i.template_id = v_current_wo.pm_template_id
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

  IF v_current_wo.type IN ('breakdown', 'corrective') AND v_failure_code IS NULL THEN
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
      actions_taken = TRIM(p_actions_taken),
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
      'actions_taken', TRIM(p_actions_taken),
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
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_complete_work_order(
  UUID, UUID, INT, TEXT, TEXT, JSONB, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT, INT, TEXT[]
) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.rpc_complete_work_order(
  UUID, UUID, INT, TEXT, TEXT, JSONB, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT, INT, TEXT[]
) TO authenticated;

-- 1.9 rpc_close_work_order: production side scoped to own department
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
  v_dept TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role, department INTO v_role, v_dept FROM public.user_profiles WHERE id = v_caller_id;

  IF NOT (
    private.is_production_side()
    OR private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Supervisors or Engineers can approve and close work orders'
      USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF private.is_production_side()
     AND private.machine_department(v_current_wo.machine_id) IS DISTINCT FROM v_dept THEN
    RAISE EXCEPTION 'FORBIDDEN: department_mismatch - Production can only close work orders in their own department'
      USING errcode = '42501';
  END IF;

  IF v_caller_id = v_current_wo.assigned_to_technician_id THEN
    RAISE EXCEPTION 'FORBIDDEN: reviewer_must_differ - Assignee cannot close their own work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;

  IF v_current_wo.status NOT IN ('verified', 'completed') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot close ticket in status % (must be verified or completed)', v_current_wo.status
      USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'verifiedClosed',
      closed_by = v_caller_id,
      closed_at = COALESCE(closed_at, v_server_time),
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'CLOSED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'verifiedClosed',
    COALESCE(jsonb_build_object('comments', p_comments), '{}'::jsonb),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CLOSE_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;

-- 1.9 rpc_reject_completion: include new roles + production department scope
CREATE OR REPLACE FUNCTION public.rpc_reject_completion(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_reason TEXT,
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
  v_dept TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role, department INTO v_role, v_dept FROM public.user_profiles WHERE id = v_caller_id;

  IF NOT (
    private.is_production_side()
    OR private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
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

  IF private.is_production_side()
     AND private.machine_department(v_current_wo.machine_id) IS DISTINCT FROM v_dept THEN
    RAISE EXCEPTION 'FORBIDDEN: department_mismatch - Production can only reject work orders in their own department'
      USING errcode = '42501';
  END IF;

  IF v_caller_id = v_current_wo.assigned_to_technician_id THEN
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
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'COMPLETION_REJECTED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'inProgress',
    jsonb_build_object('reason', v_reason),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'REJECT_COMPLETION', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;
