-- Fix #1: Ensure pm_readings treats [min_value, max_value] as inclusive (null-safe on one-sided bounds)
CREATE OR REPLACE FUNCTION public.rpc_record_pm_reading(
  p_command_id    UUID,
  p_wo_id         UUID,
  p_item_id       UUID,
  p_numeric_value NUMERIC DEFAULT NULL,
  p_pass          BOOLEAN DEFAULT NULL,
  p_comment       TEXT    DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id    UUID := auth.uid();
  v_existing_cmd JSONB;
  v_wo           RECORD;
  v_item         RECORD;
  v_is_exception BOOLEAN := FALSE;
  v_comment      TEXT := NULLIF(TRIM(COALESCE(p_comment, '')), '');
  v_now          TIMESTAMPTZ := NOW();
  v_result       JSONB;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  SELECT * INTO v_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF v_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: Only the assigned technician can record PM readings' USING errcode = '42501';
  END IF;

  IF v_wo.status <> 'inProgress' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Work order must be inProgress (current: %)', v_wo.status USING errcode = 'P0001';
  END IF;

  IF v_wo.pm_template_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: work_order_has_no_pm_template' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_item
  FROM public.pm_template_items
  WHERE id = p_item_id AND template_id = v_wo.pm_template_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: PM item % does not belong to work order template', p_item_id USING errcode = 'P0002';
  END IF;

  IF v_item.item_type = 'numeric' THEN
    IF p_numeric_value IS NULL THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: numeric_value_required' USING errcode = 'P0001';
    END IF;
    -- Inclusive bounds [min_value, max_value] are NOT exceptions (null-safe when one bound is unset)
    v_is_exception := (
      COALESCE(p_numeric_value < v_item.min_value, FALSE)
      OR COALESCE(p_numeric_value > v_item.max_value, FALSE)
    );
  ELSE
    IF p_pass IS NULL THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: pass_required' USING errcode = 'P0001';
    END IF;
    v_is_exception := (p_pass = FALSE);
  END IF;

  IF v_is_exception AND v_comment IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: comment_required_for_exception' USING errcode = 'P0001';
  END IF;

  INSERT INTO public.pm_readings (
    work_order_id, item_id, numeric_value, pass, comment, is_exception, recorded_by, recorded_at
  ) VALUES (
    p_wo_id,
    p_item_id,
    CASE WHEN v_item.item_type = 'numeric' THEN p_numeric_value ELSE NULL END,
    CASE WHEN v_item.item_type = 'pass_fail' THEN p_pass ELSE NULL END,
    v_comment,
    v_is_exception,
    v_caller_id,
    v_now
  )
  ON CONFLICT (work_order_id, item_id) DO UPDATE SET
    numeric_value = EXCLUDED.numeric_value,
    pass          = EXCLUDED.pass,
    comment       = EXCLUDED.comment,
    is_exception  = EXCLUDED.is_exception,
    recorded_by   = EXCLUDED.recorded_by,
    recorded_at   = EXCLUDED.recorded_at
  RETURNING to_jsonb(pm_readings.*) INTO v_result;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'RECORD_PM_READING', v_caller_id, v_now, v_now, v_result
  );

  RETURN v_result;
END;
$$;
