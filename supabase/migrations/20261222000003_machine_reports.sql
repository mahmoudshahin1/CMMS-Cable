-- Machine reports that count the hours of breakdown work orders.
--
-- The first month report read downtime hours from downtime_logs only, but a
-- breakdown report never writes there, so a stopped machine showed 100% running
-- time. A breakdown now counts from its report until the repair is finished (or
-- until now while it is still open). Overlapping stops are merged, so an hour is
-- never subtracted twice.

-- Every recorded stop of a machine as a time range. RLS of the source tables applies.
CREATE OR REPLACE VIEW public.v_machine_stops WITH (security_invoker = true) AS
  SELECT o.machine_id, 'breakdown'::text AS kind,
         tstzrange(o.created_at, greatest(o.created_at,
           CASE WHEN o.status IN ('completed', 'verified', 'verifiedClosed')
                THEN coalesce(o.completed_at, o.closed_at, o.updated_at)
                ELSE now() END)) AS span
  FROM public.work_orders o
  WHERE o.type = 'breakdown'
  UNION ALL
  SELECT l.machine_id,
         CASE WHEN l.is_maintenance_requested
                OR l.category IN ('mechanicalBreakdown', 'electricalBreakdown', 'utilityFailure')
              THEN 'breakdown' ELSE 'process' END,
         tstzrange(l.started_at, greatest(l.started_at, coalesce(l.ended_at, now())))
  FROM public.downtime_logs l
  UNION ALL
  SELECT s.machine_id, 'internal', tstzrange(s.started_at, s.ended_at)
  FROM public.machine_internal_stops s;
REVOKE ALL ON public.v_machine_stops FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_machine_stops TO authenticated;

-- Total hours covered by a set of time ranges. In public because the reports run with the
-- rights of the user, who has no access to the private schema; it reads no data.
CREATE OR REPLACE FUNCTION public.span_hours(p_spans tstzmultirange)
RETURNS numeric LANGUAGE sql IMMUTABLE SET search_path = ''
AS $$
  SELECT coalesce(sum(extract(epoch FROM upper(r) - lower(r))), 0) / 3600.0 FROM unnest(p_spans) r
$$;
REVOKE ALL ON FUNCTION public.span_hours(tstzmultirange) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.span_hours(tstzmultirange) TO authenticated;

-- Running, breakdown and internal-stop hours of each machine in a period.
-- finished_* covers breakdowns whose repair ended in the period, timed from the report.
CREATE OR REPLACE FUNCTION public.rpc_machine_report(p_from timestamptz, p_to timestamptz, p_department text DEFAULT NULL)
RETURNS TABLE (
  machine_id text, code text, name text, department text, status text,
  calendar_hours numeric, running_hours numeric,
  downtime_hours numeric, breakdown_count integer,
  mechanical_count integer, electrical_count integer, both_count integer,
  internal_stop_hours numeric, internal_stop_count integer,
  finished_count integer, finished_hours numeric
)
LANGUAGE sql STABLE SET search_path = ''
AS $$
  WITH win AS (
    SELECT p_from AS ws, p_to AS we, tstzrange(p_from, greatest(p_from, least(now(), p_to))) AS period
  ), merged AS (
    SELECT s.machine_id,
           range_agg(s.span * w.period) AS all_spans,
           range_agg(s.span * w.period) FILTER (WHERE s.kind = 'breakdown') AS breakdown_spans,
           range_agg(s.span * w.period) FILTER (WHERE s.kind = 'internal') AS internal_spans,
           count(*) FILTER (WHERE s.kind = 'internal') AS internal_cnt
    FROM public.v_machine_stops s CROSS JOIN win w
    WHERE s.span && w.period
    GROUP BY s.machine_id
  ), wo AS (
    SELECT o.machine_id, count(*) AS total,
           count(*) FILTER (WHERE o.breakdown_type = 'mechanical') AS mech,
           count(*) FILTER (WHERE o.breakdown_type = 'electrical') AS elec,
           count(*) FILTER (WHERE o.breakdown_type = 'mechanical_electrical') AS both
    FROM public.work_orders o CROSS JOIN win w
    WHERE o.type = 'breakdown' AND o.created_at >= w.ws AND o.created_at < w.we
    GROUP BY o.machine_id
  ), fin AS (
    SELECT f.machine_id, count(*) AS total, sum(extract(epoch FROM f.done_at - f.created_at)) / 3600.0 AS hours
    FROM (
      SELECT o.machine_id, o.created_at, coalesce(o.completed_at, o.closed_at, o.updated_at) AS done_at
      FROM public.work_orders o
      WHERE o.type = 'breakdown' AND o.status IN ('completed', 'verified', 'verifiedClosed')
    ) f CROSS JOIN win w
    WHERE f.done_at >= greatest(w.ws, f.created_at) AND f.done_at < w.we
    GROUP BY f.machine_id
  )
  SELECT m.id, m.code, m.name, m.department, m.status,
    round(c.cal_h, 2),
    round(greatest(c.cal_h - coalesce(public.span_hours(g.all_spans), 0), 0), 2),
    round(coalesce(public.span_hours(g.breakdown_spans), 0), 2),
    coalesce(wo.total, 0)::int, coalesce(wo.mech, 0)::int, coalesce(wo.elec, 0)::int, coalesce(wo.both, 0)::int,
    round(coalesce(public.span_hours(g.internal_spans), 0), 2), coalesce(g.internal_cnt, 0)::int,
    coalesce(fin.total, 0)::int, round(coalesce(fin.hours, 0), 2)
  FROM public.machines m
  CROSS JOIN win w
  CROSS JOIN LATERAL (
    SELECT coalesce(extract(epoch FROM upper(w.period) - lower(w.period)), 0) / 3600.0 AS cal_h
  ) c
  LEFT JOIN merged g ON g.machine_id = m.id
  LEFT JOIN wo ON wo.machine_id = m.id
  LEFT JOIN fin ON fin.machine_id = m.id
  WHERE p_department IS NULL OR m.department = p_department
  ORDER BY m.department, m.code;
$$;
REVOKE ALL ON FUNCTION public.rpc_machine_report(timestamptz, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_machine_report(timestamptz, timestamptz, text) TO authenticated;

-- One calendar month (Cairo time). Same result columns as before.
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
    SELECT date_trunc('month', coalesce(p_month::timestamp, now() AT TIME ZONE 'Africa/Cairo')) AS ms
  )
  SELECT r.machine_id, r.code, r.name, r.department, round(r.calendar_hours, 1), round(r.running_hours, 1),
         round(r.downtime_hours, 1), r.breakdown_count, r.mechanical_count, r.electrical_count, r.both_count,
         round(r.internal_stop_hours, 1), r.internal_stop_count
  FROM b, public.rpc_machine_report(b.ms AT TIME ZONE 'Africa/Cairo',
                                    (b.ms + interval '1 month') AT TIME ZONE 'Africa/Cairo', p_department) r;
$$;
REVOKE ALL ON FUNCTION public.rpc_machine_month_report(date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_machine_month_report(date, text) TO authenticated;

-- Stopped hours per Cairo day and department, for the trend chart. Days without
-- stops are not returned. "other" is internal/process stops outside breakdowns.
CREATE OR REPLACE FUNCTION public.rpc_stop_hours_daily(p_from date, p_to date)
RETURNS TABLE (day date, department text, breakdown_hours numeric, other_hours numeric)
LANGUAGE sql STABLE SET search_path = ''
AS $$
  WITH days AS (
    SELECT d::date AS day,
           tstzrange(d AT TIME ZONE 'Africa/Cairo',
                     least(now(), (d + interval '1 day') AT TIME ZONE 'Africa/Cairo')) AS span
    FROM generate_series(p_from::timestamp, least(p_to, p_from + 92)::timestamp, interval '1 day') d
    WHERE d AT TIME ZONE 'Africa/Cairo' < now()
  ), per_machine AS (
    SELECT s.machine_id, d.day,
           range_agg(s.span * d.span) AS all_spans,
           range_agg(s.span * d.span) FILTER (WHERE s.kind = 'breakdown') AS breakdown_spans
    FROM days d JOIN public.v_machine_stops s ON s.span && d.span
    GROUP BY s.machine_id, d.day
  ), hours AS (
    SELECT p.day, p.machine_id, public.span_hours(p.all_spans) AS all_h,
           coalesce(public.span_hours(p.breakdown_spans), 0) AS breakdown_h
    FROM per_machine p
  )
  SELECT h.day, m.department, round(sum(h.breakdown_h), 1), round(sum(h.all_h - h.breakdown_h), 1)
  FROM hours h JOIN public.machines m ON m.id = h.machine_id
  GROUP BY h.day, m.department
  ORDER BY h.day, m.department;
$$;
REVOKE ALL ON FUNCTION public.rpc_stop_hours_daily(date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_stop_hours_daily(date, date) TO authenticated;

NOTIFY pgrst, 'reload schema';
