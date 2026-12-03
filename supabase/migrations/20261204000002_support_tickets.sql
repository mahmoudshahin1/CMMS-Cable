-- =============================================================================
-- Migration: 20261204000002_support_tickets.sql
-- Purpose: Add app_settings (admin contact email) and support_tickets
--          (messages + complaints) with strict RLS, admin update RPC,
--          v_support_inbox view, and realtime publication.
-- =============================================================================

-- 1. app_settings
CREATE TABLE IF NOT EXISTS public.app_settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.app_settings (key, value)
VALUES ('admin_contact_email', 'mahmoud.mohamed@energyacables.com')
ON CONFLICT (key) DO NOTHING;

ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.app_settings FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.app_settings TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.app_settings TO authenticated;

DROP POLICY IF EXISTS app_settings_select_anon ON public.app_settings;
CREATE POLICY app_settings_select_anon ON public.app_settings
  FOR SELECT TO anon
  USING (key = 'admin_contact_email');

DROP POLICY IF EXISTS app_settings_select_auth ON public.app_settings;
CREATE POLICY app_settings_select_auth ON public.app_settings
  FOR SELECT TO authenticated
  USING (key = 'admin_contact_email' OR private.is_admin());

DROP POLICY IF EXISTS app_settings_admin_write ON public.app_settings;
CREATE POLICY app_settings_admin_write ON public.app_settings
  FOR ALL TO authenticated
  USING (private.is_admin())
  WITH CHECK (private.is_admin());

-- 2. support_tickets
CREATE TABLE IF NOT EXISTS public.support_tickets (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  kind TEXT NOT NULL CHECK (kind IN ('message', 'complaint')),
  category TEXT NULL CHECK (
    category IS NULL
    OR category IN ('app', 'equipment', 'safety', 'work_environment', 'colleague', 'other')
  ),
  subject TEXT NOT NULL CHECK (char_length(trim(subject)) BETWEEN 3 AND 120),
  body TEXT NOT NULL CHECK (char_length(trim(body)) BETWEEN 1 AND 4000),
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'in_review', 'resolved', 'closed')),
  created_by UUID NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  admin_reply TEXT NULL CHECK (admin_reply IS NULL OR char_length(admin_reply) <= 4000),
  replied_by UUID NULL REFERENCES auth.users(id),
  replied_at TIMESTAMPTZ NULL,
  CONSTRAINT support_tickets_complaint_requires_category
    CHECK (kind <> 'complaint' OR category IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS idx_support_tickets_created_by
  ON public.support_tickets (created_by, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_support_tickets_status_created_at
  ON public.support_tickets (status, created_at DESC);

ALTER TABLE public.support_tickets ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.support_tickets FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON public.support_tickets TO authenticated;

DROP POLICY IF EXISTS support_tickets_select ON public.support_tickets;
CREATE POLICY support_tickets_select ON public.support_tickets
  FOR SELECT TO authenticated
  USING (created_by = auth.uid() OR private.is_admin());

DROP POLICY IF EXISTS support_tickets_insert ON public.support_tickets;
CREATE POLICY support_tickets_insert ON public.support_tickets
  FOR INSERT TO authenticated
  WITH CHECK (
    created_by = auth.uid()
    AND status = 'open'
    AND admin_reply IS NULL
    AND replied_by IS NULL
    AND replied_at IS NULL
  );

-- 3. Admin update RPC
CREATE OR REPLACE FUNCTION public.rpc_admin_update_ticket(
  p_id UUID,
  p_status TEXT,
  p_reply TEXT DEFAULT NULL
) RETURNS public.support_tickets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_reply TEXT := NULLIF(TRIM(COALESCE(p_reply, '')), '');
  v_now TIMESTAMPTZ := NOW();
  v_row public.support_tickets;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  IF NOT private.is_admin() THEN
    RAISE EXCEPTION 'FORBIDDEN: Only admins can update support tickets' USING errcode = '42501';
  END IF;

  IF p_status NOT IN ('open', 'in_review', 'resolved', 'closed') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: Invalid ticket status %', p_status USING errcode = 'P0001';
  END IF;

  UPDATE public.support_tickets
  SET status = p_status,
      updated_at = v_now,
      admin_reply = CASE WHEN v_reply IS NOT NULL THEN v_reply ELSE admin_reply END,
      replied_by = CASE WHEN v_reply IS NOT NULL THEN v_caller_id ELSE replied_by END,
      replied_at = CASE WHEN v_reply IS NOT NULL THEN v_now ELSE replied_at END
  WHERE id = p_id
  RETURNING * INTO v_row;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Support ticket % not found', p_id USING errcode = 'P0002';
  END IF;

  RETURN v_row;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_admin_update_ticket(UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_admin_update_ticket(UUID, TEXT, TEXT) TO authenticated;

-- 4. View v_support_inbox
CREATE OR REPLACE VIEW public.v_support_inbox
WITH (security_invoker = true) AS
SELECT
  t.id,
  t.kind,
  t.category,
  t.subject,
  t.body,
  t.status,
  t.created_by,
  t.created_at,
  t.updated_at,
  t.admin_reply,
  t.replied_by,
  t.replied_at,
  up.full_name,
  up.role,
  up.department
FROM public.support_tickets t
LEFT JOIN public.user_profiles up ON up.id = t.created_by;

REVOKE ALL ON public.v_support_inbox FROM PUBLIC, anon;
GRANT SELECT ON public.v_support_inbox TO authenticated;

-- 5. Realtime publication
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (
       SELECT 1 FROM pg_publication_tables
       WHERE pubname = 'supabase_realtime'
         AND schemaname = 'public'
         AND tablename = 'support_tickets'
     ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.support_tickets;
  END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';
