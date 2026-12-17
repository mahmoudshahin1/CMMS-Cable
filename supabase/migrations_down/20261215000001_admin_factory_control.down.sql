-- Rollback for 20261215000001_admin_factory_control.sql
DROP POLICY IF EXISTS machines_admin_insert ON public.machines;
DROP POLICY IF EXISTS machines_admin_update ON public.machines;
DROP POLICY IF EXISTS machines_admin_delete ON public.machines;
REVOKE INSERT, UPDATE, DELETE ON public.machines FROM authenticated;

DROP POLICY IF EXISTS factory_departments_admin_insert ON public.factory_departments;
DROP POLICY IF EXISTS factory_departments_admin_update ON public.factory_departments;
REVOKE INSERT, UPDATE ON public.factory_departments FROM authenticated;

DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['factory_departments', 'app_settings'] LOOP
    IF EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = t
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime DROP TABLE public.%I', t);
    END IF;
  END LOOP;
END;
$$;
