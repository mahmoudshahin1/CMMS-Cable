-- =============================================================================
-- Migration: 20261215000001_admin_factory_control.sql
-- Purpose: Let the ADMIN manage the factory catalog from the web control panel:
--   * add / rename / edit / delete machines (identity fields only; live status
--     and speed stay owned by the SECURITY DEFINER RPCs)
--   * add / rename departments
--   * system settings (app_settings) already admin-writable
-- and publish departments + settings on realtime so every open screen updates.
-- =============================================================================

-- 1. machines: admin-only writes on identity columns.
GRANT INSERT (id, code, name, department, sub_category, design_speed_mpm) ON public.machines TO authenticated;
GRANT UPDATE (code, name, department, sub_category, design_speed_mpm) ON public.machines TO authenticated;
GRANT DELETE ON public.machines TO authenticated;

DROP POLICY IF EXISTS machines_admin_insert ON public.machines;
CREATE POLICY machines_admin_insert ON public.machines
  FOR INSERT TO authenticated
  WITH CHECK (private.is_admin() AND code ~ '^[A-Za-z0-9][A-Za-z0-9_.-]{0,39}$' AND length(btrim(name)) > 0);

DROP POLICY IF EXISTS machines_admin_update ON public.machines;
CREATE POLICY machines_admin_update ON public.machines
  FOR UPDATE TO authenticated
  USING (private.is_admin())
  WITH CHECK (private.is_admin() AND code ~ '^[A-Za-z0-9][A-Za-z0-9_.-]{0,39}$' AND length(btrim(name)) > 0);

DROP POLICY IF EXISTS machines_admin_delete ON public.machines;
CREATE POLICY machines_admin_delete ON public.machines
  FOR DELETE TO authenticated
  USING (private.is_admin());

-- 2. factory_departments: admin can add and rename (codes are referenced, never edited here).
GRANT INSERT (code, name_en, name_ar) ON public.factory_departments TO authenticated;
GRANT UPDATE (name_en, name_ar) ON public.factory_departments TO authenticated;

DROP POLICY IF EXISTS factory_departments_admin_insert ON public.factory_departments;
CREATE POLICY factory_departments_admin_insert ON public.factory_departments
  FOR INSERT TO authenticated
  WITH CHECK (private.is_admin() AND code ~ '^[a-z][A-Za-z0-9_]{1,39}$');

DROP POLICY IF EXISTS factory_departments_admin_update ON public.factory_departments;
CREATE POLICY factory_departments_admin_update ON public.factory_departments
  FOR UPDATE TO authenticated
  USING (private.is_admin())
  WITH CHECK (private.is_admin());

-- 3. realtime: departments and settings join machines on the publication.
ALTER TABLE public.factory_departments REPLICA IDENTITY FULL;
ALTER TABLE public.app_settings REPLICA IDENTITY FULL;

DO $$
DECLARE t TEXT;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    FOREACH t IN ARRAY ARRAY['factory_departments', 'app_settings'] LOOP
      IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = t
      ) THEN
        EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
      END IF;
    END LOOP;
  END IF;
END;
$$;
