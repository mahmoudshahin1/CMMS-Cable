-- ==============================================================================
-- 20261214000004_breakdown_three_types.sql
-- Adds work_orders.breakdown_type with exact 3 options:
--   'mechanical' | 'electrical' | 'mechanical_electrical'
-- Updates rpc_create_work_order to accept p_breakdown_type (and derive
-- failure_categories / breakdown_type bidirectionally for full parity).
-- ==============================================================================

ALTER TABLE public.work_orders
  ADD COLUMN IF NOT EXISTS breakdown_type TEXT;

ALTER TABLE public.work_orders
  DROP CONSTRAINT IF EXISTS work_orders_breakdown_type_check;

ALTER TABLE public.work_orders
  ADD CONSTRAINT work_orders_breakdown_type_check
  CHECK (breakdown_type IS NULL OR breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical'));

-- Backfill existing breakdown work orders cleanly
UPDATE public.work_orders
SET breakdown_type = CASE
  WHEN 'mechanical' = ANY(failure_categories) AND 'electrical' = ANY(failure_categories) THEN 'mechanical_electrical'
  WHEN 'electrical' = ANY(failure_categories) THEN 'electrical'
  WHEN 'mechanical' = ANY(failure_categories) THEN 'mechanical'
  ELSE NULL
END
WHERE type = 'breakdown' AND breakdown_type IS NULL;

DROP FUNCTION IF EXISTS public.rpc_create_work_order(
  UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT[]
);

CREATE OR REPLACE FUNCTION public.rpc_create_work_order(
  p_command_id UUID,
  p_wo_id UUID,
  p_title TEXT,
  p_description TEXT,
  p_machine_id TEXT,
  p_type TEXT,
  p_priority TEXT,
  p_voice_note_url TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW(),
  p_failure_categories TEXT[] DEFAULT NULL,
  p_breakdown_type TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_cats TEXT[] := '{}'::text[];
  v_breakdown_type TEXT := NULLIF(lower(trim(coalesce(p_breakdown_type, ''))), '');
  v_is_cover BOOLEAN := FALSE;
BEGIN
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  SELECT department INTO v_machine_dept FROM public.machines WHERE id = p_machine_id;
  IF v_machine_dept IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Machine % does not exist', p_machine_id USING errcode = 'P0002';
  END IF;

  IF upper(coalesce(v_role, '')) = 'OPERATOR' OR private.is_production_side() THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: Production users can only report for their own or delegated department machines'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  ELSIF NOT (
    private.is_maintenance_lead()
    OR upper(coalesce(v_role, '')) IN ('ADMIN', 'PLANT_MANAGER')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Role % cannot create work orders', v_role USING errcode = '42501';
  END IF;

  IF v_breakdown_type IS NOT NULL
     AND v_breakdown_type NOT IN ('mechanical', 'electrical', 'mechanical_electrical') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_breakdown_type' USING errcode = 'P0001';
  END IF;

  IF p_failure_categories IS NOT NULL THEN
    SELECT COALESCE(array_agg(DISTINCT lower(trim(c))), '{}'::text[])
    INTO v_cats
    FROM unnest(p_failure_categories) AS c
    WHERE nullif(trim(c), '') IS NOT NULL;
  END IF;

  -- Bidirectional mapping between 3-option breakdown_type and failure_categories
  IF v_breakdown_type IS NOT NULL AND coalesce(array_length(v_cats, 1), 0) = 0 THEN
    v_cats := CASE v_breakdown_type
      WHEN 'mechanical' THEN ARRAY['mechanical']::text[]
      WHEN 'electrical' THEN ARRAY['electrical']::text[]
      WHEN 'mechanical_electrical' THEN ARRAY['mechanical', 'electrical']::text[]
      ELSE '{}'::text[]
    END;
  ELSIF v_breakdown_type IS NULL AND p_type = 'breakdown' AND coalesce(array_length(v_cats, 1), 0) > 0 THEN
    IF 'mechanical' = ANY(v_cats) AND 'electrical' = ANY(v_cats) THEN
      v_breakdown_type := 'mechanical_electrical';
    ELSIF 'electrical' = ANY(v_cats) THEN
      v_breakdown_type := 'electrical';
    ELSIF 'mechanical' = ANY(v_cats) THEN
      v_breakdown_type := 'mechanical';
    END IF;
  END IF;

  IF NOT private.are_valid_failure_categories(v_cats) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_category' USING errcode = 'P0001';
  END IF;

  IF p_type = 'breakdown'
     AND private.is_production_side()
     AND coalesce(array_length(v_cats, 1), 0) = 0 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: failure_categories_required' USING errcode = 'P0001';
  END IF;

  INSERT INTO public.work_orders (
    id, title, description, machine_id, type, status, priority,
    reported_by, created_at, version, updated_at, voice_note_url, failure_categories, breakdown_type
  ) VALUES (
    p_wo_id, p_title, p_description, p_machine_id, p_type, 'open', p_priority,
    v_caller_id, v_server_time, 1, v_server_time, p_voice_note_url, v_cats, v_breakdown_type
  );

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPORTED', v_caller_id,
    p_occurred_at, v_server_time, NULL, 'open',
    jsonb_build_object(
      'title', p_title,
      'type', p_type,
      'priority', p_priority,
      'voice_note_url', p_voice_note_url,
      'failure_categories', v_cats,
      'breakdown_type', v_breakdown_type,
      'is_cover', v_is_cover
    ),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CREATE_WORK_ORDER', v_caller_id,
    p_occurred_at, v_server_time, v_result
  );
  RETURN v_result;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_create_work_order(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT[], TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_create_work_order(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, TEXT[], TEXT) TO authenticated;

NOTIFY pgrst, 'reload schema';
