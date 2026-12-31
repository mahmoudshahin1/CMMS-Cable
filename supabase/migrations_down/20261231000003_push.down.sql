DO $$ BEGIN
  PERFORM cron.unschedule('cmms-push-retry');
EXCEPTION WHEN others THEN
  NULL;
END $$;

DROP TRIGGER IF EXISTS trg_notification_push ON public.notifications;
DROP FUNCTION IF EXISTS private.on_notification_push();
DROP FUNCTION IF EXISTS private.retry_push();
DROP FUNCTION IF EXISTS private.wake_push();
DROP FUNCTION IF EXISTS public.rpc_admin_push();
DROP FUNCTION IF EXISTS public.rpc_admin_save_push(jsonb);
DROP FUNCTION IF EXISTS public.rpc_admin_test_push();
DROP FUNCTION IF EXISTS public.push_take(text, boolean);
DROP FUNCTION IF EXISTS public.push_done(text, uuid[], text[], text);
DROP FUNCTION IF EXISTS private.last_shift_change(timestamptz);
DROP FUNCTION IF EXISTS public.rpc_register_device(text, text);

DELETE FROM vault.secrets WHERE id IN (SELECT account_id FROM private.push);
DROP TABLE IF EXISTS private.push;
DROP INDEX IF EXISTS public.idx_notifications_unpushed;
ALTER TABLE public.notifications
  DROP COLUMN IF EXISTS pushed_at,
  DROP COLUMN IF EXISTS push_attempts,
  DROP COLUMN IF EXISTS push_claimed_at;

NOTIFY pgrst, 'reload schema';
