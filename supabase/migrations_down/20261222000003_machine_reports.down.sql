DROP FUNCTION IF EXISTS public.rpc_stop_hours_daily(date, date);

-- Restores the month report from 20261222000001.
CREATE OR REPLACE FUNCTION public.rpc_machine_month_report(p_month date DEFAULT NULL, p_department text DEFAULT NULL)
RETURNS TABLE (
  machine_id text, code text, name text, department text,
  calendar_hours numeric, running_hours numeric,
  downtime_hours numeric, breakdown_count integer,
  mechanical_count integer, electrical_count integer, both_count integer,
  internal_stop_hours numeric, internal_stop_count integer
)
LANGUAGE sql STABLE SET search_path = ''
AS $$
  WITH b AS (
    SELECT date_trunc('month', coalesce(p_month, current_date))::timestamptz AS ms
  ), r AS (SELECT ms, ms + interval '1 month' AS me FROM b),
  win AS (
    SELECT ms, me, greatest(extract(epoch FROM (least(now(), me) - ms)) / 3600.0, 0) AS cal_h FROM r
  )
  SELECT m.id, m.code, m.name, m.department,
    round(w.cal_h, 1),
    -- running = elapsed − every logged stop (process stops included) − internal stops
    round(greatest(w.cal_h - coalesce(d.all_mins, 0) / 60.0 - coalesce(i.mins, 0) / 60.0, 0), 1),
    round(coalesce(d.mins, 0) / 60.0, 1),
    coalesce(wo.total, 0)::int, coalesce(wo.mech, 0)::int, coalesce(wo.elec, 0)::int, coalesce(wo.both, 0)::int,
    round(coalesce(i.mins, 0) / 60.0, 1), coalesce(i.cnt, 0)::int
  FROM public.machines m
  CROSS JOIN win w
  LEFT JOIN LATERAL (
    SELECT
      sum(greatest(extract(epoch FROM (least(coalesce(l.ended_at, now()), w.me) - greatest(l.started_at, w.ms))) / 60.0, 0))
        FILTER (WHERE l.is_maintenance_requested OR l.category IN ('mechanicalBreakdown','electricalBreakdown','utilityFailure')) AS mins,
      sum(greatest(extract(epoch FROM (least(coalesce(l.ended_at, now()), w.me) - greatest(l.started_at, w.ms))) / 60.0, 0)) AS all_mins
    FROM public.downtime_logs l
    WHERE l.machine_id = m.id AND l.started_at < w.me AND coalesce(l.ended_at, now()) > w.ms
  ) d ON true
  LEFT JOIN LATERAL (
    SELECT sum(greatest(extract(epoch FROM (least(s.ended_at, w.me) - greatest(s.started_at, w.ms))) / 60.0, 0)) AS mins, count(*) AS cnt
    FROM public.machine_internal_stops s
    WHERE s.machine_id = m.id AND s.started_at < w.me AND s.ended_at > w.ms
  ) i ON true
  LEFT JOIN LATERAL (
    SELECT count(*) AS total,
           count(*) FILTER (WHERE o.breakdown_type = 'mechanical') AS mech,
           count(*) FILTER (WHERE o.breakdown_type = 'electrical') AS elec,
           count(*) FILTER (WHERE o.breakdown_type = 'mechanical_electrical') AS both
    FROM public.work_orders o
    WHERE o.machine_id = m.id AND o.type = 'breakdown' AND o.created_at >= w.ms AND o.created_at < w.me
  ) wo ON true
  WHERE p_department IS NULL OR m.department = p_department
  ORDER BY m.department, m.code;
$$;
REVOKE ALL ON FUNCTION public.rpc_machine_month_report(date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_machine_month_report(date, text) TO authenticated;

DROP FUNCTION IF EXISTS public.rpc_machine_report(timestamptz, timestamptz, text);
DROP VIEW IF EXISTS public.v_machine_stops;
DROP FUNCTION IF EXISTS public.span_hours(tstzmultirange);
