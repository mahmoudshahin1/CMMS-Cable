-- ==============================================================================
-- 20261204000005_wo_photos_comments.sql
-- Phase 4 (Task 4.1): Work-order photos (work_order_attachments), comments
-- (work_order_comments), rpc_add_work_order_attachment, v_work_order_engagement.
-- ==============================================================================

-- 1. public.work_order_attachments
CREATE TABLE IF NOT EXISTS public.work_order_attachments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  work_order_id UUID NOT NULL REFERENCES public.work_orders(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('photo', 'voice')),
  storage_path TEXT NOT NULL UNIQUE,
  uploaded_by UUID DEFAULT auth.uid(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_wo_attachments_wo_created
  ON public.work_order_attachments (work_order_id, created_at);

ALTER TABLE public.work_order_attachments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Viewers can read work order attachments" ON public.work_order_attachments;
CREATE POLICY "Viewers can read work order attachments"
  ON public.work_order_attachments FOR SELECT TO authenticated
  USING (private.can_view_work_order(work_order_id));

DROP TRIGGER IF EXISTS trg_wo_attachments_immutable ON public.work_order_attachments;
CREATE TRIGGER trg_wo_attachments_immutable
  BEFORE UPDATE OR DELETE ON public.work_order_attachments
  FOR EACH ROW EXECUTE FUNCTION public.guard_audit_immutability();

GRANT SELECT ON public.work_order_attachments TO authenticated;

-- 2. rpc_add_work_order_attachment
CREATE OR REPLACE FUNCTION public.rpc_add_work_order_attachment(
  p_command_id UUID,
  p_wo_id UUID,
  p_storage_path TEXT,
  p_kind TEXT DEFAULT 'photo'
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_existing_cmd JSONB;
  v_clean_path TEXT := NULLIF(BTRIM(COALESCE(p_storage_path, '')), '');
  v_kind TEXT := LOWER(BTRIM(COALESCE(p_kind, '')));
  v_wo_status TEXT;
  v_att_row RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF v_kind NOT IN ('photo', 'voice') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_attachment_kind' USING errcode = 'P0001';
  END IF;

  IF v_clean_path IS NULL OR LEFT(v_clean_path, LENGTH(p_wo_id::TEXT) + 1) <> (p_wo_id::TEXT || '/') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: storage_path_prefix_mismatch' USING errcode = 'P0001';
  END IF;

  IF NOT private.can_write_wo_attachment(v_clean_path) THEN
    RAISE EXCEPTION 'FORBIDDEN: cannot_attach_to_work_order' USING errcode = '42501';
  END IF;

  SELECT status INTO v_wo_status FROM public.work_orders WHERE id = p_wo_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  INSERT INTO public.work_order_attachments (
    work_order_id, kind, storage_path, uploaded_by, created_at
  ) VALUES (
    p_wo_id, v_kind, v_clean_path, v_caller_id, v_server_time
  )
  ON CONFLICT (storage_path) DO NOTHING
  RETURNING * INTO v_att_row;

  IF v_att_row IS NULL THEN
    SELECT * INTO v_att_row
    FROM public.work_order_attachments
    WHERE storage_path = v_clean_path;
  END IF;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'PHOTO_ATTACHED', v_caller_id,
    v_server_time, v_server_time, v_wo_status, v_wo_status,
    jsonb_build_object(
      'attachment_id', v_att_row.id,
      'storage_path', v_clean_path,
      'kind', v_kind
    )
  );

  v_result := to_jsonb(v_att_row);

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ADD_ATTACHMENT', v_caller_id, v_server_time, v_server_time, v_result
  );

  RETURN v_result;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_add_work_order_attachment(UUID, UUID, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_add_work_order_attachment(UUID, UUID, TEXT, TEXT) TO authenticated;

-- 3. public.work_order_comments
CREATE TABLE IF NOT EXISTS public.work_order_comments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  work_order_id UUID NOT NULL REFERENCES public.work_orders(id) ON DELETE CASCADE,
  author_id UUID NOT NULL DEFAULT auth.uid(),
  body TEXT NOT NULL CHECK (char_length(btrim(body)) BETWEEN 1 AND 2000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_wo_comments_wo_created
  ON public.work_order_comments (work_order_id, created_at);

ALTER TABLE public.work_order_comments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Viewers can read work order comments" ON public.work_order_comments;
CREATE POLICY "Viewers can read work order comments"
  ON public.work_order_comments FOR SELECT TO authenticated
  USING (private.can_view_work_order(work_order_id));

DROP POLICY IF EXISTS "Viewers can insert own work order comments" ON public.work_order_comments;
CREATE POLICY "Viewers can insert own work order comments"
  ON public.work_order_comments FOR INSERT TO authenticated
  WITH CHECK (author_id = auth.uid() AND private.can_view_work_order(work_order_id));

DROP TRIGGER IF EXISTS trg_wo_comments_immutable ON public.work_order_comments;
CREATE TRIGGER trg_wo_comments_immutable
  BEFORE UPDATE OR DELETE ON public.work_order_comments
  FOR EACH ROW EXECUTE FUNCTION public.guard_audit_immutability();

GRANT SELECT, INSERT ON public.work_order_comments TO authenticated;

-- 4. View v_work_order_engagement (security_invoker)
CREATE OR REPLACE VIEW public.v_work_order_engagement
WITH (security_invoker = true) AS
SELECT
  wo.id AS work_order_id,
  COALESCE(att.photo_count, 0)::INT AS photo_count,
  COALESCE(cmt.comment_count, 0)::INT AS comment_count
FROM public.work_orders wo
LEFT JOIN (
  SELECT work_order_id, COUNT(*)::INT AS photo_count
  FROM public.work_order_attachments
  WHERE kind = 'photo'
  GROUP BY work_order_id
) att ON att.work_order_id = wo.id
LEFT JOIN (
  SELECT work_order_id, COUNT(*)::INT AS comment_count
  FROM public.work_order_comments
  GROUP BY work_order_id
) cmt ON cmt.work_order_id = wo.id;

GRANT SELECT ON public.v_work_order_engagement TO authenticated;

-- 5. Add both tables to supabase_realtime publication
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'work_order_attachments'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.work_order_attachments;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'work_order_comments'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.work_order_comments;
  END IF;
END $$;

NOTIFY pgrst, 'reload schema';
