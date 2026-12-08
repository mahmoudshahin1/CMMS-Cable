-- Down migration for 20261208000003_breakdown_report_rpc.sql

DROP FUNCTION IF EXISTS public.rpc_breakdown_report(TIMESTAMPTZ, TIMESTAMPTZ, TEXT);
NOTIFY pgrst, 'reload schema';
