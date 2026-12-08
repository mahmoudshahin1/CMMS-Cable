-- ==============================================================================
-- 20261208000004_report_effective_categories.sql
-- Phase 2 review fix #2: Fall back to failure_codes.category or 'uncategorized'
-- when work_orders.failure_categories is empty in rpc_breakdown_report.
-- ==============================================================================

CREATE OR REPLACE FUNCTION public.rpc_breakdown_report(
  p_from TIMESTAMPTZ,
  p_to TIMESTAMPTZ,
  p_department TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_dept TEXT := nullif(trim(coalesce(p_department, '')), '');
  v_total INT;
  v_mttr NUMERIC;
  v_by_category JSONB;
  v_by_department JSONB;
  v_by_dept_category JSONB;
  v_top_failure_codes JSONB;
  v_top_spare_parts JSONB;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  IF NOT private.is_admin() THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING errcode = '42501';
  END IF;

  IF p_from IS NULL OR p_to IS NULL OR p_from >= p_to THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: p_from must be strictly before p_to' USING errcode = 'P0001';
  END IF;

  WITH scoped AS (
    SELECT w.id,
           m.department,
           w.failure_categories,
           w.failure_code,
           w.downtime_minutes,
           w.completed_at
    FROM public.work_orders w
    JOIN public.machines m ON m.id = w.machine_id
    WHERE w.type = 'breakdown'
      AND w.created_at >= p_from
      AND w.created_at < p_to
      AND (v_dept IS NULL OR m.department = v_dept)
  )
  SELECT
    count(DISTINCT id)::int,
    ROUND(AVG(downtime_minutes) FILTER (WHERE completed_at IS NOT NULL AND downtime_minutes IS NOT NULL)::numeric, 1)
  INTO v_total, v_mttr
  FROM scoped;

  WITH scoped AS (
    SELECT w.id,
           m.department,
           CASE
             WHEN coalesce(cardinality(w.failure_categories), 0) > 0 THEN w.failure_categories
             WHEN fc.category IS NOT NULL THEN ARRAY[fc.category]::text[]
             ELSE ARRAY['uncategorized']::text[]
           END AS effective_categories
    FROM public.work_orders w
    JOIN public.machines m ON m.id = w.machine_id
    LEFT JOIN public.failure_codes fc ON fc.code = w.failure_code
    WHERE w.type = 'breakdown'
      AND w.created_at >= p_from
      AND w.created_at < p_to
      AND (v_dept IS NULL OR m.department = v_dept)
  ),
  cat_rows AS (
    SELECT s.id, s.department, cat
    FROM scoped s
    CROSS JOIN LATERAL unnest(s.effective_categories) AS cat
  )
  SELECT COALESCE(
    jsonb_agg(jsonb_build_object('category', category, 'count', cnt) ORDER BY cnt DESC, category ASC),
    '[]'::jsonb
  )
  INTO v_by_category
  FROM (
    SELECT cat AS category, count(DISTINCT id)::int AS cnt
    FROM cat_rows
    GROUP BY cat
  ) q;

  WITH scoped AS (
    SELECT w.id, m.department, w.downtime_minutes
    FROM public.work_orders w
    JOIN public.machines m ON m.id = w.machine_id
    WHERE w.type = 'breakdown'
      AND w.created_at >= p_from
      AND w.created_at < p_to
      AND (v_dept IS NULL OR m.department = v_dept)
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'department', department,
        'count', cnt,
        'downtime_minutes', dt_sum
      ) ORDER BY cnt DESC, department ASC
    ),
    '[]'::jsonb
  )
  INTO v_by_department
  FROM (
    SELECT department,
           count(DISTINCT id)::int AS cnt,
           COALESCE(sum(downtime_minutes), 0)::int AS dt_sum
    FROM scoped
    GROUP BY department
  ) q;

  WITH scoped AS (
    SELECT w.id,
           m.department,
           CASE
             WHEN coalesce(cardinality(w.failure_categories), 0) > 0 THEN w.failure_categories
             WHEN fc.category IS NOT NULL THEN ARRAY[fc.category]::text[]
             ELSE ARRAY['uncategorized']::text[]
           END AS effective_categories
    FROM public.work_orders w
    JOIN public.machines m ON m.id = w.machine_id
    LEFT JOIN public.failure_codes fc ON fc.code = w.failure_code
    WHERE w.type = 'breakdown'
      AND w.created_at >= p_from
      AND w.created_at < p_to
      AND (v_dept IS NULL OR m.department = v_dept)
  ),
  dept_cat_rows AS (
    SELECT s.id, s.department, cat
    FROM scoped s
    CROSS JOIN LATERAL unnest(s.effective_categories) AS cat
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'department', department,
        'category', category,
        'count', cnt
      ) ORDER BY department ASC, cnt DESC, category ASC
    ),
    '[]'::jsonb
  )
  INTO v_by_dept_category
  FROM (
    SELECT department, cat AS category, count(DISTINCT id)::int AS cnt
    FROM dept_cat_rows
    GROUP BY department, cat
  ) q;

  WITH scoped AS (
    SELECT w.id, w.failure_code
    FROM public.work_orders w
    JOIN public.machines m ON m.id = w.machine_id
    WHERE w.type = 'breakdown'
      AND w.created_at >= p_from
      AND w.created_at < p_to
      AND (v_dept IS NULL OR m.department = v_dept)
      AND w.failure_code IS NOT NULL
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'code', code,
        'name_ar', name_ar,
        'name_en', name_en,
        'category', category,
        'count', cnt
      ) ORDER BY cnt DESC, code ASC
    ),
    '[]'::jsonb
  )
  INTO v_top_failure_codes
  FROM (
    SELECT fc.code,
           fc.name_ar,
           fc.name_en,
           fc.category,
           count(DISTINCT s.id)::int AS cnt
    FROM scoped s
    JOIN public.failure_codes fc ON fc.code = s.failure_code
    GROUP BY fc.code, fc.name_ar, fc.name_en, fc.category
    ORDER BY cnt DESC, fc.code ASC
    LIMIT 10
  ) q;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'part_code', part_code,
        'part_name', part_name,
        'quantity', qty,
        'cost', total_cost
      ) ORDER BY qty DESC, part_name ASC
    ),
    '[]'::jsonb
  )
  INTO v_top_spare_parts
  FROM (
    SELECT COALESCE(nullif(trim(wop.part_code), ''), '') AS part_code,
           wop.part_name,
           ROUND(COALESCE(sum(wop.quantity), 0)::numeric, 2) AS qty,
           ROUND(COALESCE(sum(wop.quantity * COALESCE(wop.unit_cost, 0)), 0)::numeric, 2) AS total_cost
    FROM public.work_order_parts wop
    JOIN public.work_orders w ON w.id = wop.work_order_id
    JOIN public.machines m ON m.id = w.machine_id
    WHERE w.type = 'breakdown'
      AND wop.occurred_at >= p_from
      AND wop.occurred_at < p_to
      AND (v_dept IS NULL OR m.department = v_dept)
    GROUP BY COALESCE(nullif(trim(wop.part_code), ''), ''), wop.part_name
    ORDER BY qty DESC, wop.part_name ASC
    LIMIT 10
  ) q;

  RETURN jsonb_build_object(
    'total_breakdowns', COALESCE(v_total, 0),
    'by_category', v_by_category,
    'by_department', v_by_department,
    'by_department_category', v_by_dept_category,
    'top_failure_codes', v_top_failure_codes,
    'top_spare_parts', v_top_spare_parts,
    'mttr_minutes', v_mttr
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_breakdown_report(TIMESTAMPTZ, TIMESTAMPTZ, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_breakdown_report(TIMESTAMPTZ, TIMESTAMPTZ, TEXT) TO authenticated;

NOTIFY pgrst, 'reload schema';
