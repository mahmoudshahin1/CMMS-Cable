-- rpc_acknowledge_work_order: match the other work-order RPCs, which anon cannot execute.
-- (Supabase default privileges grant EXECUTE to anon explicitly, so REVOKE ... FROM PUBLIC is not enough.)
REVOKE EXECUTE ON FUNCTION public.rpc_acknowledge_work_order(UUID, UUID, TIMESTAMPTZ) FROM anon;
