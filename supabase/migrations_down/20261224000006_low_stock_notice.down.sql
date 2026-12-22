-- Undoes 20261224000006_low_stock_notice.sql. Parts running low show inside the app only.
-- Run it in one transaction: psql -1 -f <this file>

CREATE OR REPLACE FUNCTION private.every_five_minutes() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM private.auto_close_orders();
  PERFORM private.queue_daily_reports();
  -- Once an hour is enough for plans counted in days.
  IF extract(minute FROM now()) < 5 THEN PERFORM private.pm_run(); END IF;
END $$;
DROP FUNCTION IF EXISTS private.tell_low_stock();
ALTER TABLE public.spare_parts DROP COLUMN IF EXISTS low_told_at;
DO $patch$
BEGIN
  EXECUTE replace(pg_get_functiondef((SELECT oid FROM pg_proc WHERE proname = 'rpc_reject_completion' AND pronamespace = 'public'::regnamespace)),
    'IF private.flow_flag(''reviewer_must_differ'') AND v_caller_id', 'IF v_caller_id');
END $patch$;
