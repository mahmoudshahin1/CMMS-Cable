-- Fix #2: Eliminate idempotency race on concurrent duplicate p_command_id across all
-- public.rpc_* functions that read/insert public.work_order_commands.
-- Acquires transaction-scoped advisory lock keyed on hashtext(p_command_id::text)
-- right after BEGIN so concurrent retries serialize and return the committed result.
DO $$
DECLARE
  r RECORD;
  v_def TEXT;
  v_new_def TEXT;
BEGIN
  FOR r IN
    SELECT p.oid, n.nspname, p.proname
    FROM pg_proc p
    JOIN pg_namespace n ON p.pronamespace = n.oid
    WHERE n.nspname = 'public'
      AND p.prokind = 'f'
      AND pg_get_functiondef(p.oid) ILIKE '%work_order_commands%'
      AND pg_get_function_identity_arguments(p.oid) ILIKE '%p_command_id uuid%'
  LOOP
    v_def := pg_get_functiondef(r.oid);
    IF v_def NOT ILIKE '%pg_advisory_xact_lock%' THEN
      v_new_def := regexp_replace(
        v_def,
        E'\\mBEGIN\\M',
        E'BEGIN\n  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));'
      );
      IF v_new_def <> v_def THEN
        EXECUTE v_new_def;
      END IF;
    END IF;
  END LOOP;
END $$;
