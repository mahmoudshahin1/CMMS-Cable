-- Down migration for 20261204000006_work_order_due_at.sql
DROP FUNCTION IF EXISTS public.rpc_assign_work_order(
  UUID, UUID, INT, UUID, TEXT, TEXT, TIMESTAMPTZ, TIMESTAMPTZ
);

CREATE OR REPLACE FUNCTION public.rpc_assign_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_technician_id UUID,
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
  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;
  IF v_caller_id IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501'; END IF;
  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;
  IF v_role NOT IN ('SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
                    'ADMIN', 'admin', 'PLANT_MANAGER', 'plant_manager') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance Supervisors can assign work orders' USING errcode = '42501';
  END IF;
  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002'; END IF;
  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version USING errcode = '40001';
  END IF;
  IF v_current_wo.status NOT IN ('open', 'assigned') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot assign ticket in status %', v_current_wo.status USING errcode = 'P0001';
  END IF;
  UPDATE public.work_orders
  SET assigned_to_technician_id = p_technician_id, assigned_by_supervisor_id = v_caller_id,
      status = 'assigned', version = version + 1, updated_at = v_server_time
  WHERE id = p_wo_id;
  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'ASSIGNED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'assigned',
    jsonb_build_object('technician_id', p_technician_id), p_device_id, p_app_version
  );
  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (p_command_id, p_wo_id, 'ASSIGN_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result);
  RETURN v_result;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_assign_work_order(UUID, UUID, INT, UUID, TEXT, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_assign_work_order(UUID, UUID, INT, UUID, TEXT, TEXT, TIMESTAMPTZ) TO authenticated;

DROP TRIGGER IF EXISTS trg_work_orders_default_due_at ON public.work_orders;
DROP FUNCTION IF EXISTS public.set_default_work_order_due_at();
DROP INDEX IF EXISTS public.idx_work_orders_due_at_open;
ALTER TABLE public.work_orders DROP COLUMN IF EXISTS due_at;

NOTIFY pgrst, 'reload schema';
