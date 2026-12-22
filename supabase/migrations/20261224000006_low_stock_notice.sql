-- Tells the admin, by e-mail and WhatsApp, when parts start to run out.
-- One message for everything that became low since the last one, however many parts a file changed.
-- Inside the app the menu, the store page and the admin page show it at once, with or without this.

ALTER TABLE public.spare_parts ADD COLUMN IF NOT EXISTS low_told_at TIMESTAMPTZ;   -- the last message about it
-- What is already low today is on the page; the messages start from now.
UPDATE public.spare_parts SET low_told_at = now() WHERE low_since IS NOT NULL AND low_told_at IS NULL;

CREATE OR REPLACE FUNCTION private.tell_low_stock() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_how jsonb := coalesce(private.setting('admin_notify')::jsonb, '{}');
  v_email text := private.setting('admin_contact_email');
  v_lines jsonb;
  v_names text;
  v_n int;
  v_told boolean := false;
BEGIN
  SELECT count(*),
         jsonb_agg(jsonb_build_array(part_code, name || ' - الموجود ' || trim_scale(quantity_on_hand) || ' وأقل كمية ' || trim_scale(reorder_level)) ORDER BY is_critical DESC, quantity_on_hand, name) FILTER (WHERE rn <= 40),
         string_agg(name || ' (' || trim_scale(quantity_on_hand) || ')', '، ' ORDER BY is_critical DESC, quantity_on_hand, name) FILTER (WHERE rn <= 5)
  INTO v_n, v_lines, v_names
  FROM (SELECT *, row_number() OVER (ORDER BY is_critical DESC, quantity_on_hand, name) AS rn
        FROM public.spare_parts WHERE is_active AND low_since IS NOT NULL AND (low_told_at IS NULL OR low_told_at < low_since)) p;
  IF v_n = 0 THEN RETURN; END IF;

  BEGIN
    IF (v_how ->> 'email')::boolean AND coalesce(v_email, '') LIKE '%@%' AND (SELECT host <> '' FROM private.mail_server) THEN
      INSERT INTO public.report_mails (day, kind, to_email, notice) VALUES ((now() AT TIME ZONE 'Africa/Cairo')::date, 'notice', v_email, jsonb_build_object(
        'subject', v_n || ' قطعة غيار قربت تخلص', 'heading', 'قطع غيار قربت تخلص', 'button', 'افتح المخزن',
        'lines', v_lines || CASE WHEN v_n > 40 THEN jsonb_build_array(jsonb_build_array('+', (v_n - 40) || ' قطعة كمان على صفحة المخزن')) ELSE '[]' END));
      PERFORM private.wake_mail_sender();
      v_told := true;
    END IF;
  EXCEPTION WHEN others THEN RAISE WARNING 'low stock mail: %', SQLERRM; END;
  BEGIN
    IF (v_how ->> 'whatsapp')::boolean AND EXISTS (SELECT 1 FROM private.whatsapp WHERE token_id IS NOT NULL) THEN
      PERFORM private.whatsapp_send('المخزن', v_n || ' قطعة قربت تخلص: ' || v_names);
      v_told := true;
    END IF;
  EXCEPTION WHEN others THEN RAISE WARNING 'low stock whatsapp: %', SQLERRM; END;

  -- With neither switched on yet, the first message after that will carry them.
  IF v_told THEN
    UPDATE public.spare_parts SET low_told_at = now() WHERE is_active AND low_since IS NOT NULL AND (low_told_at IS NULL OR low_told_at < low_since);
  END IF;
END $$;
REVOKE ALL ON FUNCTION private.tell_low_stock() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.every_five_minutes() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM private.auto_close_orders();
  PERFORM private.queue_daily_reports();
  PERFORM private.tell_low_stock();
  -- Once an hour is enough for plans counted in days.
  IF extract(minute FROM now()) < 5 THEN PERFORM private.pm_run(); END IF;
END $$;

-- Sending a repair back follows the same switch as closing it: when the admin lets people
-- review their own work, they may also send it back.
DO $patch$
DECLARE
  v_def text := pg_get_functiondef((SELECT oid FROM pg_proc WHERE proname = 'rpc_reject_completion' AND pronamespace = 'public'::regnamespace));
BEGIN
  IF v_def LIKE '%flow_flag(''reviewer_must_differ'')%' THEN RETURN; END IF;
  IF position('IF v_caller_id = v_current_wo.assigned_to_technician_id THEN' IN v_def) = 0 THEN
    RAISE EXCEPTION 'rpc_reject_completion is not the version this file expects';
  END IF;
  EXECUTE replace(v_def, 'IF v_caller_id = v_current_wo.assigned_to_technician_id THEN',
    'IF private.flow_flag(''reviewer_must_differ'') AND v_caller_id = v_current_wo.assigned_to_technician_id THEN');
END $patch$;
