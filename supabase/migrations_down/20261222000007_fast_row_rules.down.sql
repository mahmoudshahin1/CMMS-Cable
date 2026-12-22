-- The faster rules give the same access as the old ones, so going back only
-- removes the index. To restore the old wording of the rules, re-run the policy
-- statements of the migrations that first created them.
DROP INDEX IF EXISTS public.idx_work_orders_created_at;
