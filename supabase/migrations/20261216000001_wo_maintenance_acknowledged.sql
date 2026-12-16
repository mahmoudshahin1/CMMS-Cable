-- Record when a maintenance supervisor/engineer first opens/receives a fault report
-- (even before assigning or starting repair).
ALTER TABLE public.work_orders
  ADD COLUMN IF NOT EXISTS acknowledged_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS acknowledged_by UUID REFERENCES public.user_profiles(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_work_orders_unacknowledged
  ON public.work_orders (created_at DESC)
  WHERE acknowledged_at IS NULL;

CREATE OR REPLACE FUNCTION public.rpc_acknowledge_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW()
) RETURNS public.work_orders
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_caller_role TEXT;
  v_caller_active BOOLEAN;
  v_caller_name TEXT;
  v_existing JSONB;
  v_wo public.work_orders;
  v_now TIMESTAMPTZ := NOW();
  v_ack_at TIMESTAMPTZ := COALESCE(p_occurred_at, v_now);
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  SELECT result INTO v_existing
  FROM public.work_order_commands
  WHERE command_id = p_command_id;

  IF v_existing IS NOT NULL THEN
    SELECT * INTO v_wo FROM public.work_orders WHERE id = p_wo_id;
    RETURN v_wo;
  END IF;

  SELECT role, is_active, full_name
  INTO v_caller_role, v_caller_active, v_caller_name
  FROM public.user_profiles
  WHERE id = v_caller_id;

  IF NOT FOUND OR NOT COALESCE(v_caller_active, FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN: Caller account is inactive' USING errcode = '42501';
  END IF;

  IF v_caller_role NOT IN ('MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER', 'SUPERVISOR') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only maintenance supervisors or engineers can acknowledge receipt'
      USING errcode = '42501';
  END IF;

  SELECT * INTO v_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  -- Clamp client timestamp so it cannot be before creation or far in the future.
  IF v_ack_at < v_wo.created_at THEN
    v_ack_at := v_now;
  ELSIF v_ack_at > v_now + INTERVAL '5 minutes' THEN
    v_ack_at := v_now;
  END IF;

  IF v_wo.acknowledged_at IS NULL THEN
    UPDATE public.work_orders
    SET acknowledged_at = v_ack_at,
        acknowledged_by = v_caller_id,
        version = version + 1,
        updated_at = v_now
    WHERE id = p_wo_id
    RETURNING * INTO v_wo;

    INSERT INTO public.work_order_events (
      id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at,
      old_status, new_status, payload
    ) VALUES (
      gen_random_uuid(), p_wo_id, p_command_id, 'ACKNOWLEDGED', v_caller_id, v_ack_at, v_now,
      v_wo.status, v_wo.status,
      jsonb_build_object(
        'actor_name', COALESCE(v_caller_name, ''),
        'actor_role', v_caller_role,
        'acknowledged_at', v_ack_at
      )
    );
  END IF;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ACKNOWLEDGE_WORK_ORDER', v_caller_id, v_now, v_now, to_jsonb(v_wo)
  );

  RETURN v_wo;
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_acknowledge_work_order(UUID, UUID, TIMESTAMPTZ) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_acknowledge_work_order(UUID, UUID, TIMESTAMPTZ) TO authenticated;
