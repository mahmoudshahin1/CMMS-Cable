DROP TRIGGER IF EXISTS trg_order_notify ON public.work_orders;
DROP FUNCTION IF EXISTS private.on_order_notify();
DROP FUNCTION IF EXISTS private.notify_order(public.work_orders, text);
DROP FUNCTION IF EXISTS public.rpc_mark_notifications_read(uuid[]);

DO $$ BEGIN
  PERFORM cron.unschedule('cmms-clean-notifications');
EXCEPTION WHEN others THEN
  NULL;
END $$;

DROP TABLE IF EXISTS public.notifications;

NOTIFY pgrst, 'reload schema';
