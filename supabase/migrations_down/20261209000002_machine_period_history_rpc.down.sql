-- Down migration for 20261209000002_machine_period_history_rpc.sql

DROP FUNCTION IF EXISTS public.rpc_machine_period_report(TEXT, TIMESTAMPTZ, TIMESTAMPTZ);

NOTIFY pgrst, 'reload schema';
