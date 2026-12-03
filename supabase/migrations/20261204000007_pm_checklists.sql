-- ==============================================================================
-- 20261204000007_pm_checklists.sql
-- Phase 7 (Task 7.1): Preventive-maintenance templates, checklist items with
-- numeric limits, readings, rpc_record_pm_reading, rpc_generate_due_pm,
-- updated rpc_complete_work_order (optional root_cause for preventive/inspection
-- + required PM checklist enforcement), and seeded 9-item drawing PM template.
-- ==============================================================================

-- 1. Tables
CREATE TABLE IF NOT EXISTS public.pm_templates (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name_ar           TEXT NOT NULL CHECK (length(trim(name_ar)) > 0),
  name_en           TEXT NOT NULL CHECK (length(trim(name_en)) > 0),
  department        TEXT NULL,
  machine_id        TEXT NULL REFERENCES public.machines(id) ON DELETE CASCADE,
  frequency_days    INT NOT NULL CHECK (frequency_days > 0),
  is_active         BOOLEAN NOT NULL DEFAULT TRUE,
  last_generated_at TIMESTAMPTZ NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT pm_templates_target_check CHECK (department IS NOT NULL OR machine_id IS NOT NULL)
);

CREATE TABLE IF NOT EXISTS public.pm_template_items (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  template_id UUID NOT NULL REFERENCES public.pm_templates(id) ON DELETE CASCADE,
  position    INT NOT NULL DEFAULT 0,
  label_ar    TEXT NOT NULL CHECK (length(trim(label_ar)) > 0),
  label_en    TEXT NOT NULL CHECK (length(trim(label_en)) > 0),
  item_type   TEXT NOT NULL CHECK (item_type IN ('numeric', 'pass_fail')),
  unit        TEXT NULL,
  min_value   NUMERIC NULL,
  max_value   NUMERIC NULL,
  is_required BOOLEAN NOT NULL DEFAULT TRUE,
  CONSTRAINT pm_template_items_numeric_bounds CHECK (
    item_type <> 'numeric'
    OR (min_value IS NOT NULL AND max_value IS NOT NULL AND min_value <= max_value)
  )
);

CREATE INDEX IF NOT EXISTS idx_pm_template_items_template_pos
  ON public.pm_template_items (template_id, position);

ALTER TABLE public.work_orders
  ADD COLUMN IF NOT EXISTS pm_template_id UUID NULL REFERENCES public.pm_templates(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_work_orders_pm_template
  ON public.work_orders (pm_template_id)
  WHERE pm_template_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.pm_readings (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  work_order_id UUID NOT NULL REFERENCES public.work_orders(id) ON DELETE CASCADE,
  item_id       UUID NOT NULL REFERENCES public.pm_template_items(id) ON DELETE RESTRICT,
  numeric_value NUMERIC NULL,
  pass          BOOLEAN NULL,
  comment       TEXT NULL,
  is_exception  BOOLEAN NOT NULL DEFAULT FALSE,
  recorded_by   UUID NOT NULL DEFAULT auth.uid(),
  recorded_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT pm_readings_wo_item_unique UNIQUE (work_order_id, item_id)
);

CREATE INDEX IF NOT EXISTS idx_pm_readings_wo
  ON public.pm_readings (work_order_id);

-- 2. RLS
ALTER TABLE public.pm_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pm_template_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pm_readings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS pm_templates_select ON public.pm_templates;
CREATE POLICY pm_templates_select ON public.pm_templates
  FOR SELECT TO authenticated
  USING (TRUE);

DROP POLICY IF EXISTS pm_templates_write ON public.pm_templates;
CREATE POLICY pm_templates_write ON public.pm_templates
  FOR ALL TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.user_profiles up
      WHERE up.id = auth.uid()
        AND UPPER(up.role) IN ('ADMIN', 'MAINTENANCE_SUPERVISOR', 'SUPERVISOR', 'PLANT_MANAGER')
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.user_profiles up
      WHERE up.id = auth.uid()
        AND UPPER(up.role) IN ('ADMIN', 'MAINTENANCE_SUPERVISOR', 'SUPERVISOR', 'PLANT_MANAGER')
    )
  );

DROP POLICY IF EXISTS pm_template_items_select ON public.pm_template_items;
CREATE POLICY pm_template_items_select ON public.pm_template_items
  FOR SELECT TO authenticated
  USING (TRUE);

DROP POLICY IF EXISTS pm_template_items_write ON public.pm_template_items;
CREATE POLICY pm_template_items_write ON public.pm_template_items
  FOR ALL TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.user_profiles up
      WHERE up.id = auth.uid()
        AND UPPER(up.role) IN ('ADMIN', 'MAINTENANCE_SUPERVISOR', 'SUPERVISOR', 'PLANT_MANAGER')
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.user_profiles up
      WHERE up.id = auth.uid()
        AND UPPER(up.role) IN ('ADMIN', 'MAINTENANCE_SUPERVISOR', 'SUPERVISOR', 'PLANT_MANAGER')
    )
  );

DROP POLICY IF EXISTS pm_readings_select ON public.pm_readings;
CREATE POLICY pm_readings_select ON public.pm_readings
  FOR SELECT TO authenticated
  USING (private.can_view_work_order(work_order_id));

-- 3. Realtime publication
DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.pm_templates;
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.pm_template_items;
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.pm_readings;
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- 4. rpc_record_pm_reading
CREATE OR REPLACE FUNCTION public.rpc_record_pm_reading(
  p_command_id    UUID,
  p_wo_id         UUID,
  p_item_id       UUID,
  p_numeric_value NUMERIC DEFAULT NULL,
  p_pass          BOOLEAN DEFAULT NULL,
  p_comment       TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id    UUID := auth.uid();
  v_existing_cmd JSONB;
  v_wo           RECORD;
  v_item         RECORD;
  v_is_exception BOOLEAN := FALSE;
  v_comment      TEXT := NULLIF(TRIM(COALESCE(p_comment, '')), '');
  v_now          TIMESTAMPTZ := NOW();
  v_result       JSONB;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  SELECT * INTO v_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF v_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: Only the assigned technician can record PM readings' USING errcode = '42501';
  END IF;

  IF v_wo.status <> 'inProgress' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Work order must be inProgress (current: %)', v_wo.status USING errcode = 'P0001';
  END IF;

  IF v_wo.pm_template_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: work_order_has_no_pm_template' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_item
  FROM public.pm_template_items
  WHERE id = p_item_id AND template_id = v_wo.pm_template_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: PM item % does not belong to work order template', p_item_id USING errcode = 'P0002';
  END IF;

  IF v_item.item_type = 'numeric' THEN
    IF p_numeric_value IS NULL THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: numeric_value_required' USING errcode = 'P0001';
    END IF;
    -- Inclusive bounds [min_value, max_value] are NOT exceptions
    v_is_exception := (p_numeric_value < v_item.min_value OR p_numeric_value > v_item.max_value);
  ELSE
    IF p_pass IS NULL THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: pass_required' USING errcode = 'P0001';
    END IF;
    v_is_exception := (p_pass = FALSE);
  END IF;

  IF v_is_exception AND v_comment IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: comment_required_for_exception' USING errcode = 'P0001';
  END IF;

  INSERT INTO public.pm_readings (
    work_order_id, item_id, numeric_value, pass, comment, is_exception, recorded_by, recorded_at
  ) VALUES (
    p_wo_id,
    p_item_id,
    CASE WHEN v_item.item_type = 'numeric' THEN p_numeric_value ELSE NULL END,
    CASE WHEN v_item.item_type = 'pass_fail' THEN p_pass ELSE NULL END,
    v_comment,
    v_is_exception,
    v_caller_id,
    v_now
  )
  ON CONFLICT (work_order_id, item_id) DO UPDATE SET
    numeric_value = EXCLUDED.numeric_value,
    pass          = EXCLUDED.pass,
    comment       = EXCLUDED.comment,
    is_exception  = EXCLUDED.is_exception,
    recorded_by   = EXCLUDED.recorded_by,
    recorded_at   = EXCLUDED.recorded_at
  RETURNING to_jsonb(pm_readings.*) INTO v_result;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'RECORD_PM_READING', v_caller_id, v_now, v_now, v_result
  );

  RETURN v_result;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_record_pm_reading(
  UUID, UUID, UUID, NUMERIC, BOOLEAN, TEXT
) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.rpc_record_pm_reading(
  UUID, UUID, UUID, NUMERIC, BOOLEAN, TEXT
) TO authenticated;

-- 5. Update rpc_complete_work_order:
--    (a) root_cause optional for preventive/inspection (still required for breakdown/corrective)
--    (b) enforce required PM checklist items when pm_template_id IS NOT NULL
CREATE OR REPLACE FUNCTION public.rpc_complete_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_expected_version INT,
  p_root_cause TEXT,
  p_actions_taken TEXT,
  p_repair_steps JSONB DEFAULT '[]'::jsonb,
  p_repair_voice_url TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW(),
  p_failure_code TEXT DEFAULT NULL,
  p_downtime_minutes INT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id        UUID := auth.uid();
  v_role             TEXT;
  v_existing_cmd     JSONB;
  v_current_wo       RECORD;
  v_result           JSONB;
  v_server_time      TIMESTAMPTZ := NOW();
  v_steps            JSONB := COALESCE(p_repair_steps, '[]'::jsonb);
  v_voice_url        TEXT := NULLIF(TRIM(COALESCE(p_repair_voice_url, '')), '');
  v_failure_code     TEXT := NULLIF(TRIM(COALESCE(p_failure_code, '')), '');
  v_root_cause       TEXT := NULLIF(TRIM(COALESCE(p_root_cause, '')), '');
  v_missing_required INT := 0;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  IF v_role NOT IN ('TECHNICIAN', 'technician', 'MAINTENANCE_TECH', 'maintenance_tech') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance Technicians can complete repair' USING errcode = '42501';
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
  IF v_current_wo.type NOT IN ('preventive', 'inspection') AND v_root_cause IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: root_cause_required' USING errcode = 'P0001';
  END IF;

  IF NULLIF(TRIM(COALESCE(p_actions_taken, '')), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: actions_taken_required' USING errcode = 'P0001';
  END IF;

  IF v_current_wo.type IN ('breakdown', 'corrective') THEN
    IF v_failure_code IS NULL THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: failure_code_required' USING errcode = 'P0001';
    END IF;
    IF p_downtime_minutes IS NULL OR p_downtime_minutes < 0 THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: downtime_required' USING errcode = 'P0001';
    END IF;
  END IF;

  IF v_failure_code IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.failure_codes WHERE code = v_failure_code
  ) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_code (%)', v_failure_code USING errcode = 'P0001';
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

  UPDATE public.work_orders
  SET status = 'completed',
      root_cause = v_root_cause,
      actions_taken = TRIM(p_actions_taken),
      repair_steps = v_steps,
      repair_voice_url = COALESCE(v_voice_url, repair_voice_url),
      failure_code = v_failure_code,
      downtime_minutes = p_downtime_minutes,
      completed_at = COALESCE(completed_at, v_server_time),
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
      'downtime_minutes', p_downtime_minutes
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
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_complete_work_order(
  UUID, UUID, INT, TEXT, TEXT, JSONB, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT, INT
) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.rpc_complete_work_order(
  UUID, UUID, INT, TEXT, TEXT, JSONB, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT, INT
) TO authenticated;

-- 6. rpc_generate_due_pm
CREATE OR REPLACE FUNCTION public.rpc_generate_due_pm()
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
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
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_generate_due_pm() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_generate_due_pm() TO authenticated;

-- 7. Seed 9-item template for drawing machines (idempotent)
INSERT INTO public.pm_templates (
  id, name_ar, name_en, department, machine_id, frequency_days, is_active
) VALUES (
  'b7000000-0000-4000-8000-000000000001',
  'فحص أسبوعي — ماكينات السحب',
  'Weekly Inspection — Drawing Machines',
  'drawing',
  NULL,
  7,
  TRUE
) ON CONFLICT (id) DO NOTHING;

INSERT INTO public.pm_template_items (
  id, template_id, position, label_ar, label_en, item_type, unit, min_value, max_value, is_required
) VALUES
  ('b7000000-0000-4000-8000-000000000101', 'b7000000-0000-4000-8000-000000000001', 1, 'حرارة الموتور',        'Motor temperature',  'numeric',   '°C',    20, 50, TRUE),
  ('b7000000-0000-4000-8000-000000000102', 'b7000000-0000-4000-8000-000000000001', 2, 'ضغط الزيت',            'Oil pressure',       'numeric',   'bar',    2,  6, TRUE),
  ('b7000000-0000-4000-8000-000000000103', 'b7000000-0000-4000-8000-000000000001', 3, 'تدفق مياه التبريد',    'Cooling water flow', 'numeric',   'L/min', 10, 30, TRUE),
  ('b7000000-0000-4000-8000-000000000104', 'b7000000-0000-4000-8000-000000000001', 4, 'تيار الموتور',         'Motor current',      'numeric',   'A',      5, 40, TRUE),
  ('b7000000-0000-4000-8000-000000000105', 'b7000000-0000-4000-8000-000000000001', 5, 'حالة السيور',          'Belt condition',     'pass_fail', NULL,   NULL, NULL, TRUE),
  ('b7000000-0000-4000-8000-000000000106', 'b7000000-0000-4000-8000-000000000001', 6, 'نظافة الماكينة',       'Machine cleanliness','pass_fail', NULL,   NULL, NULL, TRUE),
  ('b7000000-0000-4000-8000-000000000107', 'b7000000-0000-4000-8000-000000000001', 7, 'صوت غير طبيعي',        'Abnormal noise',     'pass_fail', NULL,   NULL, NULL, TRUE),
  ('b7000000-0000-4000-8000-000000000108', 'b7000000-0000-4000-8000-000000000001', 8, 'الحساسات تعمل',        'Sensors operational','pass_fail', NULL,   NULL, NULL, TRUE),
  ('b7000000-0000-4000-8000-000000000109', 'b7000000-0000-4000-8000-000000000001', 9, 'مستوى زيت الجيربوكس',  'Gearbox oil level',  'pass_fail', NULL,   NULL, NULL, TRUE)
ON CONFLICT (id) DO NOTHING;
