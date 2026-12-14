-- Down migration for 20261214000009_command_id_advisory_lock.sql
DO $$
DECLARE
  r RECORD;
  v_def TEXT;
  v_new_def TEXT;
BEGIN
  FOR r IN
    SELECT p.oid
    FROM pg_proc p
    JOIN pg_namespace n ON p.pronamespace = n.oid
    WHERE n.nspname = 'public'
      AND p.prokind = 'f'
      AND pg_get_functiondef(p.oid) ILIKE '%pg_advisory_xact_lock(hashtext(p_command_id::text))%'
  LOOP
    v_def := pg_get_functiondef(r.oid);
    v_new_def := replace(
      v_def,
      E'\n  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));',
      ''
    );
    IF v_new_def <> v_def THEN
      EXECUTE v_new_def;
    END IF;
  END LOOP;
END $$;
