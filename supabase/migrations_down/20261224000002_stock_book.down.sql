-- Undoes 20261224000002_stock_book.sql. The stock book, the import and the parts' extra details are lost. Quantities on hand stay as they
-- are; the parts themselves stay too. The store keeper role goes away, so its people must get another role first.
-- Run it in one transaction: psql -1 -f <this file>

SET LOCAL check_function_bodies = off;

DROP TRIGGER IF EXISTS trg_check_stock_setting ON public.app_settings;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.machine_bom;
DROP TRIGGER IF EXISTS trg_book_direct_change ON public.spare_parts;
DROP TRIGGER IF EXISTS trg_guard_part ON public.spare_parts;
ALTER TABLE public.spare_parts DROP CONSTRAINT IF EXISTS spare_parts_lead_days_check;
ALTER TABLE public.spare_parts DROP CONSTRAINT IF EXISTS spare_parts_max_level_check;
ALTER TABLE public.work_order_parts DROP CONSTRAINT IF EXISTS work_order_parts_check;
DROP TABLE IF EXISTS public.stock_movements CASCADE;
DROP INDEX IF EXISTS public.idx_machine_bom_part;
DROP INDEX IF EXISTS public.idx_wo_parts_spare_part;
DELETE FROM public.app_settings WHERE key = 'stock';
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.user_profiles WHERE upper(role) IN ('STOREKEEPER')) THEN
    RAISE EXCEPTION 'Give the people with the role(s) STOREKEEPER another role first';
  END IF;
END;
$$;
DELETE FROM public.role_permissions WHERE role_code IN ('STOREKEEPER');
DELETE FROM public.factory_roles WHERE code IN ('STOREKEEPER');

CREATE OR REPLACE FUNCTION private.is_public_setting(p_key text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ SELECT p_key IN ('admin_contact_email', 'idle_timeout_minutes', 'order_flow', 'due_hours', 'shifts',
                       'common_faults', 'internal_stop_reasons', 'features', 'attendance') $function$;

CREATE OR REPLACE FUNCTION public.guard_audit_immutability()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  -- Only while the admin removes a whole order (rpc_admin_delete_order).
  IF TG_OP = 'DELETE' AND current_setting('cmms.admin_purge', true) = 'on' AND private.is_admin() THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION 'FORBIDDEN: Audit events and parts records are strictly immutable' USING ERRCODE = '42501';
END $function$;

CREATE OR REPLACE FUNCTION public.rpc_add_work_order_part(p_command_id uuid, p_part_id uuid, p_wo_id uuid, p_part_code text, p_part_name text, p_quantity numeric, p_unit_cost numeric DEFAULT NULL::numeric, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now(), p_spare_part_id uuid DEFAULT NULL::uuid)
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
  v_catalog_part RECORD;
  v_final_code TEXT := p_part_code;
  v_final_name TEXT := p_part_name;
  v_final_cost NUMERIC := p_unit_cost;
  v_shortfall NUMERIC(12,2) := 0;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  v_role := private.current_app_role();

  IF NOT private.can('order_execute') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance staff can record spare parts' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_quantity - Quantity must be positive' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id
     AND NOT EXISTS (
       SELECT 1 FROM public.work_order_specialty_tracks t
       WHERE t.work_order_id = p_wo_id AND t.assigned_to = v_caller_id
     )
     AND NOT private.is_maintenance_lead()
  THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.status NOT IN ('inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot add parts when ticket status is %', v_current_wo.status USING errcode = 'P0001';
  END IF;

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

  INSERT INTO public.work_order_parts (
    id, work_order_id, command_id, spare_part_id, part_code, part_name,
    quantity, unit_cost, stock_shortfall, added_by, occurred_at, received_at
  ) VALUES (
    p_part_id, p_wo_id, p_command_id, p_spare_part_id, v_final_code, v_final_name,
    p_quantity, v_final_cost, v_shortfall, v_caller_id, p_occurred_at, v_server_time
  );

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
$function$;

CREATE OR REPLACE FUNCTION public.rpc_admin_delete_order(p_wo_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_wo public.work_orders;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF btrim(coalesce(p_reason, '')) = '' THEN RAISE EXCEPTION 'VALIDATION: reason_required' USING ERRCODE = '22023'; END IF;
  SELECT * INTO v_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING ERRCODE = 'P0002'; END IF;

  -- What was removed stays in the admin log.
  PERFORM private.admin_log(auth.uid(), 'order.delete', NULL, jsonb_build_object('order', v_wo.code, 'reason', left(p_reason, 500), 'before', to_jsonb(v_wo)));
  PERFORM set_config('cmms.admin_purge', 'on', true);
  UPDATE public.downtime_logs SET work_order_id = NULL WHERE work_order_id = p_wo_id;
  DELETE FROM public.pm_readings WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_attachments WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_comments WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_parts WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_specialty_tracks WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_events WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_commands WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_orders WHERE id = p_wo_id;
  PERFORM set_config('cmms.admin_purge', '', true);

  UPDATE public.machines m SET status = 'running', updated_at = now()
  WHERE m.id = v_wo.machine_id AND m.status IN ('downtimeMaintenance', 'underRepair')
    AND NOT EXISTS (SELECT 1 FROM public.work_orders w WHERE w.machine_id = m.id AND w.type = 'breakdown'
                    AND w.status IN ('open', 'assigned', 'inProgress', 'pendingParts'));
END $function$;

DROP FUNCTION IF EXISTS private.assert_store_keeper() CASCADE;
DROP FUNCTION IF EXISTS private.book_direct_change() CASCADE;
DROP FUNCTION IF EXISTS private.check_stock_setting() CASCADE;
DROP FUNCTION IF EXISTS private.guard_part() CASCADE;
DROP FUNCTION IF EXISTS private.guard_stock_book() CASCADE;
DROP FUNCTION IF EXISTS private.stock_move(uuid, text, numeric, numeric, uuid, uuid, text, text, text, uuid) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_return_order_part(uuid, numeric, text) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_stock_count(jsonb, text) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_stock_import(jsonb, text, text, boolean) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_stock_move(uuid, text, numeric, numeric, text, text, text) CASCADE;
DROP FUNCTION IF EXISTS public.rpc_stock_overview() CASCADE;
ALTER TABLE public.spare_parts DROP COLUMN IF EXISTS category;
ALTER TABLE public.spare_parts DROP COLUMN IF EXISTS is_active;
ALTER TABLE public.spare_parts DROP COLUMN IF EXISTS is_critical;
ALTER TABLE public.spare_parts DROP COLUMN IF EXISTS last_counted_at;
ALTER TABLE public.spare_parts DROP COLUMN IF EXISTS lead_days;
ALTER TABLE public.spare_parts DROP COLUMN IF EXISTS location;
ALTER TABLE public.spare_parts DROP COLUMN IF EXISTS low_since;
ALTER TABLE public.spare_parts DROP COLUMN IF EXISTS max_level;
ALTER TABLE public.spare_parts DROP COLUMN IF EXISTS supplier;
ALTER TABLE public.work_order_parts DROP COLUMN IF EXISTS returned_quantity;
GRANT DELETE ON TABLE public.spare_parts TO authenticated;
