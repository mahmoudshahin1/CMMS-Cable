DROP FUNCTION IF EXISTS public.rpc_poll_notifications(text);
DROP FUNCTION IF EXISTS public.rpc_unwatch_device(text);
DROP FUNCTION IF EXISTS public.rpc_watch_device(text, timestamptz);
DROP FUNCTION IF EXISTS private.watch_hash(text);
DROP TABLE IF EXISTS private.phone_watch;

NOTIFY pgrst, 'reload schema';
