-- The report's stops as 20270103000001 left them: without who reported, who repaired and the repair's own hours.
DROP FUNCTION IF EXISTS public.rpc_stop_events(timestamptz, timestamptz, text, timestamptz, boolean);
CREATE OR REPLACE FUNCTION public.rpc_stop_events(p_from timestamp with time zone, p_to timestamp with time zone, p_machine_id text DEFAULT NULL::text)
 RETURNS TABLE(event_id uuid, work_order_id uuid, work_order_code text, machine_id text, code text, name text, department text, kind text, title text, cause text, action_taken text, technician text, status text, started_at timestamp with time zone, ended_at timestamp with time zone, hours numeric, shift text, shift_day date)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  WITH events AS (
    SELECT o.id AS event_id, o.id AS work_order_id, o.code AS work_order_code, o.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical')
                THEN o.breakdown_type ELSE 'unspecified' END AS kind,
           o.title, o.root_cause AS cause, o.actions_taken AS action_taken, o.assigned_to_technician_id AS person, o.status,
           coalesce(o.down_since, o.created_at) AS started_at,
           CASE WHEN o.status IN ('completed', 'verified', 'verifiedClosed')
                THEN greatest(coalesce(o.down_since, o.created_at), coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at, NULL::text AS shift, NULL::date AS shift_day
    FROM public.work_orders o
    WHERE o.type = 'breakdown' AND o.partial_since IS NULL
    UNION ALL
    -- The same order, before it came back, or before the machine ran in part.
    SELECT s.id, o.id, o.code, s.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical') THEN o.breakdown_type ELSE 'unspecified' END,
           o.title, o.root_cause, o.actions_taken, o.assigned_to_technician_id, 'completed', s.started_at, s.ended_at, NULL, NULL
    FROM public.work_order_past_stops s JOIN public.work_orders o ON o.id = s.work_order_id
    UNION ALL
    SELECT s.id, NULL, NULL, s.machine_id, 'internal', s.reason, s.category, NULL, NULL, 'closed', s.started_at, s.ended_at, s.shift, s.shift_day
    FROM public.machine_internal_stops s
    UNION ALL
    -- Old downtime log entries that never became a work order.
    SELECT l.id, NULL, NULL, l.machine_id,
           CASE l.category WHEN 'mechanicalBreakdown' THEN 'mechanical' WHEN 'electricalBreakdown' THEN 'electrical'
                ELSE CASE WHEN l.is_maintenance_requested OR l.category = 'utilityFailure' THEN 'unspecified' ELSE 'internal' END END,
           l.reason, NULL, NULL, NULL, CASE WHEN l.ended_at IS NULL THEN 'open' ELSE 'closed' END, l.started_at, l.ended_at, NULL, NULL
    FROM public.downtime_logs l
    WHERE l.work_order_id IS NULL
  )
  SELECT e.event_id, e.work_order_id, e.work_order_code, m.id, m.code, m.name, m.department,
         e.kind, coalesce(e.title, ''), coalesce(e.cause, ''), coalesce(e.action_taken, ''), coalesce(p.full_name, ''), e.status,
         e.started_at, e.ended_at,
         round(extract(epoch FROM least(coalesce(e.ended_at, now()), p_to, now()) - greatest(e.started_at, p_from))::numeric / 3600, 2), e.shift, e.shift_day
  FROM events e
  JOIN public.machines m ON m.id = e.machine_id AND (NOT m.is_trial OR m.id = p_machine_id)
  LEFT JOIN public.user_profiles p ON p.id = e.person
  WHERE e.started_at < p_to AND e.started_at <= now() AND coalesce(e.ended_at, now()) >= p_from
    AND (p_machine_id IS NULL OR e.machine_id = p_machine_id)
  ORDER BY e.started_at DESC
  LIMIT 1000;
$function$;
REVOKE ALL ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz, text) TO authenticated;
NOTIFY pgrst, 'reload schema';
