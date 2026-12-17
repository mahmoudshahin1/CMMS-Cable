-- =============================================================================
-- Multi-factory structure: Energya -> Power Factory (existing inventory) + Telecom Factory.
--
-- Additive only. No machine, work order, downtime log, attachment, user or audit
-- row is deleted or re-keyed. Every existing department and machine is linked to
-- the 'power' factory; every existing user keeps exactly the access they had.
--
-- Who can reach a factory (private.can_access_factory):
--   * ADMIN                                     -> every factory
--   * maintenance roles (SUPERVISOR, MAINTENANCE_SUPERVISOR, MAINTENANCE_ENGINEER,
--     TECHNICIAN, MAINTENANCE_TECH)             -> every factory (approved decision 8)
--   * everyone else                             -> the factories of their own
--     department, extra departments, active delegations, and explicit grants in
--     public.user_factory_access.
--
-- Enforcement (database level, not UI):
--   * RESTRICTIVE RLS policies on machines, work_orders, downtime_logs,
--     machine_process_logs, machine_bom, pm_templates, factory_departments.
--   * private.can_view_work_order / can_write_wo_attachment also check the factory,
--     which covers work_order_events/comments/parts/tracks/attachments/pm_readings
--     and storage objects.
--   * BEFORE INSERT/UPDATE triggers block writes on another factory's machine, which
--     covers every SECURITY DEFINER RPC (they bypass RLS but not triggers).
-- Re-runnable: IF NOT EXISTS / CREATE OR REPLACE / DROP ... IF EXISTS throughout.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. Factories
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.factories (
  code         TEXT PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]{1,29}$'),
  company_code TEXT NOT NULL DEFAULT 'energya',
  name_en      TEXT NOT NULL,
  name_ar      TEXT NOT NULL,
  sort_order   INT  NOT NULL DEFAULT 0,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO public.factories (code, company_code, name_en, name_ar, sort_order) VALUES
  ('power',   'energya', 'Power Factory',   'مصنع الباور',   1),
  ('telecom', 'energya', 'Telecom Factory', 'مصنع التليكوم', 2)
ON CONFLICT (code) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 2. Departments and machines belong to a factory
-- ---------------------------------------------------------------------------
ALTER TABLE public.factory_departments
  ADD COLUMN IF NOT EXISTS factory_code TEXT NOT NULL DEFAULT 'power'
  REFERENCES public.factories(code) ON UPDATE CASCADE;

ALTER TABLE public.machines
  ADD COLUMN IF NOT EXISTS factory_code TEXT NOT NULL DEFAULT 'power'
  REFERENCES public.factories(code) ON UPDATE CASCADE;

CREATE INDEX IF NOT EXISTS idx_factory_departments_factory ON public.factory_departments(factory_code);
CREATE INDEX IF NOT EXISTS idx_machines_factory ON public.machines(factory_code);

-- Existing rows already got 'power' from the column default; make it explicit.
UPDATE public.factory_departments SET factory_code = 'power' WHERE factory_code IS DISTINCT FROM 'power'
  AND code IN ('assembly','ccv','drawing','extrusion','screening','stranding','tapeArmour');

-- A machine's factory is always its department's factory (never set by hand).
CREATE OR REPLACE FUNCTION private.machines_derive_factory()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  SELECT d.factory_code INTO NEW.factory_code
  FROM public.factory_departments d WHERE d.code = NEW.department;
  IF NEW.factory_code IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: unknown department %', NEW.department USING errcode = 'P0001';
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_machines_derive_factory ON public.machines;
CREATE TRIGGER trg_machines_derive_factory
  BEFORE INSERT OR UPDATE OF department, factory_code ON public.machines
  FOR EACH ROW EXECUTE FUNCTION private.machines_derive_factory();

CREATE OR REPLACE FUNCTION private.departments_cascade_factory()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.factory_code IS DISTINCT FROM OLD.factory_code THEN
    UPDATE public.machines SET factory_code = NEW.factory_code WHERE department = NEW.code;
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_departments_cascade_factory ON public.factory_departments;
CREATE TRIGGER trg_departments_cascade_factory
  AFTER UPDATE OF factory_code ON public.factory_departments
  FOR EACH ROW EXECUTE FUNCTION private.departments_cascade_factory();

UPDATE public.machines m SET factory_code = d.factory_code
FROM public.factory_departments d
WHERE d.code = m.department AND m.factory_code IS DISTINCT FROM d.factory_code;

-- ---------------------------------------------------------------------------
-- 3. Explicit factory grants and supervisor machine assignments
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.user_factory_access (
  user_id      UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  factory_code TEXT NOT NULL REFERENCES public.factories(code) ON UPDATE CASCADE,
  granted_by   UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  granted_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, factory_code)
);

CREATE TABLE IF NOT EXISTS public.user_machine_assignments (
  user_id    UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  machine_id TEXT NOT NULL REFERENCES public.machines(id) ON DELETE CASCADE ON UPDATE CASCADE,
  kind       TEXT NOT NULL CHECK (kind IN ('general', 'shift')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, machine_id)
);
CREATE INDEX IF NOT EXISTS idx_uma_machine ON public.user_machine_assignments(machine_id);

-- Every existing user keeps Power access explicitly (documents today's state).
INSERT INTO public.user_factory_access (user_id, factory_code)
SELECT up.id, 'power' FROM public.user_profiles up
ON CONFLICT DO NOTHING;

-- ---------------------------------------------------------------------------
-- 4. Access helpers
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.is_all_factories_role()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.is_admin()
      OR upper(coalesce(private.current_app_role(), '')) IN
         ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER', 'TECHNICIAN', 'MAINTENANCE_TECH');
$$;

CREATE OR REPLACE FUNCTION private.can_access_factory(p_factory text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT p_factory IS NOT NULL AND (
    private.is_all_factories_role()
    OR EXISTS (SELECT 1 FROM public.user_factory_access a
               WHERE a.user_id = auth.uid() AND a.factory_code = p_factory)
    OR EXISTS (SELECT 1 FROM public.user_profiles up
               JOIN public.factory_departments d
                 ON d.code = up.department OR d.code = ANY (up.extra_departments)
               WHERE up.id = auth.uid() AND up.is_active AND d.factory_code = p_factory)
    OR EXISTS (SELECT 1 FROM public.department_delegations dd
               JOIN public.factory_departments d ON d.code = dd.department
               WHERE dd.delegate_user_id = auth.uid() AND dd.revoked_at IS NULL
                 AND now() >= dd.starts_at AND now() < dd.ends_at
                 AND d.factory_code = p_factory)
  );
$$;

CREATE OR REPLACE FUNCTION private.machine_factory(p_machine_id text)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT factory_code FROM public.machines WHERE id = p_machine_id;
$$;

CREATE OR REPLACE FUNCTION private.can_access_machine(p_machine_id text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(private.can_access_factory(private.machine_factory(p_machine_id)), false);
$$;

CREATE OR REPLACE FUNCTION private.can_access_department(p_dept text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(private.can_access_factory(
    (SELECT factory_code FROM public.factory_departments WHERE code = p_dept)), false);
$$;

CREATE OR REPLACE FUNCTION private.can_access_work_order(p_wo_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce((SELECT private.can_access_machine(w.machine_id)
                   FROM public.work_orders w WHERE w.id = p_wo_id), false);
$$;

-- Callable by the apps: which factories can I see?
CREATE OR REPLACE FUNCTION public.rpc_my_factories()
RETURNS TABLE (code text, name_en text, name_ar text, sort_order int)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT f.code, f.name_en, f.name_ar, f.sort_order
  FROM public.factories f
  WHERE auth.uid() IS NOT NULL AND private.can_access_factory(f.code)
  ORDER BY f.sort_order, f.code;
$$;
REVOKE ALL ON FUNCTION public.rpc_my_factories() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_my_factories() TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. Work-order level checks now include the factory
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.can_view_work_order(p_wo_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.work_orders w
    WHERE w.id = p_wo_id
      AND private.can_access_machine(w.machine_id)
      AND (
        upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER')
        OR private.is_maintenance_lead()
        OR private.is_production_side()
        OR (
          upper(coalesce(private.current_app_role(), '')) = 'OPERATOR'
          AND private.machine_department(w.machine_id) = private.current_app_department()
        )
        OR (
          upper(coalesce(private.current_app_role(), '')) IN ('TECHNICIAN', 'MAINTENANCE_TECH')
          AND w.assigned_to_technician_id = auth.uid()
        )
      )
  );
$function$;

CREATE OR REPLACE FUNCTION private.can_write_wo_attachment(p_object_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.work_orders wo
    JOIN public.machines m ON m.id = wo.machine_id
    WHERE wo.id = private.attachment_work_order_id(p_object_name)
      AND private.can_access_factory(m.factory_code)
      AND (
        upper(coalesce(private.current_app_role(), '')) IN
          ('ADMIN', 'PLANT_MANAGER', 'SUPERVISOR', 'MAINTENANCE_SUPERVISOR')
        OR m.department = private.current_app_department()
        OR wo.assigned_to_technician_id = auth.uid()
        OR wo.reported_by = auth.uid()
      )
  );
$function$;

-- ---------------------------------------------------------------------------
-- 6. RESTRICTIVE row-level policies (AND-ed with every existing permissive policy)
-- ---------------------------------------------------------------------------
ALTER TABLE public.factories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_factory_access ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_machine_assignments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS factories_select ON public.factories;
CREATE POLICY factories_select ON public.factories FOR SELECT TO authenticated
  USING (private.can_access_factory(code));
DROP POLICY IF EXISTS factories_admin_write ON public.factories;
CREATE POLICY factories_admin_write ON public.factories FOR ALL TO authenticated
  USING (private.is_admin()) WITH CHECK (private.is_admin());

DROP POLICY IF EXISTS ufa_select ON public.user_factory_access;
CREATE POLICY ufa_select ON public.user_factory_access FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR private.is_admin());
DROP POLICY IF EXISTS ufa_admin_write ON public.user_factory_access;
CREATE POLICY ufa_admin_write ON public.user_factory_access FOR ALL TO authenticated
  USING (private.is_admin()) WITH CHECK (private.is_admin());

DROP POLICY IF EXISTS uma_select ON public.user_machine_assignments;
CREATE POLICY uma_select ON public.user_machine_assignments FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR private.is_admin());
DROP POLICY IF EXISTS uma_admin_write ON public.user_machine_assignments;
CREATE POLICY uma_admin_write ON public.user_machine_assignments FOR ALL TO authenticated
  USING (private.is_admin()) WITH CHECK (private.is_admin());

DROP POLICY IF EXISTS factory_isolation ON public.factory_departments;
CREATE POLICY factory_isolation ON public.factory_departments AS RESTRICTIVE FOR SELECT TO authenticated
  USING (private.can_access_factory(factory_code));

DROP POLICY IF EXISTS factory_isolation ON public.machines;
CREATE POLICY factory_isolation ON public.machines AS RESTRICTIVE FOR SELECT TO authenticated
  USING (private.can_access_factory(factory_code));

DROP POLICY IF EXISTS factory_isolation ON public.work_orders;
CREATE POLICY factory_isolation ON public.work_orders AS RESTRICTIVE FOR ALL TO authenticated
  USING (private.can_access_machine(machine_id)) WITH CHECK (private.can_access_machine(machine_id));

DROP POLICY IF EXISTS factory_isolation ON public.downtime_logs;
CREATE POLICY factory_isolation ON public.downtime_logs AS RESTRICTIVE FOR ALL TO authenticated
  USING (private.can_access_machine(machine_id)) WITH CHECK (private.can_access_machine(machine_id));

DROP POLICY IF EXISTS factory_isolation ON public.machine_process_logs;
CREATE POLICY factory_isolation ON public.machine_process_logs AS RESTRICTIVE FOR ALL TO authenticated
  USING (private.can_access_machine(machine_id)) WITH CHECK (private.can_access_machine(machine_id));

DROP POLICY IF EXISTS factory_isolation ON public.machine_bom;
CREATE POLICY factory_isolation ON public.machine_bom AS RESTRICTIVE FOR ALL TO authenticated
  USING (private.can_access_machine(machine_id)) WITH CHECK (private.can_access_machine(machine_id));

DROP POLICY IF EXISTS factory_isolation ON public.pm_templates;
CREATE POLICY factory_isolation ON public.pm_templates AS RESTRICTIVE FOR ALL TO authenticated
  USING (CASE WHEN machine_id IS NOT NULL THEN private.can_access_machine(machine_id)
              ELSE private.can_access_department(department) END)
  WITH CHECK (CASE WHEN machine_id IS NOT NULL THEN private.can_access_machine(machine_id)
                   ELSE private.can_access_department(department) END);

-- ---------------------------------------------------------------------------
-- 7. Write guards that also bind SECURITY DEFINER RPCs.
--    Only apply to signed-in callers (auth.uid() set); server jobs are unaffected.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_machine_factory()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT private.can_access_machine(NEW.machine_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: machine % belongs to a factory you cannot access', NEW.machine_id
      USING errcode = '42501';
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION private.guard_work_order_factory()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT private.can_access_work_order(NEW.work_order_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: work order belongs to a factory you cannot access'
      USING errcode = '42501';
  END IF;
  RETURN NEW;
END $$;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['work_orders', 'downtime_logs', 'machine_process_logs'] LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_guard_factory ON public.%I', t);
    EXECUTE format('CREATE TRIGGER trg_guard_factory BEFORE INSERT OR UPDATE ON public.%I
                    FOR EACH ROW EXECUTE FUNCTION private.guard_machine_factory()', t);
  END LOOP;
  FOREACH t IN ARRAY ARRAY['work_order_events', 'work_order_comments', 'work_order_parts',
                           'work_order_specialty_tracks', 'work_order_attachments', 'pm_readings'] LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_guard_factory ON public.%I', t);
    EXECUTE format('CREATE TRIGGER trg_guard_factory BEFORE INSERT ON public.%I
                    FOR EACH ROW EXECUTE FUNCTION private.guard_work_order_factory()', t);
  END LOOP;
END $$;

-- ---------------------------------------------------------------------------
-- 8. Machine report RPC: refuse a machine from another factory.
--    (Admin-only rpc_breakdown_report already requires ADMIN, who sees all.)
-- ---------------------------------------------------------------------------
DO $$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public.rpc_machine_period_report(text, timestamptz, timestamptz)'::regprocedure);
  IF position('can_access_machine' IN v_def) = 0 THEN
    v_def := replace(v_def,
      E'  SELECT upper(coalesce(role, \'\')) INTO v_role',
      E'  IF NOT private.can_access_machine(v_machine.id) THEN\n'
      || E'    RAISE EXCEPTION \'FORBIDDEN: machine belongs to a factory you cannot access\' USING errcode = \'42501\';\n'
      || E'  END IF;\n\n'
      || E'  SELECT upper(coalesce(role, \'\')) INTO v_role');
    IF position('can_access_machine' IN v_def) = 0 THEN
      RAISE EXCEPTION 'rpc_machine_period_report patch anchor not found';
    END IF;
    EXECUTE v_def;
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 9. Grants and realtime
-- ---------------------------------------------------------------------------
GRANT SELECT ON public.factories, public.user_factory_access, public.user_machine_assignments TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.factories, public.user_factory_access, public.user_machine_assignments TO authenticated;
REVOKE ALL ON public.factories, public.user_factory_access, public.user_machine_assignments FROM anon;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables
                 WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'factories') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.factories;
  END IF;
END $$;
