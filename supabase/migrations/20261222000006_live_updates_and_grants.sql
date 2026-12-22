-- 1. Phones listen to several tables on one channel. Realtime refuses the whole
--    channel when one of them is not published, so phones got no live updates
--    at all. Publish every table the apps listen to.
-- 2. Drop the old rpc_confirm_test_run without an outcome. It had no department
--    check, and having both made calls without p_outcome ambiguous.
-- 3. Remove table rights nobody uses. Row rules already blocked them; this is a
--    second lock.

DO $$
DECLARE t TEXT;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    FOREACH t IN ARRAY ARRAY['factory_departments', 'app_settings', 'user_machine_assignments', 'machine_bom'] LOOP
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

DROP FUNCTION IF EXISTS public.rpc_confirm_test_run(UUID, UUID, INT, TEXT, TEXT, TEXT, TIMESTAMPTZ);

REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON ALL TABLES IN SCHEMA public FROM anon;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON ALL TABLES IN SCHEMA public FROM authenticated;

NOTIFY pgrst, 'reload schema';
