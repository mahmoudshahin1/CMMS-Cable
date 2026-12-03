-- ==============================================================================
-- 20261204000008_dashboard_reliability_views.sql
-- Phase 8 (Task 8.1): Dashboard KPIs (Cairo Sat-Fri week, Cairo month),
-- 90-day machine and department MTBF/MTTR reliability views, and 30-day
-- repeat-failure alerts view. All views use security_invoker = true.
-- ==============================================================================

-- 1. v_dashboard_kpis (one row)
CREATE OR REPLACE VIEW public.v_dashboard_kpis
WITH (security_invoker = true) AS
WITH bounds AS (
  SELECT
    NOW() AS now_utc,
    (
      date_trunc('day', NOW() AT TIME ZONE 'Africa/Cairo')
      - make_interval(days => ((EXTRACT(DOW FROM (NOW() AT TIME ZONE 'Africa/Cairo'))::int + 1) % 7))
    ) AT TIME ZONE 'Africa/Cairo' AS week_start,
    (
      date_trunc('month', NOW() AT TIME ZONE 'Africa/Cairo')
    ) AT TIME ZONE 'Africa/Cairo' AS month_start,
    (
      date_trunc('month', NOW() AT TIME ZONE 'Africa/Cairo') + INTERVAL '1 month'
    ) AT TIME ZONE 'Africa/Cairo' AS month_end
)
SELECT
  COUNT(*) FILTER (
    WHERE w.status IN ('open', 'assigned', 'inProgress', 'pendingParts')
  )::int AS open_count,
  COUNT(*) FILTER (
    WHERE w.status IN ('open', 'assigned', 'inProgress', 'pendingParts')
      AND w.due_at IS NOT NULL
      AND w.due_at < b.now_utc
  )::int AS overdue_count,
  COUNT(*) FILTER (
    WHERE w.type = 'preventive'
      AND w.status <> 'verifiedClosed'
      AND w.due_at >= b.week_start
      AND w.due_at < b.week_start + INTERVAL '7 days'
  )::int AS pm_this_week,
  COUNT(*) FILTER (
    WHERE w.completed_at IS NOT NULL
      AND w.completed_at >= b.month_start
      AND w.completed_at < b.month_end
  )::int AS completed_this_month,
  (SELECT COUNT(*)::int FROM public.v_assets_in_downtime) AS assets_in_downtime
FROM bounds b
LEFT JOIN public.work_orders w ON TRUE
GROUP BY b.now_utc, b.week_start, b.month_start, b.month_end;

GRANT SELECT ON public.v_dashboard_kpis TO authenticated;

-- 2. v_reliability_machine_90d
CREATE OR REPLACE VIEW public.v_reliability_machine_90d
WITH (security_invoker = true) AS
WITH recent_breakdowns AS (
  SELECT
    w.id,
    w.machine_id,
    COALESCE(
      w.downtime_minutes::numeric,
      (
        SELECT SUM(
          EXTRACT(EPOCH FROM (COALESCE(dl.ended_at, NOW()) - dl.started_at)) / 60.0
        )
        FROM public.downtime_logs dl
        WHERE dl.work_order_id = w.id
      ),
      0::numeric
    ) AS effective_downtime_min,
    CASE
      WHEN w.started_at IS NOT NULL
       AND w.completed_at IS NOT NULL
       AND w.completed_at >= w.started_at
      THEN EXTRACT(EPOCH FROM (w.completed_at - w.started_at)) / 60.0
      ELSE NULL
    END AS repair_min
  FROM public.work_orders w
  WHERE w.type = 'breakdown'
    AND w.created_at >= NOW() - INTERVAL '90 days'
),
per_machine AS (
  SELECT
    m.id AS machine_id,
    m.code,
    m.name,
    m.department,
    COUNT(rb.id)::int AS failures,
    ROUND(COALESCE(SUM(rb.effective_downtime_min), 0), 1) AS downtime_minutes,
    ROUND(AVG(rb.repair_min), 1) AS mttr_minutes
  FROM public.machines m
  LEFT JOIN recent_breakdowns rb ON rb.machine_id = m.id
  GROUP BY m.id, m.code, m.name, m.department
)
SELECT
  pm.machine_id,
  pm.code,
  pm.name,
  pm.department,
  pm.failures,
  pm.downtime_minutes,
  CASE
    WHEN pm.failures > 0
    THEN ROUND(((90.0 * 24.0) - (pm.downtime_minutes / 60.0)) / pm.failures, 1)
    ELSE NULL
  END AS mtbf_hours,
  pm.mttr_minutes
FROM per_machine pm;

GRANT SELECT ON public.v_reliability_machine_90d TO authenticated;

-- 3. v_reliability_department_90d
CREATE OR REPLACE VIEW public.v_reliability_department_90d
WITH (security_invoker = true) AS
WITH recent_breakdowns AS (
  SELECT
    w.id,
    m.department,
    COALESCE(
      w.downtime_minutes::numeric,
      (
        SELECT SUM(
          EXTRACT(EPOCH FROM (COALESCE(dl.ended_at, NOW()) - dl.started_at)) / 60.0
        )
        FROM public.downtime_logs dl
        WHERE dl.work_order_id = w.id
      ),
      0::numeric
    ) AS effective_downtime_min,
    CASE
      WHEN w.started_at IS NOT NULL
       AND w.completed_at IS NOT NULL
       AND w.completed_at >= w.started_at
      THEN EXTRACT(EPOCH FROM (w.completed_at - w.started_at)) / 60.0
      ELSE NULL
    END AS repair_min
  FROM public.work_orders w
  JOIN public.machines m ON m.id = w.machine_id
  WHERE w.type = 'breakdown'
    AND w.created_at >= NOW() - INTERVAL '90 days'
),
dept_machines AS (
  SELECT department, COUNT(*)::int AS machine_count
  FROM public.machines
  GROUP BY department
),
dept_stats AS (
  SELECT
    department,
    COUNT(*)::int AS failures,
    ROUND(COALESCE(SUM(effective_downtime_min), 0), 1) AS downtime_minutes,
    ROUND(AVG(repair_min), 1) AS mttr_minutes
  FROM recent_breakdowns
  GROUP BY department
)
SELECT
  dm.department,
  dm.machine_count,
  COALESCE(ds.failures, 0)::int AS failures,
  COALESCE(ds.downtime_minutes, 0::numeric) AS downtime_minutes,
  CASE
    WHEN COALESCE(ds.failures, 0) > 0
    THEN ROUND(((dm.machine_count * 90.0 * 24.0) - (COALESCE(ds.downtime_minutes, 0) / 60.0)) / ds.failures, 1)
    ELSE NULL
  END AS mtbf_hours,
  ds.mttr_minutes
FROM dept_machines dm
LEFT JOIN dept_stats ds ON ds.department = dm.department;

GRANT SELECT ON public.v_reliability_department_90d TO authenticated;

-- 4. v_repeat_failures (same machine + same failure_code >= 3 times in last 30 days)
CREATE OR REPLACE VIEW public.v_repeat_failures
WITH (security_invoker = true) AS
SELECT
  m.id AS machine_id,
  m.code,
  m.name,
  m.department,
  w.failure_code,
  COALESCE(fc.name_ar, w.failure_code) AS failure_name_ar,
  COUNT(*)::int AS occurrences,
  MAX(w.created_at) AS last_at
FROM public.work_orders w
JOIN public.machines m ON m.id = w.machine_id
LEFT JOIN public.failure_codes fc ON fc.code = w.failure_code
WHERE w.failure_code IS NOT NULL
  AND w.created_at >= NOW() - INTERVAL '30 days'
GROUP BY m.id, m.code, m.name, m.department, w.failure_code, fc.name_ar
HAVING COUNT(*) >= 3
ORDER BY COUNT(*) DESC, MAX(w.created_at) DESC;

GRANT SELECT ON public.v_repeat_failures TO authenticated;
