-- The report is pulled by what its reader picks: the machine, the shift, who reported, who repaired.
-- A stop now says who reported it, who worked on it, who helped, and how long the repair itself took.
-- The columns that were there stay as they were and come first, so an installed phone reads on.
DROP FUNCTION IF EXISTS public.rpc_stop_events(timestamptz, timestamptz, text);

CREATE FUNCTION public.rpc_stop_events(p_from timestamptz, p_to timestamptz, p_machine_id text DEFAULT NULL, p_before timestamptz DEFAULT NULL)
RETURNS TABLE(event_id uuid, work_order_id uuid, work_order_code text, machine_id text, code text, name text, department text, kind text, title text,
              cause text, action_taken text, technician text, status text, started_at timestamptz, ended_at timestamptz, hours numeric, shift text, shift_day date,
              reporter uuid, people uuid[], helpers uuid[], repair_started_at timestamptz, repair_hours numeric)
LANGUAGE sql STABLE SET search_path TO '' AS $$
  WITH events AS (
    SELECT o.id AS event_id, o.id AS work_order_id, o.code AS work_order_code, o.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical')
                THEN o.breakdown_type ELSE 'unspecified' END AS kind,
           o.title, o.root_cause AS cause, o.actions_taken AS action_taken, o.assigned_to_technician_id AS person, o.status,
           coalesce(o.down_since, o.created_at) AS started_at,
           CASE WHEN o.status IN ('completed', 'verified', 'verifiedClosed')
                THEN greatest(coalesce(o.down_since, o.created_at), coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at, NULL::text AS shift, NULL::date AS shift_day,
           o.reported_by AS reporter, CASE WHEN o.status NOT IN ('open', 'assigned') THEN o.started_at END AS order_started_at, false AS past
    FROM public.work_orders o
    WHERE o.type = 'breakdown' AND o.partial_since IS NULL
    UNION ALL
    -- The same order, before it came back, or before the machine ran in part.
    SELECT s.id, o.id, o.code, s.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical') THEN o.breakdown_type ELSE 'unspecified' END,
           o.title, o.root_cause, o.actions_taken, o.assigned_to_technician_id, 'completed', s.started_at, s.ended_at, NULL, NULL,
           o.reported_by, o.started_at, true
    FROM public.work_order_past_stops s JOIN public.work_orders o ON o.id = s.work_order_id
    UNION ALL
    SELECT s.id, NULL, NULL, s.machine_id, 'internal', s.reason, s.category, NULL, NULL, 'closed', s.started_at, s.ended_at, s.shift, s.shift_day,
           s.created_by, NULL, false
    FROM public.machine_internal_stops s
    UNION ALL
    -- Old downtime log entries that never became a work order.
    SELECT l.id, NULL, NULL, l.machine_id,
           CASE l.category WHEN 'mechanicalBreakdown' THEN 'mechanical' WHEN 'electricalBreakdown' THEN 'electrical'
                ELSE CASE WHEN l.is_maintenance_requested OR l.category = 'utilityFailure' THEN 'unspecified' ELSE 'internal' END END,
           l.reason, NULL, NULL, NULL, CASE WHEN l.ended_at IS NULL THEN 'open' ELSE 'closed' END, l.started_at, l.ended_at, NULL, NULL,
           l.created_by, NULL, false
    FROM public.downtime_logs l
    WHERE l.work_order_id IS NULL
  ), page AS (
    SELECT e.*, m.code, m.name, m.department,
           greatest(e.started_at, p_from) AS span_from, least(coalesce(e.ended_at, now()), p_to, now()) AS span_to
    FROM events e
    JOIN public.machines m ON m.id = e.machine_id AND (NOT m.is_trial OR m.id = p_machine_id)
    WHERE e.started_at < p_to AND e.started_at <= now() AND coalesce(e.ended_at, now()) >= p_from
      AND (p_machine_id IS NULL OR e.machine_id = p_machine_id)
      -- A long period comes in pages, each from where the one before it ended.
      AND (p_before IS NULL OR e.started_at <= p_before)
    ORDER BY e.started_at DESC, e.event_id
    LIMIT 1000
  )
  SELECT e.event_id, e.work_order_id, e.work_order_code, e.machine_id, e.code, e.name, e.department,
         e.kind, coalesce(e.title, ''), coalesce(e.cause, ''), coalesce(e.action_taken, ''), coalesce(p.full_name, ''), e.status,
         e.started_at, e.ended_at,
         round(extract(epoch FROM e.span_to - e.span_from)::numeric / 3600, 2), e.shift, e.shift_day,
         e.reporter,
         coalesce(w.people, '{}'::uuid[])
           || CASE WHEN e.person IS NULL OR e.person = ANY (coalesce(w.people, '{}'::uuid[])) OR (e.past AND w.known) THEN '{}'::uuid[] ELSE ARRAY[e.person] END,
         coalesce(h.helpers, '{}'::uuid[]),
         r.started_at, r.hours
  FROM page e
  LEFT JOIN public.user_profiles p ON p.id = e.person
  -- Who started or finished a repair while the machine stood. `known`: the order says it, in this stop or another.
  LEFT JOIN LATERAL (
    SELECT array_agg(a.actor_id ORDER BY a.first_at, a.actor_id) FILTER (WHERE a.inside) AS people, count(*) > 0 AS known
    FROM (
      SELECT v.actor_id, min(v.received_at) AS first_at, bool_or(v.received_at BETWEEN e.started_at AND coalesce(e.ended_at, now())) AS inside
      FROM public.work_order_events v
      WHERE v.work_order_id = e.work_order_id AND v.event_type IN ('REPAIR_STARTED', 'TRACK_STARTED', 'TRACK_COMPLETED', 'REPAIR_COMPLETED')
      GROUP BY v.actor_id) a
  ) w ON e.work_order_id IS NOT NULL
  LEFT JOIN LATERAL (
    SELECT array_agg(x.user_id ORDER BY x.added_at, x.user_id) AS helpers FROM public.work_order_helpers x WHERE x.work_order_id = e.work_order_id
  ) h ON e.work_order_id IS NOT NULL
  -- The repair: as long as the order was being worked on. Waiting for a part, or for somebody to take it, is not repair.
  LEFT JOIN LATERAL (
    SELECT min(greatest(t.began, e.started_at)) AS started_at,
           round((sum(greatest(extract(epoch FROM least(t.ended, e.span_to) - greatest(t.began, e.span_from)), 0)) / 3600)::numeric, 2) AS hours
    FROM (
      SELECT v.received_at AS began, v.new_status,
             coalesce(lead(v.received_at) OVER (ORDER BY v.received_at, v.new_status = 'inProgress' DESC), now()) AS ended
      FROM public.work_order_events v
      WHERE v.work_order_id = e.work_order_id AND v.new_status IS NOT NULL
      UNION ALL
      -- An order from before these events were kept has only the time it was started.
      SELECT e.order_started_at, 'inProgress', coalesce(e.ended_at, now())
      WHERE e.order_started_at < coalesce(e.ended_at, now())
        AND NOT EXISTS (SELECT 1 FROM public.work_order_events v WHERE v.work_order_id = e.work_order_id AND v.new_status = 'inProgress')
    ) t
    WHERE t.new_status = 'inProgress' AND t.began < coalesce(e.ended_at, now()) AND t.ended > e.started_at
  ) r ON e.work_order_id IS NOT NULL
  ORDER BY e.started_at DESC, e.event_id;
$$;
REVOKE ALL ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz, text, timestamptz) TO authenticated;
NOTIFY pgrst, 'reload schema';
