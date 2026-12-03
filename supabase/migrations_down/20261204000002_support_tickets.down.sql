-- =============================================================================
-- Down Migration: 20261204000002_support_tickets.down.sql
-- =============================================================================

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'support_tickets'
  ) THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.support_tickets;
  END IF;
END;
$$;

DROP VIEW IF EXISTS public.v_support_inbox;
DROP FUNCTION IF EXISTS public.rpc_admin_update_ticket(UUID, TEXT, TEXT);
DROP TABLE IF EXISTS public.support_tickets;
DROP TABLE IF EXISTS public.app_settings;

NOTIFY pgrst, 'reload schema';
