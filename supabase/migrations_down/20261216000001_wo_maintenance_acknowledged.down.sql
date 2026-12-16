DROP FUNCTION IF EXISTS public.rpc_acknowledge_work_order(UUID, UUID, TIMESTAMPTZ);
DROP INDEX IF EXISTS public.idx_work_orders_unacknowledged;
ALTER TABLE public.work_orders
  DROP COLUMN IF EXISTS acknowledged_by,
  DROP COLUMN IF EXISTS acknowledged_at;
