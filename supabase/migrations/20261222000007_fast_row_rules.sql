-- Same access rules, checked once per request instead of once per row.
-- With one year of orders the old form took seconds per page. Who can see what
-- does not change: every condition below is the previous one, with the parts
-- that depend only on the signed-in person moved into a sub-select.

CREATE OR REPLACE FUNCTION private.my_factory_codes()
 RETURNS SETOF text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' ROWS 5
AS $$ SELECT f.code FROM public.factories f WHERE private.can_access_factory(f.code) $$;

-- Machines of the plants the signed-in person may see.
CREATE OR REPLACE FUNCTION private.my_machine_ids()
 RETURNS SETOF text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' ROWS 100
AS $$ SELECT m.id FROM public.machines m WHERE m.factory_code IN (SELECT private.my_factory_codes()) $$;

-- Machines of the person's own department (not the extra ones), used for operators.
CREATE OR REPLACE FUNCTION private.my_department_machine_ids()
 RETURNS SETOF text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' ROWS 30
AS $$ SELECT m.id FROM public.machines m WHERE m.department = (SELECT private.current_app_department()) $$;

-- Machines of every department the person is responsible for, temporary cover included.
CREATE OR REPLACE FUNCTION private.my_owned_machine_ids()
 RETURNS SETOF text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' ROWS 30
AS $$
  SELECT m.id FROM public.machines m
  WHERE m.department IN (SELECT d.code FROM public.factory_departments d WHERE private.user_owns_department(auth.uid(), d.code))
$$;

DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN SELECT schemaname, tablename FROM pg_policies
           WHERE schemaname = 'public' AND policyname = 'block_until_password_changed' LOOP
    EXECUTE format('ALTER POLICY block_until_password_changed ON %I.%I USING (NOT (SELECT private.must_change_password()))', r.schemaname, r.tablename);
  END LOOP;
END;
$$;

-- work orders
ALTER POLICY factory_isolation ON public.work_orders USING (machine_id IN (SELECT private.my_machine_ids()));
ALTER POLICY wo_select ON public.work_orders USING (
  (SELECT upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER') OR private.is_maintenance_lead() OR private.is_production_side())
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) = 'OPERATOR') AND machine_id IN (SELECT private.my_department_machine_ids()))
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')) AND assigned_to_technician_id = (SELECT auth.uid()))
);

-- What belongs to an order is visible to whoever sees the order itself.
ALTER POLICY woe_select ON public.work_order_events USING (EXISTS (SELECT 1 FROM public.work_orders w WHERE w.id = work_order_id));
ALTER POLICY wop_select ON public.work_order_parts USING (EXISTS (SELECT 1 FROM public.work_orders w WHERE w.id = work_order_id));
ALTER POLICY wo_tracks_select ON public.work_order_specialty_tracks USING (EXISTS (SELECT 1 FROM public.work_orders w WHERE w.id = work_order_id));
ALTER POLICY "Viewers can read work order attachments" ON public.work_order_attachments USING (EXISTS (SELECT 1 FROM public.work_orders w WHERE w.id = work_order_id));
ALTER POLICY "Viewers can read work order comments" ON public.work_order_comments USING (EXISTS (SELECT 1 FROM public.work_orders w WHERE w.id = work_order_id));

-- machines
ALTER POLICY factory_isolation ON public.machines USING (factory_code IN (SELECT private.my_factory_codes()));
ALTER POLICY machines_select ON public.machines USING (
  (SELECT upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER') OR private.is_maintenance_lead() OR private.is_production_side())
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) = 'OPERATOR') AND department = (SELECT private.current_app_department()))
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')) AND private.is_assigned_to_machine(id))
);

-- old downtime log and internal stops
ALTER POLICY factory_isolation ON public.downtime_logs USING (machine_id IN (SELECT private.my_machine_ids()));
ALTER POLICY dt_select ON public.downtime_logs USING (
  (SELECT upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER') OR private.is_maintenance_lead() OR private.is_production_side())
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) = 'OPERATOR') AND machine_id IN (SELECT private.my_department_machine_ids()))
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')) AND private.is_assigned_to_machine(machine_id))
);
ALTER POLICY factory_isolation ON public.machine_internal_stops USING (machine_id IN (SELECT private.my_machine_ids()));
ALTER POLICY internal_stops_select ON public.machine_internal_stops USING (
  (SELECT upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER'))
  OR created_by = (SELECT auth.uid())
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) IN ('PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'MAINTENANCE_ENGINEER', 'OPERATOR'))
      AND machine_id IN (SELECT private.my_owned_machine_ids()))
);

-- The orders page reads the newest first.
CREATE INDEX IF NOT EXISTS idx_work_orders_created_at ON public.work_orders (created_at DESC);
