-- Down migration for 20261204000005_wo_photos_comments.sql
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'work_order_comments'
  ) THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.work_order_comments;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'work_order_attachments'
  ) THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.work_order_attachments;
  END IF;
END $$;

DROP VIEW IF EXISTS public.v_work_order_engagement;
DROP FUNCTION IF EXISTS public.rpc_add_work_order_attachment(UUID, UUID, TEXT, TEXT);
DROP TABLE IF EXISTS public.work_order_comments;
DROP TABLE IF EXISTS public.work_order_attachments;

NOTIFY pgrst, 'reload schema';
