-- Run it in one transaction: psql -1. First this one, then 20270103000001.
-- Takes the flow builder away: the drawings stay in the tables of 20270103000001 until that one goes too.
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM public.work_orders w JOIN public.machines m ON m.id = w.machine_id AND m.is_trial) OR EXISTS (SELECT 1 FROM public.requests r JOIN public.machines m ON m.id = r.machine_id AND m.is_trial) THEN
    RAISE EXCEPTION 'Delete the trial reports first (Admin, Flows, a flow, Reports that went through, Trial reports): without the trial machine''s mark they would count as real ones.';
  END IF;
END $$;
DROP TRIGGER IF EXISTS trg_guard_flow_role ON public.factory_roles;
DROP POLICY IF EXISTS trial_machine ON public.machines;
DELETE FROM public.machine_internal_stops s USING public.machines m WHERE m.id = s.machine_id AND m.is_trial;
DELETE FROM public.machines WHERE is_trial;
SET check_function_bodies = off;
-- As they were before.
CREATE OR REPLACE FUNCTION private.can_access_machine(p_machine_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT coalesce(private.can_access_factory(private.machine_factory(p_machine_id)), false);
$function$;
CREATE OR REPLACE FUNCTION private.can_see_request(p_request requests)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT private.is_admin() OR (
    EXISTS (SELECT 1 FROM public.request_flows f WHERE f.id = p_request.flow_id AND f.status IN ('active', 'hidden'))
    AND (
      (p_request.created_by = auth.uid() AND EXISTS (SELECT 1 FROM public.user_profiles u WHERE u.id = auth.uid() AND u.is_active))
      OR upper(coalesce(private.current_app_role(), '')) = 'PLANT_MANAGER'
      OR EXISTS (SELECT 1 FROM public.request_flow_steps s
                 WHERE s.flow_id = p_request.flow_id AND s.actor <> 'requester'
                   AND private.may_do_step(auth.uid(), s, p_request.department, p_request.workshop_id, p_request.created_by)))) OR private.was_asked('request', p_request.id)
$function$;
CREATE OR REPLACE FUNCTION private.check_setting()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  v jsonb;
  k text;
BEGIN
  NEW.updated_at := now();
  IF NEW.key = 'idle_timeout_minutes' AND NEW.value !~ '^(0|[1-9][0-9]{0,3})$' THEN
    RAISE EXCEPTION 'VALIDATION: idle_timeout_minutes' USING ERRCODE = '22023';
  END IF;
  IF NEW.key NOT IN ('order_flow', 'due_hours', 'shifts', 'common_faults', 'internal_stop_reasons', 'features', 'daily_report') THEN
    RETURN NEW;
  END IF;
  BEGIN
    v := NEW.value::jsonb;
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION 'VALIDATION: % is not valid', NEW.key USING ERRCODE = '22023';
  END;
  IF NEW.key IN ('common_faults', 'internal_stop_reasons') THEN
    IF jsonb_typeof(v) <> 'array' OR jsonb_array_length(v) > 200 THEN
      RAISE EXCEPTION 'VALIDATION: % must be a list', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF jsonb_typeof(v) <> 'object' THEN
    RAISE EXCEPTION 'VALIDATION: % is not valid', NEW.key USING ERRCODE = '22023';
  END IF;
  IF NEW.key = 'due_hours' THEN
    FOREACH k IN ARRAY ARRAY['critical', 'high', 'medium', 'low'] LOOP
      IF coalesce(jsonb_typeof(v -> k), '') <> 'number' OR (v ->> k)::numeric NOT BETWEEN 0.25 AND 8760 THEN
        RAISE EXCEPTION 'VALIDATION: due_hours %', k USING ERRCODE = '22023';
      END IF;
    END LOOP;
  ELSIF NEW.key = 'shifts' THEN
    FOREACH k IN ARRAY ARRAY['shift1', 'shift2', 'shift3'] LOOP
      IF coalesce(v ->> k, '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
        RAISE EXCEPTION 'VALIDATION: shifts %', k USING ERRCODE = '22023';
      END IF;
    END LOOP;
  ELSIF NEW.key = 'order_flow' THEN
    IF coalesce(v ->> 'test_run', 'optional') NOT IN ('off', 'optional', 'required')
       OR coalesce(v ->> 'auto_close_hours', '0') !~ '^[0-9]{1,4}$' THEN
      RAISE EXCEPTION 'VALIDATION: order_flow' USING ERRCODE = '22023';
    END IF;
    FOREACH k IN ARRAY ARRAY['require_root_cause', 'require_failure_code', 'require_photo', 'reviewer_must_differ', 'allow_pending_parts'] LOOP
      IF v ? k AND jsonb_typeof(v -> k) <> 'boolean' THEN
        RAISE EXCEPTION 'VALIDATION: order_flow %', k USING ERRCODE = '22023';
      END IF;
    END LOOP;
  END IF;
  RETURN NEW;
END $function$;
CREATE OR REPLACE FUNCTION private.log_setup_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_old jsonb := CASE WHEN TG_OP = 'INSERT' THEN '{}'::jsonb ELSE to_jsonb(OLD) END;
  v_new jsonb := CASE WHEN TG_OP = 'DELETE' THEN '{}'::jsonb ELSE to_jsonb(NEW) END;
  v_keys text[];
BEGIN
  IF NOT private.is_admin() THEN RETURN NULL; END IF;
  SELECT array_agg(k) INTO v_keys
  FROM (SELECT jsonb_object_keys(v_old || v_new) AS k) x
  WHERE v_old -> k IS DISTINCT FROM v_new -> k
    AND k NOT IN ('updated_at', 'created_at', 'status', 'last_maintenance_at', 'current_speed_mpm', 'total_meters_produced', 'last_generated_at', 'runtime_hours');
  IF v_keys IS NULL THEN RETURN NULL; END IF;
  PERFORM private.admin_log(auth.uid(), TG_TABLE_NAME || '.' || lower(TG_OP), NULL, jsonb_build_object(
    'what', coalesce(v_new ->> 'code', v_old ->> 'code', v_new ->> 'key', v_old ->> 'key', v_new ->> 'name_ar', v_old ->> 'name_ar',
                     v_new ->> 'role_code', v_old ->> 'role_code', v_new ->> 'id', v_old ->> 'id'),
    'before', (SELECT jsonb_object_agg(k, v_old -> k) FROM unnest(v_keys) k WHERE v_old ? k),
    'after', (SELECT jsonb_object_agg(k, v_new -> k) FROM unnest(v_keys) k WHERE v_new ? k)));
  RETURN NULL;
END $function$;
CREATE OR REPLACE FUNCTION private.my_machine_ids()
 RETURNS SETOF text
 LANGUAGE sql
 STABLE SECURITY DEFINER ROWS 100
 SET search_path TO ''
AS $function$ SELECT m.id FROM public.machines m WHERE m.factory_code IN (SELECT private.my_factory_codes()) $function$;
CREATE OR REPLACE FUNCTION private.people_on_orders()
 RETURNS TABLE(user_id uuid, work_order_id uuid, working boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT x.user_id, x.id, bool_or(x.working) FROM (
    SELECT w.assigned_to_technician_id AS user_id, w.id, w.status = 'inProgress' AS working FROM public.work_orders w
    WHERE w.status IN ('assigned', 'inProgress', 'pendingParts') AND w.assigned_to_technician_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM public.work_order_specialty_tracks t WHERE t.work_order_id = w.id AND t.assigned_to = w.assigned_to_technician_id)
    UNION ALL
    SELECT t.assigned_to, w.id, t.status = 'inProgress' AND w.status = 'inProgress' FROM public.work_order_specialty_tracks t JOIN public.work_orders w ON w.id = t.work_order_id
    WHERE t.assigned_to IS NOT NULL AND t.status IN ('assigned', 'inProgress') AND w.status IN ('assigned', 'inProgress', 'pendingParts')
    UNION ALL
    SELECT h.user_id, w.id, w.status = 'inProgress' FROM public.work_order_helpers h JOIN public.work_orders w ON w.id = h.work_order_id
    WHERE w.status IN ('assigned', 'inProgress', 'pendingParts')
  ) x GROUP BY x.user_id, x.id
$function$;
CREATE OR REPLACE FUNCTION private.pm_machines(p_plan pm_templates)
 RETURNS SETOF text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT m.id FROM public.machines m
  WHERE CASE WHEN cardinality(p_plan.machine_ids) > 0 THEN m.id = ANY (p_plan.machine_ids) ELSE m.department = p_plan.department END
$function$;
CREATE OR REPLACE FUNCTION private.report_machines(p_user uuid)
 RETURNS SETOF text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  WITH r AS (SELECT departments, machine_ids, cardinality(departments) + cardinality(machine_ids) > 0 AS chosen FROM public.report_recipients WHERE user_id = p_user),
       u AS (SELECT * FROM public.user_profiles WHERE id = p_user),
       own AS (SELECT d.code FROM public.factory_departments d WHERE private.user_owns_department(p_user, d.code)
               UNION SELECT department FROM public.department_engineers WHERE user_id = p_user)
  SELECT m.id FROM public.machines m
  WHERE CASE WHEN (SELECT chosen FROM r) THEN m.department = ANY ((SELECT departments FROM r)::text[]) OR m.id = ANY ((SELECT machine_ids FROM r)::text[])
             WHEN EXISTS (SELECT 1 FROM public.user_machine_assignments a WHERE a.user_id = p_user) THEN
               m.id IN (SELECT machine_id FROM public.user_machine_assignments WHERE user_id = p_user) OR m.department IN (SELECT department FROM public.department_engineers WHERE user_id = p_user)
             WHEN EXISTS (SELECT 1 FROM own) THEN m.department IN (SELECT code FROM own)
             -- Maintenance and managers without a department look after every machine.
             ELSE upper(private.effective_role((SELECT role FROM u))) NOT IN ('OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER') END
$function$;
CREATE OR REPLACE FUNCTION public.rpc_breakdown_report(p_from timestamp with time zone, p_to timestamp with time zone, p_department text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
           ROUND(COALESCE(sum((wop.quantity - wop.returned_quantity)), 0)::numeric, 2) AS qty,
           ROUND(COALESCE(sum((wop.quantity - wop.returned_quantity) * COALESCE(wop.unit_cost, 0)), 0)::numeric, 2) AS total_cost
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
$function$;
CREATE OR REPLACE FUNCTION public.rpc_machine_report(p_from timestamp with time zone, p_to timestamp with time zone, p_department text DEFAULT NULL::text)
 RETURNS TABLE(machine_id text, code text, name text, department text, status text, calendar_hours numeric, running_hours numeric, downtime_hours numeric, breakdown_count integer, mechanical_count integer, electrical_count integer, both_count integer, internal_stop_hours numeric, internal_stop_count integer, finished_count integer, finished_hours numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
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
      SELECT o.machine_id, coalesce(o.down_since, o.created_at) AS created_at, coalesce(o.completed_at, o.closed_at, o.updated_at) AS done_at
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
$function$;
CREATE OR REPLACE FUNCTION public.rpc_shift_summary(p_day date DEFAULT NULL::date, p_shift text DEFAULT NULL::text, p_factory text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_day date := coalesce(p_day, private.shift_day(now()));
  v_shift text := coalesce(p_shift, private.cairo_shift_at(now()));
  v_span tstzrange;
  v_factories text[];
BEGIN
  IF NOT private.follows_shift() THEN RAISE EXCEPTION 'FORBIDDEN: shift summary' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF v_shift NOT IN ('shift1', 'shift2', 'shift3') THEN RAISE EXCEPTION 'INVALID_ARGUMENT: shift' USING ERRCODE = 'P0001'; END IF;
  v_span := private.shift_span(v_day, v_shift);
  SELECT coalesce(array_agg(f), '{}') INTO v_factories FROM private.my_factory_codes() f WHERE p_factory IS NULL OR f = p_factory;

  RETURN (
    WITH o AS (
      SELECT w.*, m.code AS machine_code, m.name AS machine_name FROM public.work_orders w JOIN public.machines m ON m.id = w.machine_id
      WHERE m.factory_code = ANY (v_factories)
    ), holds AS (
      SELECT h.*, extract(epoch FROM least(coalesce(h.ended_at, now()), upper(v_span), now()) - greatest(h.started_at, lower(v_span))) / 60 AS minutes
      FROM public.work_order_holds h JOIN o ON o.id = h.work_order_id
      WHERE h.started_at < upper(v_span) AND coalesce(h.ended_at, now()) > lower(v_span)
    ), did AS (
      SELECT e.actor_id, e.work_order_id, e.event_type FROM public.work_order_events e JOIN o ON o.id = e.work_order_id
      WHERE e.received_at >= lower(v_span) AND e.received_at < upper(v_span)
    ), people AS (
      SELECT u.id, u.full_name, lower(coalesce(u.specialty, '')) AS specialty,
             (SELECT count(DISTINCT d.work_order_id) FROM did d WHERE d.actor_id = u.id AND d.event_type IN ('REPAIR_COMPLETED', 'TRACK_COMPLETED')) AS finished,
             (SELECT count(*) FROM private.people_on_orders() p JOIN o ON o.id = p.work_order_id WHERE p.user_id = u.id) AS orders,
             coalesce((SELECT string_agg(o.code, '، ' ORDER BY o.code) FROM private.people_on_orders() p JOIN o ON o.id = p.work_order_id WHERE p.user_id = u.id AND p.working), '') AS working_on,
             EXISTS (SELECT 1 FROM did d WHERE d.actor_id = u.id) AS seen
      FROM public.user_profiles u WHERE u.is_active AND private.role_has(u.role, 'order_execute')
    )
    SELECT jsonb_build_object(
      'day', v_day, 'shift', v_shift, 'from', lower(v_span), 'to', upper(v_span), 'now', now() <@ v_span,
      'crew', (SELECT sum(c.technicians) FROM public.shift_crew c WHERE c.day = v_day AND c.shift = v_shift AND c.factory_code = ANY (v_factories)),
      'worked', (SELECT count(*) FROM people WHERE seen),
      'opened', (SELECT count(*) FROM o WHERE created_at >= lower(v_span) AND created_at < upper(v_span)),
      'finished', (SELECT count(*) FROM o WHERE completed_at >= lower(v_span) AND completed_at < upper(v_span)),
      'closed', (SELECT count(*) FROM o WHERE closed_at >= lower(v_span) AND closed_at < upper(v_span)),
      'open_now', (SELECT count(*) FROM o WHERE status IN ('open', 'assigned', 'inProgress', 'pendingParts')),
      'stopped_now', (SELECT count(DISTINCT machine_id) FROM o WHERE type = 'breakdown' AND running_percent IS NULL AND status IN ('open', 'assigned', 'inProgress', 'pendingParts')),
      'waiting', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', id, 'code', code, 'title', title, 'machine', machine_code, 'machine_id', machine_id, 'reason', hold_reason, 'since', hold_since,
                    'outside', private.hold_is_outside(hold_reason), 'note', coalesce((SELECT h.note FROM public.work_order_holds h WHERE h.work_order_id = o.id AND h.ended_at IS NULL ORDER BY h.started_at DESC LIMIT 1), '')) ORDER BY hold_since), '[]')
                  FROM o WHERE status = 'pendingParts'),
      'partial', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', id, 'code', code, 'title', title, 'machine', machine_code, 'machine_id', machine_id, 'percent', running_percent, 'since', partial_since) ORDER BY partial_since), '[]')
                  FROM o WHERE running_percent IS NOT NULL AND status IN ('open', 'assigned', 'inProgress', 'pendingParts')),
      'back_in_part', (SELECT count(DISTINCT work_order_id) FROM did WHERE event_type = 'PARTIAL_RUN'),
      'outside_minutes', (SELECT coalesce(round(sum(minutes)), 0) FROM holds WHERE private.hold_is_outside(reason)),
      'inside_minutes', (SELECT coalesce(round(sum(minutes)), 0) FROM holds WHERE NOT private.hold_is_outside(reason)),
      'people', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', full_name, 'specialty', specialty, 'finished', finished, 'orders', orders, 'working_on', working_on) ORDER BY finished DESC, orders DESC, full_name), '[]')
                 FROM people WHERE seen OR orders > 0)
    ));
END $function$;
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
  JOIN public.machines m ON m.id = e.machine_id
  LEFT JOIN public.user_profiles p ON p.id = e.person
  WHERE e.started_at < p_to AND e.started_at <= now() AND coalesce(e.ended_at, now()) >= p_from
    AND (p_machine_id IS NULL OR e.machine_id = p_machine_id)
  ORDER BY e.started_at DESC
  LIMIT 1000;
$function$;
CREATE OR REPLACE FUNCTION public.rpc_stop_hours_daily(p_from date, p_to date)
 RETURNS TABLE(day date, department text, breakdown_hours numeric, other_hours numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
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
$function$;
CREATE OR REPLACE VIEW public.v_assets_in_downtime WITH (security_invoker=true) AS
SELECT m.id,
    m.code,
    m.name,
    m.department,
    m.status,
    dl.since
   FROM (machines m
     LEFT JOIN ( SELECT downtime_logs.machine_id,
            min(downtime_logs.started_at) AS since
           FROM downtime_logs
          WHERE (downtime_logs.ended_at IS NULL)
          GROUP BY downtime_logs.machine_id) dl ON ((dl.machine_id = m.id)))
  WHERE (m.status = ANY (ARRAY['downtimeMaintenance'::text, 'underRepair'::text, 'down'::text]));
CREATE OR REPLACE VIEW public.v_bad_actors_30d WITH (security_invoker=true) AS
WITH breakdowns AS (
         SELECT work_orders.machine_id,
            count(*) AS breakdown_count
           FROM work_orders
          WHERE ((work_orders.type = 'breakdown'::text) AND (work_orders.created_at >= (now() - '30 days'::interval)))
          GROUP BY work_orders.machine_id
        ), downtime AS (
         SELECT d.machine_id,
            sum(
                CASE
                    WHEN (COALESCE(minutes.recorded_minutes, (0)::numeric) > (0)::numeric) THEN minutes.recorded_minutes
                    ELSE GREATEST((EXTRACT(epoch FROM (COALESCE(d.ended_at, now()) - d.started_at)) / (60)::numeric), (0)::numeric)
                END) AS total_downtime_minutes
           FROM (downtime_logs d
             CROSS JOIN LATERAL ( SELECT COALESCE(sum(((entry.value #>> '{}'::text[]))::numeric), (0)::numeric) AS recorded_minutes
                   FROM jsonb_each(
                        CASE
                            WHEN (jsonb_typeof(d.shift_minutes) = 'object'::text) THEN d.shift_minutes
                            ELSE '{}'::jsonb
                        END) entry(key, value)
                  WHERE (jsonb_typeof(entry.value) = 'number'::text)) minutes)
          WHERE (d.started_at >= (now() - '30 days'::interval))
          GROUP BY d.machine_id
        )
 SELECT m.id,
    m.code,
    m.name,
    m.department,
    COALESCE(breakdowns.breakdown_count, (0)::bigint) AS breakdown_count,
    round(COALESCE(downtime.total_downtime_minutes, (0)::numeric), 2) AS total_downtime_minutes
   FROM ((machines m
     LEFT JOIN breakdowns ON ((breakdowns.machine_id = m.id)))
     LEFT JOIN downtime ON ((downtime.machine_id = m.id)))
  WHERE ((COALESCE(breakdowns.breakdown_count, (0)::bigint) > 0) OR (COALESCE(downtime.total_downtime_minutes, (0)::numeric) > (0)::numeric));
CREATE OR REPLACE VIEW public.v_dashboard_kpis WITH (security_invoker=true) AS
WITH bounds AS (
         SELECT now() AS now_utc,
            ((date_trunc('day'::text, (now() AT TIME ZONE 'Africa/Cairo'::text)) - make_interval(days => (((EXTRACT(dow FROM (now() AT TIME ZONE 'Africa/Cairo'::text)))::integer + 1) % 7))) AT TIME ZONE 'Africa/Cairo'::text) AS week_start,
            (date_trunc('month'::text, (now() AT TIME ZONE 'Africa/Cairo'::text)) AT TIME ZONE 'Africa/Cairo'::text) AS month_start,
            ((date_trunc('month'::text, (now() AT TIME ZONE 'Africa/Cairo'::text)) + '1 mon'::interval) AT TIME ZONE 'Africa/Cairo'::text) AS month_end
        )
 SELECT (count(*) FILTER (WHERE (w.status = ANY (ARRAY['open'::text, 'assigned'::text, 'inProgress'::text, 'pendingParts'::text]))))::integer AS open_count,
    (count(*) FILTER (WHERE ((w.status = ANY (ARRAY['open'::text, 'assigned'::text, 'inProgress'::text, 'pendingParts'::text])) AND (w.due_at IS NOT NULL) AND (w.due_at < b.now_utc))))::integer AS overdue_count,
    (count(*) FILTER (WHERE ((w.type = 'preventive'::text) AND (w.status <> 'verifiedClosed'::text) AND (w.due_at >= b.week_start) AND (w.due_at < (b.week_start + '7 days'::interval)))))::integer AS pm_this_week,
    (count(*) FILTER (WHERE ((w.completed_at IS NOT NULL) AND (w.completed_at >= b.month_start) AND (w.completed_at < b.month_end))))::integer AS completed_this_month,
    ( SELECT (count(*))::integer AS count
           FROM v_assets_in_downtime) AS assets_in_downtime
   FROM (bounds b
     LEFT JOIN work_orders w ON (true))
  GROUP BY b.now_utc, b.week_start, b.month_start, b.month_end;
CREATE OR REPLACE VIEW public.v_downtime_pareto WITH (security_invoker=true) AS
WITH per_log AS (
         SELECT m.department,
            COALESCE(NULLIF(d.category, ''::text), 'other'::text) AS category,
            d.started_at,
            d.ended_at,
            COALESCE(( SELECT sum(((entry.value #>> '{}'::text[]))::numeric) AS sum
                   FROM jsonb_each(
                        CASE
                            WHEN (jsonb_typeof(d.shift_minutes) = 'object'::text) THEN d.shift_minutes
                            ELSE '{}'::jsonb
                        END) entry(key, value)
                  WHERE (jsonb_typeof(entry.value) = 'number'::text)), (0)::numeric) AS recorded_shift_minutes
           FROM (downtime_logs d
             JOIN machines m ON ((m.id = d.machine_id)))
        )
 SELECT department,
    category,
    count(*) AS event_count,
    round(sum(
        CASE
            WHEN (recorded_shift_minutes > (0)::numeric) THEN recorded_shift_minutes
            ELSE GREATEST((EXTRACT(epoch FROM (COALESCE(ended_at, now()) - started_at)) / (60)::numeric), (0)::numeric)
        END), 2) AS total_minutes,
    round(avg(
        CASE
            WHEN (recorded_shift_minutes > (0)::numeric) THEN recorded_shift_minutes
            ELSE GREATEST((EXTRACT(epoch FROM (COALESCE(ended_at, now()) - started_at)) / (60)::numeric), (0)::numeric)
        END), 1) AS avg_minutes
   FROM per_log
  GROUP BY department, category;
CREATE OR REPLACE VIEW public.v_line_availability_daily WITH (security_invoker=true) AS
WITH dates AS (
         SELECT (generate_series(((CURRENT_DATE - 6))::timestamp with time zone, (CURRENT_DATE)::timestamp with time zone, '1 day'::interval))::date AS production_date
        ), departments AS (
         SELECT machines.department,
            count(*) AS machine_count
           FROM machines
          GROUP BY machines.department
        ), downtime_per_day AS (
         SELECT d.production_date,
            m.department,
            sum(
                CASE
                    WHEN (COALESCE(shift_minutes.recorded_minutes, (0)::numeric) > (0)::numeric) THEN shift_minutes.recorded_minutes
                    ELSE GREATEST((EXTRACT(epoch FROM (COALESCE(d.ended_at, now()) - d.started_at)) / (60)::numeric), (0)::numeric)
                END) AS downtime_minutes
           FROM ((downtime_logs d
             JOIN machines m ON ((m.id = d.machine_id)))
             CROSS JOIN LATERAL ( SELECT COALESCE(sum(((entry.value #>> '{}'::text[]))::numeric), (0)::numeric) AS recorded_minutes
                   FROM jsonb_each(
                        CASE
                            WHEN (jsonb_typeof(d.shift_minutes) = 'object'::text) THEN d.shift_minutes
                            ELSE '{}'::jsonb
                        END) entry(key, value)
                  WHERE (jsonb_typeof(entry.value) = 'number'::text)) shift_minutes)
          WHERE ((d.production_date >= (CURRENT_DATE - 6)) AND (d.production_date <= CURRENT_DATE))
          GROUP BY d.production_date, m.department
        )
 SELECT departments.department,
    dates.production_date,
    departments.machine_count,
    round(COALESCE(downtime_per_day.downtime_minutes, (0)::numeric), 2) AS downtime_minutes,
        CASE
            WHEN (departments.machine_count = 0) THEN (100)::numeric
            ELSE round(GREATEST((0)::numeric, LEAST((100)::numeric, (((((departments.machine_count * 1440))::numeric - COALESCE(downtime_per_day.downtime_minutes, (0)::numeric)) * 100.0) / ((departments.machine_count * 1440))::numeric))), 2)
        END AS availability_pct
   FROM ((dates
     CROSS JOIN departments)
     LEFT JOIN downtime_per_day ON (((downtime_per_day.production_date = dates.production_date) AND (downtime_per_day.department = departments.department))));
CREATE OR REPLACE VIEW public.v_machine_status_live WITH (security_invoker=true) AS
SELECT m.id,
    m.code,
    m.name,
    m.department,
    m.status,
    m.current_speed_mpm,
    m.total_meters_produced,
    active.id AS active_downtime_id,
    active.category AS active_downtime_category,
    active.reason AS active_downtime_reason,
    active.started_at AS active_downtime_started_at,
    (EXTRACT(epoch FROM (now() - active.started_at)) / (60)::numeric) AS active_downtime_minutes,
    m.sub_category
   FROM (machines m
     LEFT JOIN LATERAL ( SELECT d.id,
            d.category,
            d.reason,
            d.started_at
           FROM downtime_logs d
          WHERE ((d.machine_id = m.id) AND (d.ended_at IS NULL))
          ORDER BY d.started_at DESC, d.id DESC
         LIMIT 1) active ON (true));
CREATE OR REPLACE VIEW public.v_machine_stops WITH (security_invoker=true) AS
SELECT o.machine_id,
    'breakdown'::text AS kind,
    tstzrange(COALESCE(o.down_since, o.created_at), GREATEST(COALESCE(o.down_since, o.created_at),
        CASE
            WHEN (o.status = ANY (ARRAY['completed'::text, 'verified'::text, 'verifiedClosed'::text])) THEN COALESCE(o.completed_at, o.closed_at, o.updated_at)
            ELSE now()
        END)) AS span
   FROM work_orders o
  WHERE ((o.type = 'breakdown'::text) AND (o.partial_since IS NULL))
UNION ALL
 SELECT p.machine_id,
    'breakdown'::text AS kind,
    tstzrange(p.started_at, p.ended_at) AS span
   FROM work_order_past_stops p
UNION ALL
 SELECT l.machine_id,
        CASE
            WHEN (l.is_maintenance_requested OR (l.category = ANY (ARRAY['mechanicalBreakdown'::text, 'electricalBreakdown'::text, 'utilityFailure'::text]))) THEN 'breakdown'::text
            ELSE 'process'::text
        END AS kind,
    tstzrange(l.started_at, GREATEST(l.started_at, COALESCE(l.ended_at, now()))) AS span
   FROM downtime_logs l
UNION ALL
 SELECT s.machine_id,
    'internal'::text AS kind,
    tstzrange(s.started_at, s.ended_at) AS span
   FROM machine_internal_stops s;
CREATE OR REPLACE VIEW public.v_mttr_by_department WITH (security_invoker=true) AS
SELECT m.department,
    count(*) AS closed_count,
    round(avg((EXTRACT(epoch FROM (wo.completed_at - wo.started_at)) / (60)::numeric)), 2) AS mttr_minutes
   FROM (work_orders wo
     JOIN machines m ON ((m.id = wo.machine_id)))
  WHERE (wo.status = ANY (ARRAY['completed'::text, 'verified'::text, 'verifiedClosed'::text]))
  GROUP BY m.department;
CREATE OR REPLACE VIEW public.v_reliability_department_90d WITH (security_invoker=true) AS
WITH recent_breakdowns AS (
         SELECT w.id,
            m.department,
            COALESCE((w.downtime_minutes)::numeric, ( SELECT sum((EXTRACT(epoch FROM (COALESCE(dl.ended_at, now()) - dl.started_at)) / 60.0)) AS sum
                   FROM downtime_logs dl
                  WHERE (dl.work_order_id = w.id)), (0)::numeric) AS effective_downtime_min,
                CASE
                    WHEN ((w.started_at IS NOT NULL) AND (w.completed_at IS NOT NULL) AND (w.completed_at >= w.started_at)) THEN (EXTRACT(epoch FROM (w.completed_at - w.started_at)) / 60.0)
                    ELSE NULL::numeric
                END AS repair_min
           FROM (work_orders w
             JOIN machines m ON ((m.id = w.machine_id)))
          WHERE ((w.type = 'breakdown'::text) AND (w.created_at >= (now() - '90 days'::interval)))
        ), dept_machines AS (
         SELECT machines.department,
            (count(*))::integer AS machine_count
           FROM machines
          GROUP BY machines.department
        ), dept_stats AS (
         SELECT recent_breakdowns.department,
            (count(*))::integer AS failures,
            round(COALESCE(sum(recent_breakdowns.effective_downtime_min), (0)::numeric), 1) AS downtime_minutes,
            round(avg(recent_breakdowns.repair_min), 1) AS mttr_minutes
           FROM recent_breakdowns
          GROUP BY recent_breakdowns.department
        )
 SELECT dm.department,
    dm.machine_count,
    COALESCE(ds.failures, 0) AS failures,
    COALESCE(ds.downtime_minutes, (0)::numeric) AS downtime_minutes,
        CASE
            WHEN (COALESCE(ds.failures, 0) > 0) THEN round((((((dm.machine_count)::numeric * 90.0) * 24.0) - (COALESCE(ds.downtime_minutes, (0)::numeric) / 60.0)) / (ds.failures)::numeric), 1)
            ELSE NULL::numeric
        END AS mtbf_hours,
    ds.mttr_minutes
   FROM (dept_machines dm
     LEFT JOIN dept_stats ds ON ((ds.department = dm.department)));
CREATE OR REPLACE VIEW public.v_reliability_machine_90d WITH (security_invoker=true) AS
WITH recent_breakdowns AS (
         SELECT w.id,
            w.machine_id,
            COALESCE((w.downtime_minutes)::numeric, ( SELECT sum((EXTRACT(epoch FROM (COALESCE(dl.ended_at, now()) - dl.started_at)) / 60.0)) AS sum
                   FROM downtime_logs dl
                  WHERE (dl.work_order_id = w.id)), (0)::numeric) AS effective_downtime_min,
                CASE
                    WHEN ((w.started_at IS NOT NULL) AND (w.completed_at IS NOT NULL) AND (w.completed_at >= w.started_at)) THEN (EXTRACT(epoch FROM (w.completed_at - w.started_at)) / 60.0)
                    ELSE NULL::numeric
                END AS repair_min
           FROM work_orders w
          WHERE ((w.type = 'breakdown'::text) AND (w.created_at >= (now() - '90 days'::interval)))
        ), per_machine AS (
         SELECT m.id AS machine_id,
            m.code,
            m.name,
            m.department,
            (count(rb.id))::integer AS failures,
            round(COALESCE(sum(rb.effective_downtime_min), (0)::numeric), 1) AS downtime_minutes,
            round(avg(rb.repair_min), 1) AS mttr_minutes
           FROM (machines m
             LEFT JOIN recent_breakdowns rb ON ((rb.machine_id = m.id)))
          GROUP BY m.id, m.code, m.name, m.department
        )
 SELECT machine_id,
    code,
    name,
    department,
    failures,
    downtime_minutes,
        CASE
            WHEN (failures > 0) THEN round((((90.0 * 24.0) - (downtime_minutes / 60.0)) / (failures)::numeric), 1)
            ELSE NULL::numeric
        END AS mtbf_hours,
    mttr_minutes
   FROM per_machine pm;
CREATE OR REPLACE VIEW public.v_repeat_failures WITH (security_invoker=true) AS
SELECT m.id AS machine_id,
    m.code,
    m.name,
    m.department,
    w.failure_code,
    COALESCE(fc.name_ar, w.failure_code) AS failure_name_ar,
    (count(*))::integer AS occurrences,
    max(w.created_at) AS last_at
   FROM ((work_orders w
     JOIN machines m ON ((m.id = w.machine_id)))
     LEFT JOIN failure_codes fc ON ((fc.code = w.failure_code)))
  WHERE ((w.failure_code IS NOT NULL) AND (w.created_at >= (now() - '30 days'::interval)))
  GROUP BY m.id, m.code, m.name, m.department, w.failure_code, fc.name_ar
 HAVING (count(*) >= 3)
  ORDER BY (count(*)) DESC, (max(w.created_at)) DESC;
CREATE OR REPLACE VIEW public.v_shift_downtime_split WITH (security_invoker=true) AS
WITH per_log AS (
         SELECT d.production_date,
            m.department,
            d.started_at,
            d.ended_at,
                CASE
                    WHEN (jsonb_typeof((d.shift_minutes -> 'shift1_Morning'::text)) = 'number'::text) THEN ((d.shift_minutes ->> 'shift1_Morning'::text))::numeric
                    ELSE (0)::numeric
                END AS shift1_minutes,
                CASE
                    WHEN (jsonb_typeof((d.shift_minutes -> 'shift2_Evening'::text)) = 'number'::text) THEN ((d.shift_minutes ->> 'shift2_Evening'::text))::numeric
                    ELSE (0)::numeric
                END AS shift2_minutes,
                CASE
                    WHEN (jsonb_typeof((d.shift_minutes -> 'shift3_Night'::text)) = 'number'::text) THEN ((d.shift_minutes ->> 'shift3_Night'::text))::numeric
                    ELSE (0)::numeric
                END AS shift3_minutes
           FROM (downtime_logs d
             JOIN machines m ON ((m.id = d.machine_id)))
        ), resolved AS (
         SELECT per_log.production_date,
            per_log.department,
                CASE
                    WHEN (((per_log.shift1_minutes + per_log.shift2_minutes) + per_log.shift3_minutes) > (0)::numeric) THEN per_log.shift1_minutes
                    WHEN ((((EXTRACT(hour FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text)) * (60)::numeric) + EXTRACT(minute FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text))) >= (450)::numeric) AND (((EXTRACT(hour FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text)) * (60)::numeric) + EXTRACT(minute FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text))) < (930)::numeric)) THEN GREATEST((EXTRACT(epoch FROM (COALESCE(per_log.ended_at, now()) - per_log.started_at)) / (60)::numeric), (0)::numeric)
                    ELSE (0)::numeric
                END AS shift1_morning_minutes,
                CASE
                    WHEN (((per_log.shift1_minutes + per_log.shift2_minutes) + per_log.shift3_minutes) > (0)::numeric) THEN per_log.shift2_minutes
                    WHEN ((((EXTRACT(hour FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text)) * (60)::numeric) + EXTRACT(minute FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text))) >= (930)::numeric) AND (((EXTRACT(hour FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text)) * (60)::numeric) + EXTRACT(minute FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text))) < (1380)::numeric)) THEN GREATEST((EXTRACT(epoch FROM (COALESCE(per_log.ended_at, now()) - per_log.started_at)) / (60)::numeric), (0)::numeric)
                    ELSE (0)::numeric
                END AS shift2_evening_minutes,
                CASE
                    WHEN (((per_log.shift1_minutes + per_log.shift2_minutes) + per_log.shift3_minutes) > (0)::numeric) THEN per_log.shift3_minutes
                    WHEN ((((EXTRACT(hour FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text)) * (60)::numeric) + EXTRACT(minute FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text))) < (450)::numeric) OR (((EXTRACT(hour FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text)) * (60)::numeric) + EXTRACT(minute FROM (per_log.started_at AT TIME ZONE 'Africa/Cairo'::text))) >= (1380)::numeric)) THEN GREATEST((EXTRACT(epoch FROM (COALESCE(per_log.ended_at, now()) - per_log.started_at)) / (60)::numeric), (0)::numeric)
                    ELSE (0)::numeric
                END AS shift3_night_minutes
           FROM per_log
        )
 SELECT production_date,
    department,
    round(sum(shift1_morning_minutes), 2) AS shift1_morning_minutes,
    round(sum(shift2_evening_minutes), 2) AS shift2_evening_minutes,
    round(sum(shift3_night_minutes), 2) AS shift3_night_minutes
   FROM resolved
  GROUP BY production_date, department;
CREATE OR REPLACE VIEW public.v_work_order_engagement WITH (security_invoker=true) AS
SELECT wo.id AS work_order_id,
    COALESCE(att.photo_count, 0) AS photo_count,
    COALESCE(cmt.comment_count, 0) AS comment_count
   FROM ((work_orders wo
     LEFT JOIN ( SELECT work_order_attachments.work_order_id,
            (count(*))::integer AS photo_count
           FROM work_order_attachments
          WHERE (work_order_attachments.kind = 'photo'::text)
          GROUP BY work_order_attachments.work_order_id) att ON ((att.work_order_id = wo.id)))
     LEFT JOIN ( SELECT work_order_comments.work_order_id,
            (count(*))::integer AS comment_count
           FROM work_order_comments
          GROUP BY work_order_comments.work_order_id) cmt ON ((cmt.work_order_id = wo.id)));
CREATE OR REPLACE VIEW public.v_work_order_funnel WITH (security_invoker=true) AS
SELECT status,
    count(*) AS count
   FROM work_orders
  GROUP BY status;
-- Only the builder used these.
DROP FUNCTION IF EXISTS private.assert_admin() CASCADE;
DROP FUNCTION IF EXISTS private.assert_flow_readable(jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_events(text) CASCADE;
DROP FUNCTION IF EXISTS private.flow_fields(text) CASCADE;
DROP FUNCTION IF EXISTS private.flow_plain(jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_problems(text,boolean,jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_publish_rules() CASCADE;
DROP FUNCTION IF EXISTS private.flow_readable(jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_rehearse(jsonb,jsonb,jsonb) CASCADE;
DROP FUNCTION IF EXISTS private.flow_row(public.flows) CASCADE;
DROP FUNCTION IF EXISTS private.flow_who_problem(jsonb,text) CASCADE;
DROP FUNCTION IF EXISTS private.guard_flow_role() CASCADE;
DROP FUNCTION IF EXISTS private.sees_trial() CASCADE;
DROP FUNCTION IF EXISTS private.the_flow(uuid) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow(uuid) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_confirm(uuid,integer) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_create(text,text,text,jsonb) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_delete(uuid) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_rehearse(jsonb,jsonb,jsonb) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_restore(uuid,integer) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_run(uuid) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_runs(uuid,boolean) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_save(uuid,text,text,jsonb,timestamp with time zone) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_switch(uuid,boolean) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_trial(uuid,timestamp with time zone) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_trial_clear() CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_trial_setup(text,uuid[]) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flow_trial_stop(uuid) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_flows() CASCADE;

RESET check_function_bodies;
-- So that the next update puts it in again.
DO $$ BEGIN IF to_regclass('factory_meta.schema_migrations') IS NOT NULL THEN DELETE FROM factory_meta.schema_migrations WHERE version = '20270103000002'; END IF; END $$;
NOTIFY pgrst, 'reload schema';
