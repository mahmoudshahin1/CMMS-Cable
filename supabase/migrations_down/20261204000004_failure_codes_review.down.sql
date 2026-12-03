-- =============================================================================
-- Down Migration: 20261204000004_failure_codes_review.down.sql
-- =============================================================================

DROP VIEW IF EXISTS public.v_assets_in_downtime;
DROP FUNCTION IF EXISTS public.rpc_reject_completion(UUID, UUID, INT, TEXT, TEXT, TEXT, TIMESTAMPTZ);
DROP FUNCTION IF EXISTS public.rpc_resume_work_order(UUID, UUID, INT, TEXT, TEXT, TIMESTAMPTZ);
DROP FUNCTION IF EXISTS public.rpc_set_pending_parts(UUID, UUID, INT, TEXT, TEXT, TEXT, TIMESTAMPTZ);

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
  v_steps JSONB := COALESCE(p_repair_steps, '[]'::jsonb);
  v_voice_url TEXT := NULLIF(TRIM(COALESCE(p_repair_voice_url, '')), '');
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;
  IF v_role NOT IN ('TECHNICIAN', 'technician', 'MAINTENANCE_TECH', 'maintenance_tech') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance Technicians can complete repair' USING errcode = '42501';
  END IF;
  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;
  IF NULLIF(TRIM(p_root_cause), '') IS NULL OR NULLIF(TRIM(p_actions_taken), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: Both root_cause and actions_taken are strictly required' USING errcode = 'P0001';
  END IF;
  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;
  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch' USING errcode = '40001';
  END IF;
  IF v_current_wo.assigned_to_technician_id <> v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;
  IF v_current_wo.status NOT IN ('inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot complete repair from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;
  UPDATE public.work_orders
  SET status = 'completed', root_cause = p_root_cause, actions_taken = p_actions_taken,
      repair_steps = v_steps, repair_voice_url = COALESCE(v_voice_url, repair_voice_url),
      completed_at = COALESCE(completed_at, v_server_time), version = version + 1, updated_at = v_server_time
  WHERE id = p_wo_id;
  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (command_id, work_order_id, command_type, actor_id, created_at, processed_at, result)
  VALUES (p_command_id, p_wo_id, 'COMPLETE_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result);
  RETURN v_result;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_complete_work_order(
  UUID, UUID, INT, TEXT, TEXT, JSONB, TEXT, TEXT, TEXT, TIMESTAMPTZ
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_complete_work_order(
  UUID, UUID, INT, TEXT, TEXT, JSONB, TEXT, TEXT, TEXT, TIMESTAMPTZ
) TO authenticated;

ALTER TABLE public.work_orders
  DROP COLUMN IF EXISTS review_note,
  DROP COLUMN IF EXISTS downtime_minutes,
  DROP COLUMN IF EXISTS failure_code;

DROP TABLE IF EXISTS public.failure_codes;

NOTIFY pgrst, 'reload schema';
