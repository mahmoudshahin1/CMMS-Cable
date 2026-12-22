-- Undoes 20261224000003_preventive_plans.sql. The dates, running-hour rules and parts of every preventive plan are lost. Plans go back to being
-- started by hand; orders already made stay.
-- Run it in one transaction: psql -1 -f <this file>

SET LOCAL check_function_bodies = off;

DROP TRIGGER IF EXISTS trg_pm_order_done ON public.work_orders;
ALTER TABLE public.pm_templates DROP CONSTRAINT IF EXISTS pm_templates_created_by_fkey;
ALTER TABLE public.pm_templates DROP CONSTRAINT IF EXISTS pm_templates_every_count_check;
ALTER TABLE public.pm_templates DROP CONSTRAINT IF EXISTS pm_templates_every_unit_check;
ALTER TABLE public.pm_templates DROP CONSTRAINT IF EXISTS pm_templates_lead_days_check;
ALTER TABLE public.pm_templates DROP CONSTRAINT IF EXISTS pm_templates_minutes_check;
ALTER TABLE public.pm_templates DROP CONSTRAINT IF EXISTS pm_templates_priority_check;
ALTER TABLE public.pm_templates DROP CONSTRAINT IF EXISTS pm_templates_run_hours_check;
ALTER TABLE public.pm_templates DROP CONSTRAINT IF EXISTS pm_templates_technician_id_fkey;
DROP TABLE IF EXISTS public.pm_plan_parts CASCADE;
DROP TABLE IF EXISTS public.pm_schedule CASCADE;
DROP INDEX IF EXISTS public.idx_wo_events_source_order;

CREATE OR REPLACE FUNCTION private.every_five_minutes()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ BEGIN
  PERFORM private.auto_close_orders();
  PERFORM private.queue_daily_reports();
END $function$;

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
$function$;

CREATE OR REPLACE FUNCTION public.rpc_complete_work_order(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_root_cause text, p_actions_taken text, p_repair_steps jsonb DEFAULT '[]'::jsonb, p_repair_voice_url text DEFAULT NULL::text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now(), p_failure_code text DEFAULT NULL::text, p_downtime_minutes integer DEFAULT NULL::integer, p_failure_categories text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_completed_at TIMESTAMPTZ;
  v_steps JSONB := COALESCE(p_repair_steps, '[]'::jsonb);
  v_voice_url TEXT := NULLIF(TRIM(COALESCE(p_repair_voice_url, '')), '');
  v_failure_code TEXT := NULLIF(TRIM(COALESCE(p_failure_code, '')), '');
  v_fc_category TEXT;
  v_effective_cats TEXT[];
  v_downtime INT;
  v_root_cause TEXT := NULLIF(TRIM(COALESCE(p_root_cause, '')), '');
  v_missing_required INT := 0;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_execute') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance staff can complete repair' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;

  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.status NOT IN ('inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot complete repair from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  -- root_cause is required for breakdown/corrective; optional for preventive/inspection
  IF v_current_wo.type NOT IN ('preventive', 'inspection') AND v_root_cause IS NULL AND private.flow_flag('require_root_cause') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: root_cause_required' USING errcode = 'P0001';
  END IF;

  IF NULLIF(TRIM(COALESCE(p_actions_taken, '')), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: actions_taken_required' USING errcode = 'P0001';
  END IF;

  -- PM checklist required items check
  IF v_current_wo.pm_template_id IS NOT NULL THEN
    SELECT COUNT(*) INTO v_missing_required
    FROM public.pm_template_items i
    WHERE i.template_id = v_current_wo.pm_template_id
      AND i.is_required = TRUE
      AND NOT EXISTS (
        SELECT 1 FROM public.pm_readings r
        WHERE r.work_order_id = p_wo_id AND r.item_id = i.id
      );

    IF v_missing_required > 0 THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: pm_checklist_incomplete (% required items missing)', v_missing_required
        USING errcode = 'P0001';
    END IF;
  END IF;

  IF p_failure_categories IS NOT NULL THEN
    SELECT COALESCE(array_agg(DISTINCT lower(trim(c))), '{}'::text[])
    INTO v_effective_cats
    FROM unnest(p_failure_categories) AS c
    WHERE nullif(trim(c), '') IS NOT NULL;

    IF NOT private.are_valid_failure_categories(v_effective_cats) THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_category' USING errcode = 'P0001';
    END IF;
  ELSE
    v_effective_cats := COALESCE(v_current_wo.failure_categories, '{}'::text[]);
  END IF;

  IF v_current_wo.type IN ('breakdown', 'corrective') AND v_failure_code IS NULL AND private.flow_flag('require_failure_code') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: failure_code_required' USING errcode = 'P0001';
  END IF;

  IF v_failure_code IS NOT NULL THEN
    SELECT category INTO v_fc_category
    FROM public.failure_codes
    WHERE code = v_failure_code;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_code (%)' , v_failure_code USING errcode = 'P0001';
    END IF;

    IF coalesce(array_length(v_effective_cats, 1), 0) = 0 THEN
      v_effective_cats := ARRAY[v_fc_category];
    ELSIF NOT (v_fc_category = ANY(v_effective_cats)) THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: failure_code_category_mismatch' USING errcode = 'P0001';
    END IF;
  END IF;

  v_completed_at := COALESCE(v_current_wo.completed_at, v_server_time);

  IF p_downtime_minutes IS NOT NULL THEN
    IF p_downtime_minutes < 0 THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_downtime' USING errcode = 'P0001';
    END IF;
    v_downtime := p_downtime_minutes;
  ELSE
    v_downtime := GREATEST(0, ROUND(EXTRACT(EPOCH FROM (v_completed_at - v_current_wo.created_at)) / 60.0)::INT);
  END IF;

  UPDATE public.work_orders
  SET status = 'completed',
      root_cause = v_root_cause,
      actions_taken = TRIM(p_actions_taken),
      repair_steps = v_steps,
      repair_voice_url = COALESCE(v_voice_url, repair_voice_url),
      failure_code = v_failure_code,
      failure_categories = v_effective_cats,
      downtime_minutes = v_downtime,
      completed_at = v_completed_at,
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPAIR_COMPLETED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'completed',
    jsonb_build_object(
      'root_cause', v_root_cause,
      'actions_taken', TRIM(p_actions_taken),
      'repair_steps', v_steps,
      'repair_voice_url', v_voice_url,
      'failure_code', v_failure_code,
      'failure_categories', v_effective_cats,
      'downtime_minutes', v_downtime
    ),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'COMPLETE_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_generate_due_pm()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role      TEXT;
  v_now       TIMESTAMPTZ := NOW();
  v_tpl       RECORD;
  v_machine   RECORD;
  v_due_at    TIMESTAMPTZ;
  v_new_wo_id UUID;
  v_created   INT := 0;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;
  IF UPPER(COALESCE(v_role, '')) NOT IN ('ADMIN', 'MAINTENANCE_SUPERVISOR', 'SUPERVISOR', 'PLANT_MANAGER') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance Supervisors or Admins can generate due PM work orders'
      USING errcode = '42501';
  END IF;

  FOR v_tpl IN
    SELECT *
    FROM public.pm_templates
    WHERE is_active = TRUE
      AND COALESCE(last_generated_at, '-infinity'::timestamptz) + make_interval(days => frequency_days)
          <= v_now + INTERVAL '7 days'
    FOR UPDATE
  LOOP
    v_due_at := COALESCE(v_tpl.last_generated_at, v_now) + make_interval(days => v_tpl.frequency_days);

    FOR v_machine IN
      SELECT id, department
      FROM public.machines
      WHERE (v_tpl.machine_id IS NOT NULL AND id = v_tpl.machine_id)
         OR (v_tpl.machine_id IS NULL AND department = v_tpl.department)
      ORDER BY id
    LOOP
      -- Skip if an open PM WO for this machine + template already exists in the current window
      IF EXISTS (
        SELECT 1 FROM public.work_orders w
        WHERE w.machine_id = v_machine.id
          AND w.pm_template_id = v_tpl.id
          AND w.status IN ('open', 'assigned', 'inProgress', 'pendingParts')
          AND w.due_at >= v_due_at - INTERVAL '1 day'
      ) THEN
        CONTINUE;
      END IF;

      v_new_wo_id := gen_random_uuid();

      INSERT INTO public.work_orders (
        id,
        machine_id,
        title,
        description,
        priority,
        type,
        status,
        reported_by,
        pm_template_id,
        due_at,
        created_at,
        updated_at
      ) VALUES (
        v_new_wo_id,
        v_machine.id,
        v_tpl.name_ar,
        v_tpl.name_en,
        'medium',
        'preventive',
        'open',
        v_caller_id,
        v_tpl.id,
        v_due_at,
        v_now,
        v_now
      );

      INSERT INTO public.work_order_events (
        id, work_order_id, command_id, event_type, actor_id,
        occurred_at, received_at, old_status, new_status, payload
      ) VALUES (
        gen_random_uuid(),
        v_new_wo_id,
        NULL,
        'WORK_ORDER_CREATED',
        v_caller_id,
        v_now,
        v_now,
        NULL,
        'open',
        jsonb_build_object(
          'source', 'rpc_generate_due_pm',
          'pm_template_id', v_tpl.id,
          'due_at', v_due_at
        )
      );

      v_created := v_created + 1;
    END LOOP;

    UPDATE public.pm_templates
    SET last_generated_at = GREATEST(v_now, v_due_at)
    WHERE id = v_tpl.id;
  END LOOP;

  RETURN v_created;
END;
$function$;

DROP FUNCTION IF EXISTS private.assert_planner() CASCADE;
DROP FUNCTION IF EXISTS private.machine_run_hours(text, timestamp with time zone) CASCADE;
DROP FUNCTION IF EXISTS private.pm_machines(pm_templates) CASCADE;
DROP FUNCTION IF EXISTS private.pm_make_order(pm_templates, text, date, uuid, text) CASCADE;
DROP FUNCTION IF EXISTS private.pm_open_order(uuid, text) CASCADE;
DROP FUNCTION IF EXISTS private.pm_order_done() CASCADE;
DROP FUNCTION IF EXISTS private.pm_run(uuid) CASCADE;
DROP FUNCTION IF EXISTS private.pm_step(pm_templates) CASCADE;
DROP FUNCTION IF EXISTS private.pm_sync(pm_templates) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_pm_board() CASCADE;
DROP FUNCTION IF EXISTS public.rpc_pm_move(uuid, text, date, text) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_pm_order_now(uuid, text) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_pm_save_plan(jsonb) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_pm_set_plan(uuid, boolean, boolean) CASCADE;
ALTER TABLE public.pm_template_items DROP COLUMN IF EXISTS archived_at;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS archived_at;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS created_by;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS every_count;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS every_unit;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS follow_up;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS from_completion;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS instructions;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS lead_days;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS machine_ids;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS minutes;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS needs_stop;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS priority;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS run_hours;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS starts_on;
ALTER TABLE public.pm_templates DROP COLUMN IF EXISTS technician_id;
GRANT DELETE, INSERT, UPDATE ON TABLE public.pm_template_items TO authenticated;
GRANT DELETE, INSERT, UPDATE ON TABLE public.pm_templates TO authenticated;
