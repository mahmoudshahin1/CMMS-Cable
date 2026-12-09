-- ==============================================================================
-- 20261209000002_machine_period_history_rpc.sql
-- Per-machine period history, MTBF, and MTTR RPC (never hard-coded to 90d).
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.rpc_machine_period_report(
  p_machine_id TEXT,
  p_from TIMESTAMPTZ,
  p_to TIMESTAMPTZ
) RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine RECORD;
  v_period_hours NUMERIC;
  v_breakdown_count INT := 0;
  v_total_wos INT := 0;
  v_closed_count INT := 0;
  v_total_dt INT := 0;
  v_breakdown_dt INT := 0;
  v_mttr NUMERIC;
  v_mtbf NUMERIC;
  v_work_orders JSONB;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  IF p_from IS NULL OR p_to IS NULL OR p_from >= p_to THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: p_from must be strictly before p_to' USING errcode = 'P0001';
  END IF;

  SELECT id, code, name, department, status
  INTO v_machine
  FROM public.machines
  WHERE id = p_machine_id OR code = p_machine_id
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Machine % not found', p_machine_id USING errcode = 'P0002';
  END IF;

  SELECT upper(coalesce(role, '')) INTO v_role FROM public.user_profiles WHERE id = v_caller_id;
  IF v_role = 'OPERATOR' AND NOT private.user_owns_department(v_caller_id, v_machine.department) THEN
    RAISE EXCEPTION 'FORBIDDEN: Operators can only read machines in their own department' USING errcode = '42501';
  END IF;

  v_period_hours := GREATEST(EXTRACT(EPOCH FROM (p_to - p_from)) / 3600.0, 0.0);

  SELECT
    count(*)::int,
    count(*) FILTER (WHERE w.type = 'breakdown')::int,
    count(*) FILTER (WHERE w.status = 'verifiedClosed')::int,
    COALESCE(sum(w.downtime_minutes) FILTER (WHERE w.downtime_minutes IS NOT NULL), 0)::int,
    COALESCE(sum(w.downtime_minutes) FILTER (WHERE w.type = 'breakdown' AND w.downtime_minutes IS NOT NULL), 0)::int,
    ROUND(AVG(w.downtime_minutes) FILTER (WHERE w.status IN ('completed', 'verified', 'verifiedClosed') AND w.downtime_minutes IS NOT NULL)::numeric, 1)
  INTO v_total_wos, v_breakdown_count, v_closed_count, v_total_dt, v_breakdown_dt, v_mttr
  FROM public.work_orders w
  WHERE w.machine_id = v_machine.id
    AND w.created_at >= p_from
    AND w.created_at < p_to;

  IF v_breakdown_count > 0 THEN
    v_mtbf := ROUND(GREATEST(v_period_hours - (v_breakdown_dt / 60.0), 0.0)::numeric / v_breakdown_count, 1);
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', w.id,
        'title', w.title,
        'description', w.description,
        'type', w.type,
        'status', w.status,
        'priority', w.priority,
        'failure_categories', w.failure_categories,
        'failure_code', w.failure_code,
        'root_cause', w.root_cause,
        'actions_taken', w.actions_taken,
        'downtime_minutes', w.downtime_minutes,
        'created_at', w.created_at,
        'started_at', w.started_at,
        'completed_at', w.completed_at,
        'closed_at', w.closed_at,
        'reported_by_name', rep.full_name,
        'assigned_to_name', tech.full_name,
        'closed_by_name', cls.full_name,
        'events', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'event_type', e.event_type,
              'actor_name', act.full_name,
              'shift', e.shift,
              'is_cover', e.is_cover,
              'occurred_at', e.occurred_at,
              'old_status', e.old_status,
              'new_status', e.new_status,
              'payload', e.payload
            ) ORDER BY e.received_at ASC, e.id ASC
          )
          FROM public.work_order_events e
          LEFT JOIN public.user_profiles act ON act.id = e.actor_id
          WHERE e.work_order_id = w.id
        ), '[]'::jsonb)
      ) ORDER BY w.created_at DESC
    ),
    '[]'::jsonb
  )
  INTO v_work_orders
  FROM public.work_orders w
  LEFT JOIN public.user_profiles rep ON rep.id = w.reported_by
  LEFT JOIN public.user_profiles tech ON tech.id = w.assigned_to_technician_id
  LEFT JOIN public.user_profiles cls ON cls.id = w.closed_by
  WHERE w.machine_id = v_machine.id
    AND w.created_at >= p_from
    AND w.created_at < p_to;

  RETURN jsonb_build_object(
    'machine', jsonb_build_object(
      'id', v_machine.id,
      'code', v_machine.code,
      'name', v_machine.name,
      'department', v_machine.department,
      'status', v_machine.status
    ),
    'period_from', p_from,
    'period_to', p_to,
    'total_work_orders', v_total_wos,
    'breakdown_count', v_breakdown_count,
    'closed_count', v_closed_count,
    'total_downtime_minutes', v_total_dt,
    'mtbf_hours', v_mtbf,
    'mttr_minutes', v_mttr,
    'work_orders', v_work_orders
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_machine_period_report(TEXT, TIMESTAMPTZ, TIMESTAMPTZ) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_machine_period_report(TEXT, TIMESTAMPTZ, TIMESTAMPTZ) TO authenticated;

NOTIFY pgrst, 'reload schema';
