DROP TRIGGER IF EXISTS trg_work_order_code ON public.work_orders;
DROP FUNCTION IF EXISTS private.set_work_order_code();
DROP FUNCTION IF EXISTS private.work_order_code(text, integer);
DROP FUNCTION IF EXISTS public.rpc_stop_events(timestamptz, timestamptz);
DROP INDEX IF EXISTS public.work_orders_code_key;
ALTER TABLE public.work_orders DROP COLUMN IF EXISTS code;
DROP TABLE IF EXISTS private.work_order_counters;

-- Back to the report as migration 20261222000004 made it.
CREATE OR REPLACE FUNCTION public.rpc_stop_events(p_from timestamptz, p_to timestamptz)
RETURNS TABLE (
  event_id uuid, work_order_id uuid,
  machine_id text, code text, name text, department text,
  kind text, title text, cause text, action_taken text, technician text, status text,
  started_at timestamptz, ended_at timestamptz, hours numeric
)
LANGUAGE sql STABLE SET search_path = ''
AS $$
  WITH events AS (
    SELECT o.id AS event_id, o.id AS work_order_id, o.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical')
                THEN o.breakdown_type ELSE 'unspecified' END AS kind,
           o.title, o.root_cause AS cause, o.actions_taken AS action_taken, o.assigned_to_technician_id AS person, o.status,
           o.created_at AS started_at,
           CASE WHEN o.status IN ('completed', 'verified', 'verifiedClosed')
                THEN greatest(o.created_at, coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at
    FROM public.work_orders o
    WHERE o.type = 'breakdown'
    UNION ALL
    SELECT s.id, NULL, s.machine_id, 'internal', s.reason, s.category, NULL, NULL, 'closed', s.started_at, s.ended_at
    FROM public.machine_internal_stops s
    UNION ALL
    -- Old downtime log entries that never became a work order.
    SELECT l.id, NULL, l.machine_id,
           CASE l.category WHEN 'mechanicalBreakdown' THEN 'mechanical' WHEN 'electricalBreakdown' THEN 'electrical'
                ELSE CASE WHEN l.is_maintenance_requested OR l.category = 'utilityFailure' THEN 'unspecified' ELSE 'internal' END END,
           l.reason, NULL, NULL, NULL, CASE WHEN l.ended_at IS NULL THEN 'open' ELSE 'closed' END, l.started_at, l.ended_at
    FROM public.downtime_logs l
    WHERE l.work_order_id IS NULL
  )
  SELECT e.event_id, e.work_order_id, m.id, m.code, m.name, m.department,
         e.kind, coalesce(e.title, ''), coalesce(e.cause, ''), coalesce(e.action_taken, ''), coalesce(p.full_name, ''), e.status,
         e.started_at, e.ended_at,
         round(extract(epoch FROM least(coalesce(e.ended_at, now()), p_to, now()) - greatest(e.started_at, p_from))::numeric / 3600, 2)
  FROM events e
  JOIN public.machines m ON m.id = e.machine_id
  LEFT JOIN public.user_profiles p ON p.id = e.person
  WHERE e.started_at < p_to AND e.started_at <= now() AND coalesce(e.ended_at, now()) >= p_from
  ORDER BY e.started_at DESC
  LIMIT 1000;
$$;
REVOKE ALL ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz) TO authenticated;

NOTIFY pgrst, 'reload schema';
