-- In-app notifications: a bell on every page and a pop-up, on the phone and the web.
--   new_order    a new fault      -> the supervisors of that trade
--   transferred  handed over      -> the supervisors of the trade it went to
--   came_back    the fault is back -> the supervisors of the trade
--   done         repair finished  -> the department's supervisors and general supervisor, and who reported it
-- Whoever did the thing is not told about it. A notification that cannot be written
-- never stops the report itself.

CREATE TABLE IF NOT EXISTS public.notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('new_order', 'transferred', 'done', 'came_back')),
  work_order_id uuid NOT NULL REFERENCES public.work_orders(id) ON DELETE CASCADE,
  title text NOT NULL,
  body text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now(),
  read_at timestamptz
);
CREATE INDEX IF NOT EXISTS idx_notifications_user ON public.notifications (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notifications_order ON public.notifications (work_order_id);

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notifications FROM anon, authenticated;
GRANT SELECT ON public.notifications TO authenticated;
GRANT ALL ON public.notifications TO service_role;
DROP POLICY IF EXISTS notifications_own ON public.notifications;
CREATE POLICY notifications_own ON public.notifications FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
-- Like the business tables: nothing is read before the first password is changed.
DROP POLICY IF EXISTS block_until_password_changed ON public.notifications;
CREATE POLICY block_until_password_changed ON public.notifications AS RESTRICTIVE FOR ALL TO authenticated
  USING (NOT private.must_change_password()) WITH CHECK (NOT private.must_change_password());

CREATE OR REPLACE FUNCTION public.rpc_mark_notifications_read(p_ids uuid[] DEFAULT NULL)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_count integer;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  -- No ids: everything of mine.
  UPDATE public.notifications SET read_at = now()
  WHERE user_id = auth.uid() AND read_at IS NULL AND (p_ids IS NULL OR id = ANY (p_ids));
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END $$;
REVOKE ALL ON FUNCTION public.rpc_mark_notifications_read(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_mark_notifications_read(uuid[]) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION private.notify_order(p_wo public.work_orders, p_kind text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_trades text[];
  v_to uuid[];
  v_department text;
  v_title text;
BEGIN
  SELECT m.department, m.code || ' · ' || m.name INTO v_department, v_title
  FROM public.machines m WHERE m.id = p_wo.machine_id;

  IF p_kind = 'done' THEN
    SELECT array_agg(u.id) INTO v_to FROM public.user_profiles u
    WHERE u.is_active
      AND ((upper(private.effective_role(u.role)) = 'PRODUCTION_SUPERVISOR' AND private.user_owns_department(u.id, v_department))
           OR u.id = p_wo.reported_by);
  ELSE
    v_trades := CASE p_wo.breakdown_type
                  WHEN 'mechanical_electrical' THEN ARRAY['mechanical', 'electrical']
                  ELSE ARRAY[p_wo.breakdown_type] END;
    SELECT array_agg(u.id) INTO v_to FROM public.user_profiles u
    WHERE u.is_active
      AND upper(private.effective_role(u.role)) IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR')
      -- No speciality on an account means both trades, as for starting a repair.
      AND lower(btrim(coalesce(u.specialty, ''))) = ANY (v_trades || ARRAY['both', '']);
    -- A trade with nobody in it: the engineers hear of it, so no fault goes unannounced.
    IF v_to IS NULL THEN
      SELECT array_agg(u.id) INTO v_to FROM public.user_profiles u
      WHERE u.is_active AND upper(private.effective_role(u.role)) = 'MAINTENANCE_ENGINEER';
    END IF;
  END IF;

  INSERT INTO public.notifications (user_id, kind, work_order_id, title, body)
  SELECT t.id, p_kind, p_wo.id, coalesce(v_title, ''), coalesce(p_wo.title, '')
  FROM unnest(v_to) AS t(id)
  WHERE t.id IS DISTINCT FROM auth.uid();
END $$;

CREATE OR REPLACE FUNCTION private.on_order_notify()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  c_open constant text[] := ARRAY['open', 'assigned', 'inProgress', 'pendingParts'];
  c_done constant text[] := ARRAY['completed', 'verified', 'closed', 'verifiedClosed'];
  v_kind text;
BEGIN
  IF NEW.type NOT IN ('breakdown', 'corrective') THEN
    RETURN NULL;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status = ANY (c_open) THEN v_kind := 'new_order'; END IF;
  ELSIF OLD.status = ANY (c_done) AND NEW.status = ANY (c_open) THEN
    v_kind := 'came_back';
  ELSIF OLD.status = ANY (c_open) AND NEW.status = ANY (c_done) THEN
    v_kind := 'done';
  ELSIF NEW.status = ANY (c_open) AND NEW.breakdown_type IS DISTINCT FROM OLD.breakdown_type
        AND coalesce(OLD.breakdown_type, '') <> 'mechanical_electrical' THEN
    -- Also an order that had no trade yet, handed to one.
    v_kind := 'transferred';
  END IF;
  -- Only "finished" can be told without knowing the trade.
  IF v_kind IS NULL OR (v_kind <> 'done' AND coalesce(NEW.breakdown_type, '') NOT IN ('mechanical', 'electrical', 'mechanical_electrical')) THEN
    RETURN NULL;
  END IF;
  BEGIN
    PERFORM private.notify_order(NEW, v_kind);
  EXCEPTION WHEN others THEN
    RAISE WARNING 'notification for order % not written: %', NEW.id, SQLERRM;
  END;
  RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION private.notify_order(public.work_orders, text), private.on_order_notify() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_order_notify ON public.work_orders;
CREATE TRIGGER trg_order_notify AFTER INSERT OR UPDATE OF status, breakdown_type ON public.work_orders
  FOR EACH ROW EXECUTE FUNCTION private.on_order_notify();

DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'notifications') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
  END IF;
END $$;

DO $$ BEGIN
  PERFORM cron.schedule('cmms-clean-notifications', '40 2 * * *',
    $c$DELETE FROM public.notifications WHERE created_at < now() - interval '30 days'$c$);
EXCEPTION WHEN others THEN
  RAISE WARNING 'pg_cron is not available (%). Old notifications are not cleared by themselves.', SQLERRM;
END $$;

NOTIFY pgrst, 'reload schema';
