-- ==============================================================================
-- 20261214000001_fix_confirm_test_run_operator_gate.sql
-- Fixes rpc_confirm_test_run:
--   1. Restores OPERATOR alongside PRODUCTION_SUPERVISOR and PRODUCTION_ENGINEER.
--   2. Calls private.user_owns_department(v_caller_id, v_machine_department)
--      (2 arguments) so own dept, extra_departments, and active cover delegations
--      all work cleanly while rejecting empty-department or other-dept callers.
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.rpc_confirm_test_run(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_outcome TEXT DEFAULT 'fixed',
  p_comments TEXT DEFAULT NULL,
  p_confirmed_downtime_minutes INT DEFAULT NULL,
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
  v_caller_department TEXT;
  v_machine_department TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_next_status TEXT;
  v_check_entry JSONB;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role, department INTO v_role, v_caller_department
  FROM public.user_profiles WHERE id = v_caller_id;

  IF upper(coalesce(v_role, '')) NOT IN ('OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER') THEN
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
     OR NOT private.user_owns_department(v_caller_id, v_machine_department) THEN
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
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_confirm_test_run(UUID, UUID, INT, TEXT, TEXT, INT, TEXT, TEXT, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_confirm_test_run(UUID, UUID, INT, TEXT, TEXT, INT, TEXT, TEXT, TIMESTAMPTZ) TO authenticated;

NOTIFY pgrst, 'reload schema';
