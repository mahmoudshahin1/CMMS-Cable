-- =============================================================================
-- The store room: every change of a quantity is a line that says who, when and why.
--
--   stock_movements        the book. A line is never edited or deleted.
--   spare_parts.quantity_on_hand   always equals the sum of its lines
--
--   opening + received + returned - used on orders - other issues - scrapped +/- counted = on hand
--
-- Nobody can type a new quantity over the old one: it only changes through the
-- functions below. A change made straight in the database is written down too.
-- =============================================================================

ALTER TABLE public.spare_parts
  ADD COLUMN IF NOT EXISTS category TEXT,
  ADD COLUMN IF NOT EXISTS location TEXT,                       -- shelf / bin
  ADD COLUMN IF NOT EXISTS supplier TEXT,
  ADD COLUMN IF NOT EXISTS lead_days INTEGER CHECK (lead_days BETWEEN 0 AND 730),
  ADD COLUMN IF NOT EXISTS max_level NUMERIC(12,2) CHECK (max_level >= 0),
  ADD COLUMN IF NOT EXISTS is_critical BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS last_counted_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS low_since TIMESTAMPTZ;               -- set by the database when it runs low
ALTER TABLE public.work_order_parts ADD COLUMN IF NOT EXISTS returned_quantity NUMERIC(12,2) NOT NULL DEFAULT 0
  CHECK (returned_quantity >= 0 AND returned_quantity <= quantity);

CREATE TABLE IF NOT EXISTS public.stock_movements (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  spare_part_id UUID NOT NULL REFERENCES public.spare_parts(id) ON DELETE RESTRICT,
  kind TEXT NOT NULL CHECK (kind IN ('opening', 'receive', 'issue', 'return', 'issue_other', 'scrap', 'count')),
  quantity NUMERIC(12,2) NOT NULL CHECK (quantity <> 0),        -- + in, - out
  balance NUMERIC(12,2) NOT NULL CHECK (balance >= 0),          -- on hand after this line
  unit_cost NUMERIC(12,2),
  work_order_id UUID,                                           -- kept as a plain value: the line outlives the order
  order_code TEXT,
  work_order_part_id UUID,
  machine_id TEXT,
  reference TEXT NOT NULL DEFAULT '',                           -- invoice, delivery note
  reason TEXT NOT NULL DEFAULT '',
  batch_id UUID,                                                -- one import or one count
  actor_id UUID DEFAULT auth.uid(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_stock_movements_part ON public.stock_movements (spare_part_id, id DESC);
CREATE INDEX IF NOT EXISTS idx_stock_movements_created ON public.stock_movements (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_stock_movements_order ON public.stock_movements (work_order_id) WHERE work_order_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_wo_parts_spare_part ON public.work_order_parts (spare_part_id) WHERE spare_part_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_machine_bom_part ON public.machine_bom (spare_part_id);
ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.stock_movements FROM anon, authenticated;
GRANT SELECT ON public.stock_movements TO authenticated;
GRANT ALL ON public.stock_movements TO service_role;
DROP POLICY IF EXISTS stock_movements_read ON public.stock_movements;
CREATE POLICY stock_movements_read ON public.stock_movements FOR SELECT TO authenticated
  USING ((SELECT private.can('page_parts') OR private.can('parts_manage')));
DROP POLICY IF EXISTS block_until_password_changed ON public.stock_movements;
CREATE POLICY block_until_password_changed ON public.stock_movements AS RESTRICTIVE TO authenticated
  USING (NOT (SELECT private.must_change_password())) WITH CHECK (NOT private.must_change_password());

CREATE OR REPLACE FUNCTION private.guard_stock_book()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO ''
AS $$ BEGIN RAISE EXCEPTION 'STOCK_LOCKED: a stock movement is never changed' USING ERRCODE = '42501'; END $$;
DROP TRIGGER IF EXISTS trg_guard_stock_book ON public.stock_movements;
CREATE TRIGGER trg_guard_stock_book BEFORE UPDATE OR DELETE ON public.stock_movements FOR EACH ROW EXECUTE FUNCTION private.guard_stock_book();

-- What the admin decides: may a repair use more than the book says is there?
--   flag  = it is recorded and the store keeper is told to count the shelf
--   block = it is refused until the store keeper corrects the book
INSERT INTO public.app_settings (key, value) VALUES ('stock', '{"over_issue":"flag"}') ON CONFLICT (key) DO NOTHING;
CREATE OR REPLACE FUNCTION private.check_stock_setting()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO ''
AS $$
BEGIN
  IF coalesce(NEW.value::jsonb ->> 'over_issue', '') NOT IN ('flag', 'block') THEN
    RAISE EXCEPTION 'VALIDATION: stock' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
EXCEPTION WHEN invalid_text_representation THEN
  RAISE EXCEPTION 'VALIDATION: stock' USING ERRCODE = '22023';
END $$;
DROP TRIGGER IF EXISTS trg_check_stock_setting ON public.app_settings;
CREATE TRIGGER trg_check_stock_setting BEFORE INSERT OR UPDATE ON public.app_settings
  FOR EACH ROW WHEN (NEW.key = 'stock') EXECUTE FUNCTION private.check_stock_setting();

-- ---------------------------------------------------------------------------
-- 1. The quantity follows the book, whoever changes it
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_part()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO ''
AS $$
BEGIN
  NEW.part_code := btrim(NEW.part_code);
  NEW.name := btrim(NEW.name);
  IF NEW.part_code = '' OR NEW.name = '' THEN RAISE EXCEPTION 'VALIDATION: part_name' USING ERRCODE = '22023'; END IF;
  -- Not SECURITY DEFINER: current_user is who really sent the statement.
  IF TG_OP = 'UPDATE' AND NEW.quantity_on_hand IS DISTINCT FROM OLD.quantity_on_hand
     AND coalesce(current_setting('cmms.stock', true), '') <> 'on' AND current_user IN ('authenticated', 'anon') THEN
    RAISE EXCEPTION 'STOCK_LOCKED: quantities change through receive, issue and count' USING ERRCODE = '42501';
  END IF;
  -- When it started to run low; the pages, the menu and the morning e-mail read it.
  NEW.low_since := CASE
    WHEN NOT NEW.is_active OR (NEW.quantity_on_hand > NEW.reorder_level) OR (NEW.reorder_level = 0 AND NOT NEW.is_critical) THEN NULL
    WHEN TG_OP = 'UPDATE' THEN coalesce(OLD.low_since, now())
    ELSE now() END;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_guard_part ON public.spare_parts;
CREATE TRIGGER trg_guard_part BEFORE INSERT OR UPDATE ON public.spare_parts FOR EACH ROW EXECUTE FUNCTION private.guard_part();

CREATE OR REPLACE FUNCTION private.book_direct_change()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE v_change numeric := NEW.quantity_on_hand - CASE WHEN TG_OP = 'INSERT' THEN 0 ELSE OLD.quantity_on_hand END;
BEGIN
  IF v_change = 0 OR coalesce(current_setting('cmms.stock', true), '') = 'on' THEN RETURN NULL; END IF;
  INSERT INTO public.stock_movements (spare_part_id, kind, quantity, balance, unit_cost, reason)
  VALUES (NEW.id, CASE WHEN TG_OP = 'INSERT' THEN 'opening' ELSE 'count' END, v_change, NEW.quantity_on_hand, NEW.unit_cost,
          CASE WHEN TG_OP = 'INSERT' THEN '' ELSE 'تعديل مباشر في قاعدة البيانات' END);
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS trg_book_direct_change ON public.spare_parts;
CREATE TRIGGER trg_book_direct_change AFTER INSERT OR UPDATE OF quantity_on_hand ON public.spare_parts
  FOR EACH ROW EXECUTE FUNCTION private.book_direct_change();

-- What is on the shelves today is the first line of the book.
INSERT INTO public.stock_movements (spare_part_id, kind, quantity, balance, unit_cost, reason, actor_id)
SELECT p.id, 'opening', p.quantity_on_hand, p.quantity_on_hand, p.unit_cost, 'الرصيد وقت ما بدأ سجل الحركة', NULL
FROM public.spare_parts p
WHERE p.quantity_on_hand > 0 AND NOT EXISTS (SELECT 1 FROM public.stock_movements m WHERE m.spare_part_id = p.id);
UPDATE public.spare_parts SET updated_at = updated_at WHERE quantity_on_hand <= reorder_level AND low_since IS NULL;

-- The one place a quantity changes. Returns the new balance.
CREATE OR REPLACE FUNCTION private.stock_move(p_part uuid, p_kind text, p_quantity numeric, p_cost numeric DEFAULT NULL, p_wo uuid DEFAULT NULL,
  p_wo_part uuid DEFAULT NULL, p_machine text DEFAULT NULL, p_reference text DEFAULT '', p_reason text DEFAULT '', p_batch uuid DEFAULT NULL)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v public.spare_parts;
  v_balance numeric;
BEGIN
  SELECT * INTO v FROM public.spare_parts WHERE id = p_part FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: part_not_found' USING ERRCODE = 'P0002'; END IF;
  IF p_quantity = 0 THEN RETURN v.quantity_on_hand; END IF;
  v_balance := v.quantity_on_hand + p_quantity;
  IF v_balance < 0 THEN RAISE EXCEPTION 'STOCK_NOT_ENOUGH: %', trim_scale(v.quantity_on_hand) USING ERRCODE = 'P0001'; END IF;
  PERFORM set_config('cmms.stock', 'on', true);
  UPDATE public.spare_parts SET quantity_on_hand = v_balance,
    -- The price of the shelf is the average of what is on it.
    unit_cost = CASE WHEN p_kind IN ('receive', 'opening') AND p_cost IS NOT NULL
      THEN round((v.quantity_on_hand * coalesce(v.unit_cost, p_cost) + p_quantity * p_cost) / v_balance, 2) ELSE unit_cost END
  WHERE id = p_part;
  PERFORM set_config('cmms.stock', '', true);
  INSERT INTO public.stock_movements (spare_part_id, kind, quantity, balance, unit_cost, work_order_id, order_code, work_order_part_id, machine_id, reference, reason, batch_id)
  VALUES (p_part, p_kind, p_quantity, v_balance, coalesce(p_cost, v.unit_cost), p_wo, (SELECT code FROM public.work_orders WHERE id = p_wo), p_wo_part, p_machine,
          left(btrim(coalesce(p_reference, '')), 120), left(btrim(coalesce(p_reason, '')), 500), p_batch);
  RETURN v_balance;
END $$;
REVOKE EXECUTE ON FUNCTION private.stock_move(uuid, text, numeric, numeric, uuid, uuid, text, text, text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.assert_store_keeper()
 RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  IF NOT private.can('parts_manage') THEN RAISE EXCEPTION 'FORBIDDEN: parts_manage' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
END $$;

-- ---------------------------------------------------------------------------
-- 2. Parts used on an order, given back, or on an order that is deleted
-- ---------------------------------------------------------------------------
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
    -- More than the book says is there: refused, or recorded and flagged for a count.
    v_shortfall := GREATEST(0, p_quantity - v_catalog_part.quantity_on_hand);
    IF v_shortfall > 0 AND private.setting('stock')::jsonb ->> 'over_issue' = 'block' THEN
      RAISE EXCEPTION 'STOCK_NOT_ENOUGH: %', trim_scale(v_catalog_part.quantity_on_hand) USING errcode = 'P0001';
    END IF;
    PERFORM private.stock_move(p_spare_part_id, 'issue', -(p_quantity - v_shortfall), NULL, p_wo_id, p_part_id, v_current_wo.machine_id);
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
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_wo public.work_orders;
  p public.work_order_parts;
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
  -- What the order took from the shelves goes back on them.
  FOR p IN SELECT * FROM public.work_order_parts WHERE work_order_id = p_wo_id AND spare_part_id IS NOT NULL LOOP
    PERFORM private.stock_move(p.spare_part_id, 'return', greatest(0, p.quantity - p.stock_shortfall - p.returned_quantity), p.unit_cost, p_wo_id, p.id, v_wo.machine_id, '', 'البلاغ اتمسح');
  END LOOP;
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
END $$;

-- A part that was not used after all goes back on the shelf.
CREATE OR REPLACE FUNCTION public.guard_audit_immutability()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  -- Only while the admin removes a whole order (rpc_admin_delete_order).
  IF TG_OP = 'DELETE' AND current_setting('cmms.admin_purge', true) = 'on' AND private.is_admin() THEN
    RETURN OLD;
  END IF;
  -- Only the returned amount, and only from rpc_return_order_part.
  IF TG_OP = 'UPDATE' AND TG_TABLE_NAME = 'work_order_parts' AND current_setting('cmms.stock_return', true) = 'on'
     AND to_jsonb(NEW) - 'returned_quantity' = to_jsonb(OLD) - 'returned_quantity' THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'FORBIDDEN: Audit events and parts records are strictly immutable' USING ERRCODE = '42501';
END $$;

CREATE OR REPLACE FUNCTION public.rpc_return_order_part(p_order_part_id uuid, p_quantity numeric, p_note text DEFAULT '')
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v public.work_order_parts;
  w public.work_orders;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT * INTO v FROM public.work_order_parts WHERE id = p_order_part_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: part_not_found' USING ERRCODE = 'P0002'; END IF;
  SELECT * INTO w FROM public.work_orders WHERE id = v.work_order_id;
  -- The store keeper at any time; whoever repairs only until the order is closed.
  IF NOT (private.can('parts_manage')
          OR (private.can('order_execute') AND w.status <> 'verifiedClosed'
              AND (w.assigned_to_technician_id = auth.uid() OR private.is_maintenance_lead()
                   OR EXISTS (SELECT 1 FROM public.work_order_specialty_tracks t WHERE t.work_order_id = w.id AND t.assigned_to = auth.uid())))) THEN
    RAISE EXCEPTION 'FORBIDDEN: return part' USING ERRCODE = '42501';
  END IF;
  IF NOT private.can_access_machine(w.machine_id) THEN RAISE EXCEPTION 'FORBIDDEN: factory' USING ERRCODE = '42501'; END IF;
  IF coalesce(p_quantity, 0) <= 0 OR p_quantity > v.quantity - v.returned_quantity THEN
    RAISE EXCEPTION 'VALIDATION: return_quantity' USING ERRCODE = '22023';
  END IF;
  PERFORM set_config('cmms.stock_return', 'on', true);
  UPDATE public.work_order_parts SET returned_quantity = returned_quantity + p_quantity WHERE id = v.id;
  PERFORM set_config('cmms.stock_return', '', true);
  IF v.spare_part_id IS NOT NULL THEN
    PERFORM private.stock_move(v.spare_part_id, 'return', p_quantity, v.unit_cost, w.id, v.id, w.machine_id, '', p_note);
  END IF;
  INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
  VALUES (gen_random_uuid(), w.id, 'SPARE_PART_RETURNED', auth.uid(), now(), now(), w.status, w.status,
          jsonb_build_object('part_name', v.part_name, 'part_code', v.part_code, 'quantity', p_quantity, 'note', left(coalesce(p_note, ''), 300)));
END $$;

-- ---------------------------------------------------------------------------
-- 3. What the store keeper does
-- ---------------------------------------------------------------------------
/** Received, given out without an order, or scrapped. */
CREATE OR REPLACE FUNCTION public.rpc_stock_move(p_part_id uuid, p_kind text, p_quantity numeric, p_unit_cost numeric DEFAULT NULL,
  p_reference text DEFAULT '', p_reason text DEFAULT '', p_machine_id text DEFAULT NULL)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  PERFORM private.assert_store_keeper();
  IF p_kind NOT IN ('receive', 'issue_other', 'scrap') OR coalesce(p_quantity, 0) <= 0 OR p_unit_cost < 0 THEN
    RAISE EXCEPTION 'VALIDATION: stock_quantity' USING ERRCODE = '22023';
  END IF;
  IF p_kind <> 'receive' AND btrim(coalesce(p_reason, '')) = '' THEN RAISE EXCEPTION 'VALIDATION: reason_required' USING ERRCODE = '22023'; END IF;
  IF p_machine_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.machines WHERE id = p_machine_id) THEN RAISE EXCEPTION 'NOT_FOUND: machine' USING ERRCODE = 'P0002'; END IF;
  RETURN private.stock_move(p_part_id, p_kind, CASE WHEN p_kind = 'receive' THEN p_quantity ELSE -p_quantity END,
    CASE WHEN p_kind = 'receive' THEN p_unit_cost END, NULL, NULL, p_machine_id, p_reference, p_reason);
END $$;

/** A count: [{"id": part, "counted": number}]. The difference becomes a line; an exact match is noted as counted. */
CREATE OR REPLACE FUNCTION public.rpc_stock_count(p_rows jsonb, p_note text DEFAULT '')
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  r record;
  v_have numeric;
  v_batch uuid := gen_random_uuid();
  v_same int := 0;
  v_changed int := 0;
BEGIN
  PERFORM private.assert_store_keeper();
  IF jsonb_typeof(p_rows) <> 'array' OR jsonb_array_length(p_rows) NOT BETWEEN 1 AND 5000 THEN RAISE EXCEPTION 'VALIDATION: stock_rows' USING ERRCODE = '22023'; END IF;
  FOR r IN SELECT (x ->> 'id')::uuid AS id, (x ->> 'counted')::numeric AS counted FROM jsonb_array_elements(p_rows) x ORDER BY 1 LOOP
    IF r.counted IS NULL OR r.counted < 0 THEN RAISE EXCEPTION 'VALIDATION: stock_quantity' USING ERRCODE = '22023'; END IF;
    SELECT quantity_on_hand INTO v_have FROM public.spare_parts WHERE id = r.id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: part_not_found' USING ERRCODE = 'P0002'; END IF;
    IF v_have = r.counted THEN v_same := v_same + 1; ELSE
      PERFORM private.stock_move(r.id, 'count', r.counted - v_have, NULL, NULL, NULL, NULL, '', p_note, v_batch);
      v_changed := v_changed + 1;
    END IF;
    UPDATE public.spare_parts SET last_counted_at = now() WHERE id = r.id;
  END LOOP;
  RETURN jsonb_build_object('same', v_same, 'changed', v_changed);
END $$;

/**
 * Parts from a file. p_quantity says what the quantity column means:
 *   opening  first stock of parts that have no movement yet (others keep theirs)
 *   count    what is really on the shelf: the difference is written down
 *   receive  a delivery: added to what is there
 *   keep     only names, levels and places; quantities stay as they are
 * p_check = true only answers what would happen. An empty cell never erases a value.
 * All rows go in, or none.
 */
CREATE OR REPLACE FUNCTION public.rpc_stock_import(p_rows jsonb, p_quantity text, p_note text DEFAULT '', p_check boolean DEFAULT true)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  r record;
  v public.spare_parts;
  v_batch uuid := gen_random_uuid();
  v_out jsonb := '[]';
  v_seen text[] := '{}';
  v_errors text[];
  v_id uuid;
  v_change numeric;
  v_new int := 0;
  v_updated int := 0;
  v_moved int := 0;
  v_bad int := 0;
BEGIN
  PERFORM private.assert_store_keeper();
  IF p_quantity NOT IN ('opening', 'count', 'receive', 'keep') OR jsonb_typeof(p_rows) <> 'array' OR jsonb_array_length(p_rows) NOT BETWEEN 1 AND 5000 THEN
    RAISE EXCEPTION 'VALIDATION: stock_rows' USING ERRCODE = '22023';
  END IF;
  FOR r IN
    SELECT n, nullif(btrim(x ->> 'code'), '') AS code, nullif(btrim(x ->> 'name'), '') AS name, nullif(btrim(x ->> 'description'), '') AS description,
      nullif(btrim(x ->> 'unit'), '') AS unit, nullif(btrim(x ->> 'category'), '') AS category, nullif(btrim(x ->> 'location'), '') AS location,
      nullif(btrim(x ->> 'supplier'), '') AS supplier, x ->> 'quantity' AS quantity, x ->> 'reorder' AS reorder, x ->> 'max' AS max, x ->> 'cost' AS cost, x ->> 'lead_days' AS lead_days
    FROM jsonb_array_elements(p_rows) WITH ORDINALITY AS t(x, n)
  LOOP
    v_errors := '{}';
    v := NULL;
    IF r.code IS NULL THEN v_errors := v_errors || 'code'::text;
    ELSIF lower(r.code) = ANY (v_seen) THEN v_errors := v_errors || 'duplicate'::text;
    ELSE
      v_seen := v_seen || lower(r.code);
      SELECT * INTO v FROM public.spare_parts WHERE lower(part_code) = lower(r.code) ORDER BY (part_code = r.code) DESC LIMIT 1;
      IF v.id IS NULL AND r.name IS NULL THEN v_errors := v_errors || 'name'::text; END IF;
    END IF;
    IF length(r.code) > 80 OR length(r.name) > 200 THEN v_errors := v_errors || 'long'::text; END IF;
    IF r.quantity !~ '^[0-9]{1,9}([.][0-9]+)?$' THEN v_errors := v_errors || 'quantity'::text; END IF;
    IF r.reorder !~ '^[0-9]{1,9}([.][0-9]+)?$' THEN v_errors := v_errors || 'reorder'::text; END IF;
    IF r.max !~ '^[0-9]{1,9}([.][0-9]+)?$' THEN v_errors := v_errors || 'max'::text; END IF;
    IF r.cost !~ '^[0-9]{1,9}([.][0-9]+)?$' THEN v_errors := v_errors || 'cost'::text; END IF;
    IF r.lead_days !~ '^[0-9]{1,3}$' THEN v_errors := v_errors || 'lead_days'::text; END IF;

    v_change := 0;
    IF cardinality(v_errors) > 0 THEN v_bad := v_bad + 1;
    ELSE
      IF r.quantity IS NOT NULL AND p_quantity <> 'keep' THEN
        v_change := CASE p_quantity WHEN 'receive' THEN r.quantity::numeric
          WHEN 'count' THEN r.quantity::numeric - coalesce(v.quantity_on_hand, 0)
          ELSE CASE WHEN v.id IS NULL OR NOT EXISTS (SELECT 1 FROM public.stock_movements m WHERE m.spare_part_id = v.id) THEN r.quantity::numeric ELSE 0 END END;
      END IF;
      IF v.id IS NULL THEN v_new := v_new + 1; ELSE v_updated := v_updated + 1; END IF;
      IF v_change <> 0 THEN v_moved := v_moved + 1; END IF;
      IF NOT p_check THEN
        IF v.id IS NULL THEN
          INSERT INTO public.spare_parts (part_code, name) VALUES (r.code, r.name) RETURNING id INTO v_id;
        ELSE v_id := v.id; END IF;
        UPDATE public.spare_parts SET name = coalesce(r.name, name), description = coalesce(r.description, description), unit = coalesce(r.unit, unit),
          category = coalesce(r.category, category), location = coalesce(r.location, location), supplier = coalesce(r.supplier, supplier),
          reorder_level = coalesce(r.reorder::numeric, reorder_level), max_level = coalesce(r.max::numeric, max_level), lead_days = coalesce(r.lead_days::int, lead_days),
          unit_cost = CASE WHEN r.cost IS NOT NULL AND NOT (p_quantity = 'receive' AND v_change > 0 AND unit_cost IS NOT NULL) THEN r.cost::numeric ELSE unit_cost END,
          last_counted_at = CASE WHEN p_quantity = 'count' AND r.quantity IS NOT NULL THEN now() ELSE last_counted_at END
        WHERE id = v_id;
        PERFORM private.stock_move(v_id, CASE WHEN v.id IS NULL AND p_quantity = 'count' THEN 'opening' ELSE p_quantity END, v_change,
          CASE WHEN p_quantity IN ('receive', 'opening') THEN r.cost::numeric END, NULL, NULL, NULL, '', p_note, v_batch) WHERE v_change <> 0;
      END IF;
    END IF;
    IF p_check THEN
      v_out := v_out || jsonb_build_object('row', r.n, 'code', r.code, 'name', coalesce(r.name, v.name), 'new', v.id IS NULL,
        'have', v.quantity_on_hand, 'change', v_change, 'errors', to_jsonb(v_errors));
    END IF;
  END LOOP;
  IF v_bad > 0 AND NOT p_check THEN RAISE EXCEPTION 'VALIDATION: stock_rows' USING ERRCODE = '22023'; END IF;
  RETURN jsonb_build_object('new', v_new, 'updated', v_updated, 'moved', v_moved, 'bad', v_bad, 'rows', v_out);
END $$;

-- ---------------------------------------------------------------------------
-- 4. What the page shows
-- ---------------------------------------------------------------------------
/** Every part with how fast it goes, how long it lasts and whether the book agrees with the shelf. */
CREATE OR REPLACE FUNCTION public.rpc_stock_overview()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NOT (private.can('page_parts') OR private.can('parts_manage')) OR private.must_change_password() THEN
    RAISE EXCEPTION 'FORBIDDEN: page_parts' USING ERRCODE = '42501';
  END IF;
  RETURN (
    WITH moves AS (
      SELECT m.spare_part_id AS id, sum(m.quantity) AS total, max(m.created_at) AS last_at,
        sum(m.quantity) FILTER (WHERE m.kind = 'opening') AS opening, sum(m.quantity) FILTER (WHERE m.kind = 'receive') AS received,
        sum(m.quantity) FILTER (WHERE m.kind = 'issue') AS used, sum(m.quantity) FILTER (WHERE m.kind = 'return') AS returned,
        sum(m.quantity) FILTER (WHERE m.kind = 'issue_other') AS other, sum(m.quantity) FILTER (WHERE m.kind = 'scrap') AS scrapped,
        sum(m.quantity) FILTER (WHERE m.kind = 'count') AS counted,
        -- Speed of use: the last 90 days, or since the first line when the book is younger.
        greatest(0, -coalesce(sum(m.quantity) FILTER (WHERE m.kind IN ('issue', 'return', 'issue_other') AND m.created_at > now() - interval '90 days'), 0)) AS used_90,
        least(90, greatest(14, extract(epoch FROM now() - min(m.created_at)) / 86400)) AS days
      FROM public.stock_movements m GROUP BY 1
    ), short AS (
      SELECT wp.spare_part_id AS id, sum(wp.stock_shortfall) AS n FROM public.work_order_parts wp JOIN public.spare_parts p ON p.id = wp.spare_part_id
      WHERE wp.stock_shortfall > 0 AND wp.received_at > coalesce(p.last_counted_at, '-infinity') GROUP BY 1
    ), bom AS (SELECT spare_part_id AS id, count(*) AS n FROM public.machine_bom GROUP BY 1)
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id, 'code', p.part_code, 'name', p.name, 'description', p.description, 'unit', p.unit, 'category', p.category, 'location', p.location, 'supplier', p.supplier,
        'on_hand', p.quantity_on_hand, 'reorder', p.reorder_level, 'max', p.max_level, 'cost', p.unit_cost, 'lead_days', p.lead_days, 'critical', p.is_critical, 'active', p.is_active,
        'low_since', p.low_since, 'counted_at', p.last_counted_at, 'moved_at', v.last_at, 'machines', coalesce(b.n, 0),
        'opening', coalesce(v.opening, 0), 'received', coalesce(v.received, 0), 'used', -coalesce(v.used, 0), 'returned', coalesce(v.returned, 0),
        'other', -coalesce(v.other, 0), 'scrapped', -coalesce(v.scrapped, 0), 'counted', coalesce(v.counted, 0),
        'balanced', coalesce(v.total, 0) = p.quantity_on_hand, 'short', coalesce(s.n, 0),
        'per_month', round(coalesce(v.used_90 / v.days * 30, 0), 1),
        'days_left', CASE WHEN coalesce(v.used_90, 0) > 0 THEN floor(p.quantity_on_hand / (v.used_90 / v.days)) END)
      ORDER BY p.part_code), '[]')
    FROM public.spare_parts p LEFT JOIN moves v ON v.id = p.id LEFT JOIN short s ON s.id = p.id LEFT JOIN bom b ON b.id = p.id);
END $$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['rpc_return_order_part(uuid, numeric, text)', 'rpc_stock_move(uuid, text, numeric, numeric, text, text, text)', 'rpc_stock_count(jsonb, text)',
                           'rpc_stock_import(jsonb, text, text, boolean)', 'rpc_stock_overview()'] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION public.' || f || ' FROM PUBLIC, anon';
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.' || f || ' TO authenticated';
  END LOOP;
END $$;

-- A part with a history is switched off, not deleted.
REVOKE DELETE, TRUNCATE ON public.spare_parts FROM anon, authenticated;

-- Changes to parts and to the list of parts of a machine are in the change log.
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.machine_bom;
CREATE TRIGGER trg_log_setup_change AFTER INSERT OR UPDATE OR DELETE ON public.machine_bom FOR EACH ROW EXECUTE FUNCTION private.log_setup_change();

-- The apps read this setting to warn before the server refuses.
CREATE OR REPLACE FUNCTION private.is_public_setting(p_key text)
 RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO ''
AS $$ SELECT p_key IN ('admin_contact_email', 'idle_timeout_minutes', 'order_flow', 'due_hours', 'shifts',
                       'common_faults', 'internal_stop_reasons', 'features', 'attendance', 'stock') $$;

-- A ready role for the store keeper; the admin gives it to whoever holds the keys.
INSERT INTO public.factory_roles (code, name_en, name_ar, web_access, acts_as)
VALUES ('STOREKEEPER', 'Store keeper', 'أمين المخزن', true, 'MAINTENANCE_TECH') ON CONFLICT (code) DO NOTHING;
DELETE FROM public.role_permissions WHERE role_code = 'STOREKEEPER' AND action NOT IN ('page_parts', 'parts_manage')
  AND NOT EXISTS (SELECT 1 FROM public.user_profiles WHERE upper(role) = 'STOREKEEPER');
INSERT INTO public.role_permissions (role_code, action) VALUES ('STOREKEEPER', 'page_parts'), ('STOREKEEPER', 'parts_manage') ON CONFLICT DO NOTHING;

NOTIFY pgrst, 'reload schema';
