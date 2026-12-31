DO $$ BEGIN
  PERFORM cron.unschedule('cmms-whatsapp-answers');
EXCEPTION WHEN others THEN
  NULL;
END $$;

DROP TRIGGER IF EXISTS trg_new_order_whatsapp ON public.work_orders;
DROP FUNCTION IF EXISTS private.on_new_order_whatsapp();

-- Back to notifications only, as 20261231000002 wrote it.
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
    v_kind := 'transferred';
  END IF;
  IF v_kind IS NULL THEN RETURN NULL; END IF;
  BEGIN
    PERFORM private.notify_order(NEW, v_kind);
  EXCEPTION WHEN others THEN
    RAISE WARNING 'notification for order % not written: %', NEW.id, SQLERRM;
  END;
  RETURN NULL;
END $$;

DROP FUNCTION IF EXISTS public.rpc_admin_whatsapp_orders();
DROP FUNCTION IF EXISTS public.rpc_admin_save_whatsapp_orders(jsonb);
DROP FUNCTION IF EXISTS public.rpc_admin_test_whatsapp_order(text);
DROP FUNCTION IF EXISTS private.collect_whatsapp();
DROP FUNCTION IF EXISTS private.whatsapp_order(public.work_orders, text);
DROP FUNCTION IF EXISTS private.whatsapp_send_to(text, text, text[]);
DROP FUNCTION IF EXISTS private.wa_number(text);
DROP TABLE IF EXISTS private.whatsapp_log;
ALTER TABLE private.whatsapp
  DROP COLUMN IF EXISTS orders_enabled,
  DROP COLUMN IF EXISTS order_template,
  DROP COLUMN IF EXISTS extra_numbers;

NOTIFY pgrst, 'reload schema';
