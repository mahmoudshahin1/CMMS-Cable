-- =============================================================================
-- Migration: 20261204000003_parts_stock_deduction.sql
-- Purpose:
--   1) Add spare_parts.unit_cost and work_order_parts.spare_part_id / stock_shortfall.
--   2) Upgrade rpc_add_work_order_part to link catalog parts, deduct stock
--      atomically (never below 0), flag over-stock shortfall, enforce integral
--      quantities for unit='piece', and preserve idempotency & back-compat.
--   3) Add spare_parts to supabase_realtime.
--   4) Seed 12 realistic factory spare parts + drawing machine BOM links when
--      fewer than 5 catalog parts exist.
-- =============================================================================

ALTER TABLE public.spare_parts
  ADD COLUMN IF NOT EXISTS unit_cost NUMERIC(12,2) NULL;

ALTER TABLE public.work_order_parts
  ADD COLUMN IF NOT EXISTS spare_part_id UUID NULL REFERENCES public.spare_parts(id),
  ADD COLUMN IF NOT EXISTS stock_shortfall NUMERIC(12,2) NOT NULL DEFAULT 0;

DROP FUNCTION IF EXISTS public.rpc_add_work_order_part(
  UUID, UUID, UUID, TEXT, TEXT, NUMERIC, NUMERIC, TEXT, TEXT, TIMESTAMPTZ
);

CREATE OR REPLACE FUNCTION public.rpc_add_work_order_part(
  p_command_id UUID,
  p_part_id UUID,
  p_wo_id UUID,
  p_part_code TEXT,
  p_part_name TEXT,
  p_quantity NUMERIC,
  p_unit_cost NUMERIC DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL,
  p_app_version TEXT DEFAULT NULL,
  p_occurred_at TIMESTAMPTZ DEFAULT NOW(),
  p_spare_part_id UUID DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_catalog_part RECORD;
  v_final_code TEXT := p_part_code;
  v_final_name TEXT := p_part_name;
  v_final_cost NUMERIC := p_unit_cost;
  v_shortfall NUMERIC(12,2) := 0;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  -- 1. Validate caller authentication & role before idempotency read
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT role INTO v_role FROM public.user_profiles WHERE id = v_caller_id;

  IF v_role NOT IN ('TECHNICIAN', 'technician', 'MAINTENANCE_TECH', 'maintenance_tech') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance Technicians can record spare parts' USING errcode = '42501';
  END IF;

  -- 2. Check idempotency (retry must not deduct stock twice)
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_quantity - Quantity must be positive' USING errcode = 'P0001';
  END IF;

  -- 3. Lock and validate work order
  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.status NOT IN ('inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot add parts when ticket status is %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  -- 4. Catalog lookup + atomic stock deduction when p_spare_part_id is provided
  IF p_spare_part_id IS NOT NULL THEN
    SELECT * INTO v_catalog_part
    FROM public.spare_parts
    WHERE id = p_spare_part_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'NOT_FOUND: part_not_found (%)' , p_spare_part_id USING errcode = 'P0002';
    END IF;

    IF v_catalog_part.unit = 'piece' AND p_quantity <> TRUNC(p_quantity) THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_quantity - Fractional quantity not allowed for piece parts'
        USING errcode = 'P0001';
    END IF;

    v_final_code := v_catalog_part.part_code;
    v_final_name := v_catalog_part.name;
    v_final_cost := v_catalog_part.unit_cost;
    v_shortfall := GREATEST(0, p_quantity - v_catalog_part.quantity_on_hand);

    UPDATE public.spare_parts
    SET quantity_on_hand = GREATEST(0, quantity_on_hand - p_quantity)
    WHERE id = p_spare_part_id;
  END IF;

  -- 5. Insert consumed part record
  INSERT INTO public.work_order_parts (
    id, work_order_id, command_id, spare_part_id, part_code, part_name,
    quantity, unit_cost, stock_shortfall, added_by, occurred_at, received_at
  ) VALUES (
    p_part_id, p_wo_id, p_command_id, p_spare_part_id, v_final_code, v_final_name,
    p_quantity, v_final_cost, v_shortfall, v_caller_id, p_occurred_at, v_server_time
  );

  -- 6. Insert audit event
  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'SPARE_PART_ADDED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, v_current_wo.status,
    jsonb_build_object(
      'spare_part_id', p_spare_part_id,
      'part_name', v_final_name,
      'part_code', v_final_code,
      'quantity', p_quantity,
      'unit_cost', v_final_cost,
      'stock_shortfall', v_shortfall
    ),
    p_device_id, p_app_version
  );

  -- 7. Construct result & record command
  SELECT to_jsonb(p) INTO v_result
  FROM public.work_order_parts p
  WHERE p.id = p_part_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ADD_WORK_ORDER_PART', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_add_work_order_part(
  UUID, UUID, UUID, TEXT, TEXT, NUMERIC, NUMERIC, TEXT, TEXT, TIMESTAMPTZ, UUID
) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.rpc_add_work_order_part(
  UUID, UUID, UUID, TEXT, TEXT, NUMERIC, NUMERIC, TEXT, TEXT, TIMESTAMPTZ, UUID
) TO authenticated;

-- Add spare_parts to supabase_realtime publication
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (
       SELECT 1 FROM pg_publication_tables
       WHERE pubname = 'supabase_realtime'
         AND schemaname = 'public'
         AND tablename = 'spare_parts'
     ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.spare_parts;
  END IF;
END;
$$;

-- Seed 12 realistic spare parts + drawing BOM links when catalog has < 5 non-test rows
DO $$
DECLARE
  v_count INT;
BEGIN
  SELECT count(*) INTO v_count
  FROM public.spare_parts
  WHERE part_code NOT LIKE 'E2E-%';

  IF v_count < 5 THEN
    INSERT INTO public.spare_parts (part_code, name, description, unit, quantity_on_hand, reorder_level, unit_cost)
    VALUES
      ('BRG-6205', 'رولمان بلي 6205-2RS', 'Deep groove ball bearing 6205 for drawing capstans', 'piece', 14, 4, 185.00),
      ('BRG-6305', 'رولمان بلي 6305-2RS', 'Heavy-duty ball bearing 6305 for main drive shafts', 'piece', 2, 4, 240.00),
      ('BELT-V42', 'سير حرف V مقاس B42', 'Industrial V-belt B42 for motor pulley transmission', 'piece', 8, 3, 120.00),
      ('CONT-32A', 'كونتاكتور 32 أمبير 220V', '3-pole magnetic contactor 32A AC-3', 'piece', 5, 2, 650.00),
      ('FUSE-INV63', 'فيوز إنفرتر سريع 63A', 'High-speed semiconductor fuse 63A for VFD drive', 'piece', 10, 4, 95.00),
      ('SENS-PRX18', 'حساس تقارب M18 NPN', 'Inductive proximity sensor M18 24VDC', 'piece', 6, 2, 310.00),
      ('CAP-RUB01', 'كاوتش كابستان سحب', 'Rubber traction liner for drawing capstan drum', 'piece', 3, 2, 480.00),
      ('DIE-CU16', 'طقم داي سحب نحاس 1.6 مم', 'PCD wire drawing die 1.60mm copper', 'piece', 4, 2, 1250.00),
      ('OIL-GBX220', 'زيت جيربوكس ISO VG220', 'Synthetic gear oil ISO VG 220', 'liter', 45, 15, 160.00),
      ('WIRE-EAR16', 'سلك تأريض نحاس 16 مم', 'Flexible copper earthing cable 16mm2', 'meter', 80, 20, 42.50),
      ('SEAL-OIL35', 'أويل سيل 35×52×7', 'Viton rotary shaft oil seal 35x52x7mm', 'piece', 12, 4, 55.00),
      ('PLC-IO24', 'كارت مداخل PLC 24V', '16-channel digital input module 24VDC', 'piece', 1, 2, 2400.00)
    ON CONFLICT (part_code) DO NOTHING;

    INSERT INTO public.machine_bom (machine_id, spare_part_id, quantity_per_machine)
    SELECT m.id, sp.id, 1
    FROM public.machines m
    CROSS JOIN public.spare_parts sp
    WHERE m.department = 'drawing'
      AND sp.part_code IN ('BRG-6205', 'BRG-6305', 'CAP-RUB01', 'DIE-CU16', 'OIL-GBX220')
    ON CONFLICT (machine_id, spare_part_id) DO NOTHING;
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
