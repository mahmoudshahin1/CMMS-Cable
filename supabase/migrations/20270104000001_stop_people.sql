-- The report is pulled by what its reader picks: the machine, the shift, who reported, who repaired.
-- A stop now says who reported it, who worked on it, who helped, and how long the repair itself took.
-- The columns that were there stay as they were and come first, so an installed phone reads on.
DROP FUNCTION IF EXISTS public.rpc_stop_events(timestamptz, timestamptz, text);

CREATE FUNCTION public.rpc_stop_events(p_from timestamptz, p_to timestamptz, p_machine_id text DEFAULT NULL, p_before timestamptz DEFAULT NULL)
RETURNS TABLE(event_id uuid, work_order_id uuid, work_order_code text, machine_id text, code text, name text, department text, kind text, title text,
              cause text, action_taken text, technician text, status text, started_at timestamptz, ended_at timestamptz, hours numeric, shift text, shift_day date,
              reporter uuid, people uuid[], people_hours numeric[], helpers uuid[], repair_started_at timestamptz, repair_hours numeric)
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
           greatest(e.started_at, p_from) AS span_from, greatest(least(coalesce(e.ended_at, now()), p_to, now()), e.started_at, p_from) AS span_to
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
         e.reporter, coalesce(r.people, '{}'::uuid[]), coalesce(r.people_hours, '{}'::numeric[]),
         -- The helpers that are on the order now; one who came after the stop was over had no part in it.
         ARRAY(SELECT x.user_id FROM public.work_order_helpers x
               WHERE x.work_order_id = e.work_order_id AND x.added_at <= coalesce(e.ended_at, now()) AND x.user_id <> ALL (coalesce(r.people, '{}'::uuid[]))
               ORDER BY x.added_at, x.user_id),
         r.repair_started_at, r.repair_hours
  FROM page e
  LEFT JOIN public.user_profiles p ON p.id = e.person
  LEFT JOIN LATERAL (
    WITH changes AS (
      SELECT v.received_at AS at, v.old_status, v.new_status, v.event_type, v.actor_id, v.payload
      FROM public.work_order_events v WHERE v.work_order_id = e.work_order_id AND v.new_status IS NOT NULL
    ), legacy AS (
      -- An order from before these events were kept has only the time it was started, and who has it.
      SELECT e.order_started_at IS NOT NULL AND NOT EXISTS (SELECT 1 FROM changes c WHERE c.new_status = 'inProgress') AS yes
    ), work AS (
      -- The repair: as long as the order was being worked on. Waiting for a part, or for somebody to take it, is not repair.
      SELECT range_agg(tstzrange(t.began, t.ended)) * tstzmultirange(tstzrange(e.started_at, e.ended_at)) AS at
      FROM (
        SELECT c.at AS began, lead(c.at) OVER (ORDER BY c.at, c.new_status = 'inProgress') AS ended, c.new_status
        FROM changes c WHERE c.new_status IS DISTINCT FROM c.old_status
        UNION ALL
        SELECT e.order_started_at, NULL, 'inProgress' FROM legacy WHERE yes
      ) t WHERE t.new_status = 'inProgress'
    ), taken AS (
      -- Who had it from when: he who started it, or whom the admin gave it to, until it was given out again.
      SELECT coalesce(k.assigned_to, c.actor_id) AS who, c.at FROM changes c
      LEFT JOIN public.work_order_specialty_tracks k ON c.event_type = 'TRACK_STARTED' AND k.work_order_id = e.work_order_id AND k.specialty = c.payload ->> 'specialty'
      WHERE c.event_type IN ('REPAIR_STARTED', 'TRACK_STARTED')
      UNION ALL
      SELECT (c.payload -> 'changes' ->> 'assigned_to_technician_id')::uuid, c.at FROM changes c
      WHERE c.event_type = 'ADMIN_EDITED' AND c.new_status IN ('inProgress', 'pendingParts') AND c.payload -> 'changes' ->> 'assigned_to_technician_id' IS NOT NULL
    ), held AS (
      SELECT t.who, min(t.at) AS first_at, range_agg(tstzrange(t.at, (
          SELECT min(c.at) FROM changes c
          WHERE c.at > t.at AND ((c.new_status IN ('open', 'assigned') AND c.new_status IS DISTINCT FROM c.old_status)
                                 OR (c.event_type = 'ADMIN_EDITED' AND c.payload -> 'changes' ->> 'assigned_to_technician_id' IS NOT NULL))))) AS at
      FROM taken t GROUP BY t.who
    ), named AS (
      SELECT h.who, h.first_at, w.at * h.at AS at FROM held h, work w WHERE h.at && tstzrange(e.started_at, e.ended_at, '[]')
      UNION ALL
      -- Whose it is now, started or not; and where the history does not say, whoever the order names.
      SELECT e.person, 'infinity', CASE WHEN l.yes THEN w.at END FROM legacy l, work w
      WHERE e.person IS NOT NULL
        AND (l.yes OR (NOT e.past AND (e.ended_at IS NULL OR EXISTS (
              SELECT 1 FROM changes c WHERE c.event_type = 'ADMIN_EDITED' AND c.payload -> 'changes' ->> 'assigned_to_technician_id' IS NOT NULL))))
        AND NOT EXISTS (SELECT 1 FROM held h WHERE h.who = e.person AND h.at && tstzrange(e.started_at, e.ended_at, '[]'))
    ), span AS (
      SELECT tstzmultirange(tstzrange(e.span_from, e.span_to)) AS at
    )
    SELECT array_agg(n.who ORDER BY n.first_at, n.who) FILTER (WHERE n.who IS NOT NULL) AS people,
           -- Each man's own hours on it; empty where nobody wrote when he worked.
           array_agg(CASE WHEN n.at IS NOT NULL THEN (SELECT round(coalesce(sum(extract(epoch FROM upper(x) - lower(x))), 0) / 3600, 2) FROM unnest(n.at * s.at) x) END
                     ORDER BY n.first_at, n.who) FILTER (WHERE n.who IS NOT NULL) AS people_hours,
           max(lower(w.at)) AS repair_started_at,
           max(CASE WHEN NOT isempty(w.at) THEN (SELECT round(coalesce(sum(extract(epoch FROM upper(x) - lower(x))), 0) / 3600, 2) FROM unnest(w.at * s.at) x) END) AS repair_hours
    FROM work w CROSS JOIN span s LEFT JOIN named n ON true
  ) r ON e.work_order_id IS NOT NULL
  ORDER BY e.started_at DESC, e.event_id;
$$;
REVOKE ALL ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz, text, timestamptz) TO authenticated;
NOTIFY pgrst, 'reload schema';
