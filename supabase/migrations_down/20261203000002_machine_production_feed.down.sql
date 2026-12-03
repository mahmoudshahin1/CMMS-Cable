-- Roll back the machine production feed. Readings are lost: back up
-- public.machine_process_logs first if they are needed.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication_tables
             WHERE pubname = 'supabase_realtime' AND schemaname = 'public'
               AND tablename = 'machine_process_logs') THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.machine_process_logs;
  END IF;
END $$;
DROP FUNCTION IF EXISTS public.rpc_record_machine_process_log(UUID, TEXT, NUMERIC, NUMERIC, NUMERIC, TEXT);
DROP TABLE IF EXISTS public.machine_process_logs;
ALTER TABLE public.machines DROP COLUMN IF EXISTS design_speed_mpm;
