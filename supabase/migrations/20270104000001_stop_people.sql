-- The report is pulled by what its reader picks: the machine, the shift, who reported, who repaired.
-- A stop now says who reported it, who worked on it, who helped, and how long the repair itself took.
-- The columns that were there stay as they were and come first, so an installed phone reads on.
DROP FUNCTION IF EXISTS public.rpc_stop_events(timestamptz, timestamptz, text);

CREATE FUNCTION public.rpc_stop_events(p_from timestamptz, p_to timestamptz, p_machine_id text DEFAULT NULL, p_before timestamptz DEFAULT NULL,
                                       p_repairs boolean DEFAULT false)
RETURNS TABLE(event_id uuid, work_order_id uuid, work_order_code text, machine_id text, code text, name text, department text, kind text, title text,
              cause text, action_taken text, technician text, status text, started_at timestamptz, ended_at timestamptz, hours numeric, shift text, shift_day date,
              reporter uuid, people uuid[], people_hours numeric[], helpers uuid[], repair_started_at timestamptz, repair_hours numeric, repaired_at timestamptz)
LANGUAGE sql STABLE SET search_path TO '' AS $$
  WITH events AS (
    SELECT o.id AS event_id, o.id AS work_order_id, o.code AS work_order_code, o.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical')
                THEN o.breakdown_type ELSE 'unspecified' END AS kind,
           o.title, o.root_cause AS cause, o.actions_taken AS action_taken, o.assigned_to_technician_id AS person, o.status,
           coalesce(o.down_since, o.created_at) AS started_at,
           CASE WHEN o.status IN ('completed', 'verified', 'verifiedClosed')
                THEN greatest(coalesce(o.down_since, o.created_at), coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at, NULL::text AS shift, NULL::date AS shift_day,
           o.reported_by AS reporter, CASE WHEN o.status NOT IN ('open', 'assigned') THEN o.started_at END AS order_started_at, false AS past,
           -- When the repair of the fault was finished for good: on its last stop only, so that it is counted once.
           CASE WHEN o.status IN ('completed', 'verified', 'verifiedClosed') THEN coalesce(o.completed_at, o.closed_at, o.updated_at) END AS repaired_at
    FROM public.work_orders o
    WHERE o.type = 'breakdown' AND o.partial_since IS NULL
    UNION ALL
    -- The same order, before it came back, or before the machine ran in part.
    SELECT s.id, o.id, o.code, s.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical') THEN o.breakdown_type ELSE 'unspecified' END,
           o.title, o.root_cause, o.actions_taken, o.assigned_to_technician_id, 'completed', s.started_at, s.ended_at, NULL, NULL,
           o.reported_by, o.started_at, true,
           -- The machine ran in part until it was repaired, so this was the last time it stood.
           CASE WHEN o.partial_since IS NOT NULL AND o.status IN ('completed', 'verified', 'verifiedClosed')
                  AND NOT EXISTS (SELECT 1 FROM public.work_order_past_stops n WHERE n.work_order_id = o.id AND n.started_at > s.started_at)
                THEN coalesce(o.completed_at, o.closed_at, o.updated_at) END
    FROM public.work_order_past_stops s JOIN public.work_orders o ON o.id = s.work_order_id
    UNION ALL
    SELECT s.id, NULL, NULL, s.machine_id, 'internal', s.reason, s.category, NULL, NULL, 'closed', s.started_at, s.ended_at, s.shift, s.shift_day,
           s.created_by, NULL, false, NULL
    FROM public.machine_internal_stops s
    UNION ALL
    -- Old downtime log entries that never became a work order.
    SELECT l.id, NULL, NULL, l.machine_id,
           CASE l.category WHEN 'mechanicalBreakdown' THEN 'mechanical' WHEN 'electricalBreakdown' THEN 'electrical'
                ELSE CASE WHEN l.is_maintenance_requested OR l.category = 'utilityFailure' THEN 'unspecified' ELSE 'internal' END END,
           l.reason, NULL, NULL, NULL, CASE WHEN l.ended_at IS NULL THEN 'open' ELSE 'closed' END, l.started_at, l.ended_at, NULL, NULL,
           l.created_by, NULL, false, NULL
    FROM public.downtime_logs l
    WHERE l.work_order_id IS NULL
  ), page AS (
    SELECT e.*, m.code, m.name, m.department,
           greatest(e.started_at, p_from) AS span_from, greatest(least(coalesce(e.ended_at, now()), p_to, now()), e.started_at, p_from) AS span_to
    FROM events e
    JOIN public.machines m ON m.id = e.machine_id AND (NOT m.is_trial OR m.id = p_machine_id)
    WHERE e.started_at < p_to AND e.started_at <= now() AND (coalesce(e.ended_at, now()) >= p_from
           -- Asked for the repairs too: the machine ran in part before the period and its repair was finished inside it.
           OR (p_repairs AND e.repaired_at >= p_from AND e.repaired_at < p_to))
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
         e.reporter, coalesce(r.people, '{}'::uuid[]), coalesce(r.people_hours, '{}'::numeric[]),
         -- The helpers that are on the order now; one who came after the stop was over had no part in it.
         ARRAY(SELECT x.user_id FROM public.work_order_helpers x
               WHERE r.people IS NOT NULL AND x.work_order_id = e.work_order_id AND x.added_at <= coalesce(e.ended_at, now()) AND x.user_id <> ALL (coalesce(r.people, '{}'::uuid[]))
               ORDER BY x.added_at, x.user_id),
         r.repair_started_at, r.repair_hours, e.repaired_at
  FROM page e
  LEFT JOIN public.user_profiles p ON p.id = e.person
  LEFT JOIN LATERAL (
    WITH changes AS (
      SELECT v.received_at AS at, v.old_status, v.new_status, v.event_type, v.actor_id, v.payload,
             v.event_type = 'ADMIN_EDITED' AND (v.payload -> 'changes') ? 'assigned_to_technician_id' AS given,
             v.new_status = 'open' AND v.old_status IS DISTINCT FROM 'open' AS freed,
             v.new_status IN ('completed', 'verified', 'verifiedClosed') AND (v.event_type IN ('REPAIR_COMPLETED', 'TRACK_COMPLETED')
               OR (v.event_type = 'ADMIN_EDITED' AND v.old_status NOT IN ('completed', 'verified', 'verifiedClosed'))) AS repaired
      FROM public.work_order_events v WHERE v.work_order_id = e.work_order_id AND v.new_status IS NOT NULL
    ), legacy AS (
      -- An order from before these events were kept has only the time it was started, and who has it.
      SELECT NOT EXISTS (SELECT 1 FROM changes) AS yes
    ), work AS (
      -- The repair: as long as the order was being worked on. Waiting for a part, or for somebody to take it, is not repair.
      SELECT range_agg(tstzrange(t.began, t.ended)) * tstzmultirange(tstzrange(e.started_at, e.ended_at)) AS at
      FROM (
        SELECT c.at AS began, lead(c.at) OVER (ORDER BY c.at, c.new_status = 'inProgress') AS ended, c.new_status
        FROM changes c WHERE c.new_status IS DISTINCT FROM c.old_status
        UNION ALL
        SELECT e.order_started_at, NULL, 'inProgress' FROM legacy l WHERE l.yes AND e.order_started_at IS NOT NULL
      ) t WHERE t.new_status = 'inProgress'
    ), marks AS (
      -- Who had the order, and on an old two-trade order each half of it, from when. Nobody: an all-zero id.
      SELECT '' AS lane, c.at, true AS running, NULL::uuid AS starter,
             CASE WHEN c.freed OR (c.given AND c.new_status = 'open') THEN '00000000-0000-0000-0000-000000000000'
                  WHEN c.given THEN coalesce(c.payload -> 'changes' ->> 'assigned_to_technician_id', '00000000-0000-0000-0000-000000000000')::uuid
                  WHEN c.event_type = 'ASSIGNED' THEN (c.payload ->> 'technician_id')::uuid
                  ELSE c.actor_id END AS who
      FROM changes c
      WHERE c.freed OR c.given OR c.event_type IN ('ASSIGNED', 'REPAIR_STARTED', 'REPAIR_COMPLETED') OR (c.event_type = 'TRACK_STARTED' AND c.old_status = 'open')
      UNION ALL
      SELECT c.payload ->> 'specialty', c.at, CASE c.event_type WHEN 'TRACK_STARTED' THEN true WHEN 'TRACK_COMPLETED' THEN false END,
             CASE WHEN c.event_type = 'TRACK_STARTED' THEN c.actor_id END, (c.payload ->> 'assignee_id')::uuid
      FROM changes c WHERE c.event_type IN ('TRACK_ASSIGNED', 'TRACK_REASSIGNED', 'TRACK_STARTED', 'TRACK_COMPLETED')
      UNION ALL
      SELECT k.lane, c.at, false, NULL, '00000000-0000-0000-0000-000000000000'
      FROM changes c, (SELECT DISTINCT payload ->> 'specialty' AS lane FROM changes WHERE event_type LIKE 'TRACK\_%') k WHERE c.freed
    ), carried AS (
      SELECT m.lane, tstzrange(m.at, lead(m.at) OVER w) AS at,
             (array_agg(m.running) FILTER (WHERE m.running IS NOT NULL) OVER w)[count(m.running) OVER w] AS running,
             coalesce(nullif((array_agg(m.who) FILTER (WHERE m.who IS NOT NULL) OVER w)[count(m.who) OVER w], '00000000-0000-0000-0000-000000000000'),
                      (array_agg(m.starter) FILTER (WHERE m.starter IS NOT NULL) OVER w)[count(m.starter) OVER w]) AS who
      FROM marks m WHERE m.lane IS NOT NULL
      WINDOW w AS (PARTITION BY m.lane ORDER BY m.at, coalesce(m.who = '00000000-0000-0000-0000-000000000000', false) DESC ROWS UNBOUNDED PRECEDING)
    ), worked AS (
      SELECT c.who, range_agg(c.at) * w.at AS at FROM carried c, work w
      WHERE c.running AND c.who IS NOT NULL
        -- Whoever took one half of a two-trade order counts by that half.
        AND NOT (c.lane = '' AND EXISTS (SELECT 1 FROM carried k WHERE k.lane <> '' AND k.running AND k.who = c.who AND k.at && tstzrange(e.started_at, e.ended_at)))
      GROUP BY c.who, w.at
    ), named AS (
      SELECT w.who, w.at FROM worked w WHERE NOT isempty(w.at)
      UNION ALL
      -- Those whose hours nobody wrote: whose it is now, started or not; whoever the finished order names;
      -- who had it when it was marked finished; who finished his half without having started it.
      SELECT x.who, CASE WHEN l.yes THEN w.at END
      FROM legacy l, work w, LATERAL (
        SELECT e.person AS who WHERE NOT e.past AND (e.ended_at IS NULL OR l.yes OR EXISTS (SELECT 1 FROM changes c WHERE c.repaired))
        UNION
        SELECT c.who FROM carried c WHERE e.past AND c.lane = '' AND NOT EXISTS (SELECT 1 FROM changes f WHERE f.event_type = 'PARTIAL_RUN' AND f.at = e.ended_at)
          AND c.at @> (SELECT max(f.at) FROM changes f WHERE f.repaired AND f.at <= (
                SELECT min(b.at) FROM changes b WHERE b.at >= e.ended_at AND b.old_status IN ('completed', 'verified', 'verifiedClosed')
                  AND b.new_status NOT IN ('completed', 'verified', 'verifiedClosed')))
        UNION
        -- Finished while the machine ran in part: the repair is on this stop, so is the name of who finished it.
        SELECT e.person WHERE e.past AND e.repaired_at IS NOT NULL AND EXISTS (SELECT 1 FROM changes c WHERE c.repaired)
        UNION
        SELECT c.actor_id FROM changes c WHERE c.event_type = 'TRACK_COMPLETED' AND c.at BETWEEN e.started_at AND coalesce(e.ended_at, now())
          AND NOT EXISTS (SELECT 1 FROM changes b WHERE b.event_type = 'TRACK_STARTED' AND b.at <= c.at AND b.payload ->> 'specialty' = c.payload ->> 'specialty')
      ) x
      WHERE x.who IS NOT NULL AND NOT EXISTS (SELECT 1 FROM worked k WHERE k.who = x.who AND NOT isempty(k.at))
    ), span AS (
      SELECT tstzmultirange(tstzrange(e.span_from, e.span_to)) AS at
    )
    SELECT array_agg(n.who ORDER BY lower(n.at), n.who) FILTER (WHERE n.who IS NOT NULL) AS people,
           -- Each man's own hours on it; empty where nobody wrote when he worked.
           array_agg(CASE WHEN NOT isempty(n.at) THEN (SELECT round(coalesce(sum(extract(epoch FROM upper(x) - lower(x))), 0) / 3600, 2) FROM unnest(n.at * s.at) x) END
                     ORDER BY lower(n.at), n.who) FILTER (WHERE n.who IS NOT NULL) AS people_hours,
           max(lower(w.at)) AS repair_started_at,
           max(CASE WHEN NOT isempty(w.at) THEN (SELECT round(coalesce(sum(extract(epoch FROM upper(x) - lower(x))), 0) / 3600, 2) FROM unnest(w.at * s.at) x) END) AS repair_hours
    FROM work w CROSS JOIN span s LEFT JOIN named n ON true
  ) r ON e.work_order_id IS NOT NULL
  ORDER BY e.started_at DESC, e.event_id;
$$;
REVOKE ALL ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz, text, timestamptz, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz, text, timestamptz, boolean) TO authenticated;
NOTIFY pgrst, 'reload schema';
