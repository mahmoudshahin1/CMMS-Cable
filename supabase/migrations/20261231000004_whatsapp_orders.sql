-- WhatsApp about faults, through the company's Meta account that the admin page already holds.
--   * a new fault, one handed over and one that came back go to the same people the bell
--     tells, when they have a phone number; plus any numbers the admin adds;
--   * off until the admin switches it on;
--   * every message is logged with what Meta answered. A failed message never stops a report.

ALTER TABLE private.whatsapp
  ADD COLUMN IF NOT EXISTS orders_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS order_template text NOT NULL DEFAULT 'cmms_new_breakdown',
  ADD COLUMN IF NOT EXISTS extra_numbers text[] NOT NULL DEFAULT '{}';

CREATE TABLE IF NOT EXISTS private.whatsapp_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  created_at timestamptz NOT NULL DEFAULT now(),
  to_number text NOT NULL,
  kind text NOT NULL,
  work_order_id uuid,
  machine text NOT NULL DEFAULT '',
  request_id bigint,
  status integer,                -- Meta's HTTP answer, once known
  error text NOT NULL DEFAULT ''
);
REVOKE ALL ON private.whatsapp_log FROM PUBLIC, anon, authenticated;

-- A mobile as Meta wants it: country code, digits only. NULL if it cannot be one.
-- Arabic digits count; an Egyptian mobile is recognised also without its leading zero
-- (a spreadsheet drops it), or written as +20 010...
CREATE OR REPLACE FUNCTION private.wa_number(p_text text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT CASE WHEN n ~ '^[1-9][0-9]{7,14}$' THEN n END
  FROM (SELECT CASE WHEN d ~ '^01[0-9]{9}$' THEN '2' || d
                    WHEN d ~ '^1[0125][0-9]{8}$' THEN '20' || d
                    WHEN d ~ '^2001[0-9]{9}$' THEN '20' || substr(d, 4)
                    ELSE d END AS n
        FROM (SELECT regexp_replace(regexp_replace(
                translate(coalesce(p_text, ''), '٩٨٧٦٥٤٣٢١٠۹۸۷۶۵۴۳۲۱۰', '98765432109876543210'),
                '[^0-9]', '', 'g'), '^00', '') AS d) x) y
$$;

-- One templated message. Returns the request's number, or NULL when WhatsApp is not set up.
CREATE OR REPLACE FUNCTION private.whatsapp_send_to(p_to text, p_template text, p_params text[])
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v private.whatsapp;
  v_token text;
BEGIN
  SELECT * INTO v FROM private.whatsapp;
  v_token := (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE id = v.token_id);
  IF v.phone_id = '' OR coalesce(v_token, '') = '' OR private.wa_number(p_to) IS NULL THEN RETURN NULL; END IF;
  RETURN net.http_post(url := v.api_url || '/' || v.phone_id || '/messages', timeout_milliseconds := 15000,
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_token),
    body := jsonb_build_object('messaging_product', 'whatsapp', 'to', private.wa_number(p_to), 'type', 'template',
      'template', jsonb_build_object('name', p_template, 'language', jsonb_build_object('code', v.language),
        'components', jsonb_build_array(jsonb_build_object('type', 'body', 'parameters',
          (SELECT jsonb_agg(jsonb_build_object('type', 'text', 'text',
                    coalesce(nullif(left(btrim(regexp_replace(p, '\s+', ' ', 'g')), 200), ''), '-')) ORDER BY i)
           FROM unnest(p_params) WITH ORDINALITY AS t(p, i)))))));
END $$;

-- The order's five blanks: machine, department, trade, who reported it, when.
CREATE OR REPLACE FUNCTION private.whatsapp_order(p_wo public.work_orders, p_kind text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v private.whatsapp;
  v_machine text;
  v_department text;
  v_params text[];
  v_to text;
  v_request bigint;
  v_when timestamptz := now();
BEGIN
  SELECT * INTO v FROM private.whatsapp;
  IF NOT v.orders_enabled OR p_kind NOT IN ('new_order', 'transferred', 'came_back') THEN RETURN; END IF;
  SELECT m.code || ' ' || m.name, coalesce(d.name_ar, m.department, '') INTO v_machine, v_department
  FROM public.machines m LEFT JOIN public.factory_departments d ON d.code = m.department
  WHERE m.id = p_wo.machine_id;
  -- When the machine failed (a report written offline arrives later); when it came back.
  IF p_kind <> 'came_back' THEN
    v_when := least(now(), coalesce((SELECT min(e.occurred_at) FROM public.work_order_events e
                                     WHERE e.work_order_id = p_wo.id AND e.event_type = 'REPORTED'), p_wo.created_at));
  END IF;
  v_params := ARRAY[
    v_machine, v_department,
    CASE p_wo.breakdown_type WHEN 'electrical' THEN 'كهربا' WHEN 'mechanical' THEN 'ميكانيكا' ELSE 'صيانة' END
      || CASE p_kind WHEN 'transferred' THEN ' (محوّل)' WHEN 'came_back' THEN ' (العطل رجع)' ELSE '' END,
    coalesce((SELECT full_name FROM public.user_profiles WHERE id = p_wo.reported_by), '-'),
    to_char(v_when AT TIME ZONE 'Africa/Cairo', 'HH24:MI DD/MM')];
  -- Those the bell has just told (in this same transaction), and the admin's numbers.
  FOR v_to IN
    SELECT DISTINCT private.wa_number(x.phone) FROM (
      SELECT c.phone FROM public.notifications n JOIN public.user_contacts c ON c.user_id = n.user_id
      WHERE n.work_order_id = p_wo.id AND n.kind = p_kind AND n.created_at = now()
      UNION ALL
      SELECT unnest(v.extra_numbers)) x
    WHERE private.wa_number(x.phone) IS NOT NULL
  LOOP
    v_request := private.whatsapp_send_to(v_to, v.order_template, v_params);
    IF v_request IS NULL THEN RETURN; END IF;
    INSERT INTO private.whatsapp_log (to_number, kind, work_order_id, machine, request_id)
    VALUES (v_to, p_kind, p_wo.id, v_machine, v_request);
  END LOOP;
END $$;
REVOKE ALL ON FUNCTION private.wa_number(text), private.whatsapp_send_to(text, text, text[]), private.whatsapp_order(public.work_orders, text) FROM PUBLIC, anon, authenticated;

-- As before, and then WhatsApp; each on its own so that one failing does not lose the other.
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
  IF v_kind IS NULL THEN RETURN NULL; END IF;
  BEGIN
    PERFORM private.notify_order(NEW, v_kind);
  EXCEPTION WHEN others THEN
    RAISE WARNING 'notification for order % not written: %', NEW.id, SQLERRM;
  END;
  -- A new fault's message waits for the end of the transaction (below).
  IF v_kind = 'new_order' THEN RETURN NULL; END IF;
  BEGIN
    PERFORM private.whatsapp_order(NEW, v_kind);
  EXCEPTION WHEN others THEN
    RAISE WARNING 'whatsapp for order % not sent: %', NEW.id, SQLERRM;
  END;
  RETURN NULL;
END $$;

-- At commit, so that the report's own time (written just after the order) is there.
CREATE OR REPLACE FUNCTION private.on_new_order_whatsapp()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  BEGIN
    PERFORM private.whatsapp_order(NEW, 'new_order');
  EXCEPTION WHEN others THEN
    RAISE WARNING 'whatsapp for order % not sent: %', NEW.id, SQLERRM;
  END;
  RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION private.on_new_order_whatsapp() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_new_order_whatsapp ON public.work_orders;
CREATE CONSTRAINT TRIGGER trg_new_order_whatsapp AFTER INSERT ON public.work_orders
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
  WHEN (NEW.type IN ('breakdown', 'corrective') AND NEW.status IN ('open', 'assigned', 'inProgress', 'pendingParts'))
  EXECUTE FUNCTION private.on_new_order_whatsapp();

-- Meta's answers stay only a few hours in net; copy them into the log.
-- plpgsql, so that a server without pg_net can still take the update (nothing is sent there).
CREATE OR REPLACE FUNCTION private.collect_whatsapp()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  UPDATE private.whatsapp_log l SET status = coalesce(r.status_code, 0),
    error = CASE WHEN coalesce(r.status_code, 0) BETWEEN 200 AND 299 THEN ''
                 ELSE left(coalesce(nullif(r.error_msg, ''), nullif(r.content, ''), 'HTTP ' || coalesce(r.status_code, 0)), 300) END
  FROM net._http_response r WHERE r.id = l.request_id AND l.status IS NULL;
  DELETE FROM private.whatsapp_log WHERE created_at < now() - interval '30 days';
END $$;
REVOKE ALL ON FUNCTION private.collect_whatsapp() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.rpc_admin_whatsapp_orders()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NOT private.is_admin() OR private.must_change_password() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.collect_whatsapp();
  RETURN (SELECT jsonb_build_object('ready', v.phone_id <> '' AND v.token_id IS NOT NULL, 'enabled', v.orders_enabled, 'template', v.order_template, 'numbers', to_jsonb(v.extra_numbers),
      -- The maintenance leads are who hears of faults; those without a number are listed to be filled in.
      'without_phone', (SELECT coalesce(jsonb_agg(u.full_name ORDER BY u.full_name), '[]') FROM public.user_profiles u
         LEFT JOIN public.user_contacts c ON c.user_id = u.id
         WHERE u.is_active AND upper(private.effective_role(u.role)) IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR')
           AND private.wa_number(c.phone) IS NULL),
      'log', (SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY t.id DESC), '[]') FROM
         (SELECT id, created_at, to_number, kind, machine, status, error FROM private.whatsapp_log ORDER BY id DESC LIMIT 30) t))
    FROM private.whatsapp v);
END $$;

-- p: enabled, template, numbers (an array of extra mobiles).
CREATE OR REPLACE FUNCTION public.rpc_admin_save_whatsapp_orders(p jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_numbers text[];
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF coalesce(p ->> 'template', '') !~ '^[a-z0-9_]{1,100}$' THEN RAISE EXCEPTION 'VALIDATION: whatsapp' USING ERRCODE = '22023'; END IF;
  SELECT coalesce(array_agg(private.wa_number(x)), '{}') INTO v_numbers
  FROM jsonb_array_elements_text(coalesce(p -> 'numbers', '[]')) x WHERE btrim(x) <> '';
  IF array_position(v_numbers, NULL) IS NOT NULL OR cardinality(v_numbers) > 20 THEN
    RAISE EXCEPTION 'VALIDATION: phone' USING ERRCODE = '22023';
  END IF;
  UPDATE private.whatsapp SET orders_enabled = coalesce((p ->> 'enabled')::boolean, false), order_template = p ->> 'template', extra_numbers = v_numbers WHERE one;
  PERFORM private.admin_log(auth.uid(), 'whatsapp.orders', NULL, jsonb_build_object('enabled', p -> 'enabled', 'numbers', cardinality(v_numbers)));
END $$;

-- A sample fault to one number, to see the template arrive.
CREATE OR REPLACE FUNCTION public.rpc_admin_test_whatsapp_order(p_to text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_to text := private.wa_number(p_to);
  v_request bigint;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF v_to IS NULL THEN RAISE EXCEPTION 'VALIDATION: phone' USING ERRCODE = '22023'; END IF;
  v_request := private.whatsapp_send_to(v_to, (SELECT order_template FROM private.whatsapp),
    ARRAY['تجربة', 'تجربة', 'ميكانيكا', 'الأدمن', to_char(now() AT TIME ZONE 'Africa/Cairo', 'HH24:MI DD/MM')]);
  IF v_request IS NULL THEN RAISE EXCEPTION 'VALIDATION: whatsapp_missing' USING ERRCODE = '22023'; END IF;
  INSERT INTO private.whatsapp_log (to_number, kind, machine, request_id) VALUES (v_to, 'test', 'تجربة', v_request);
END $$;
REVOKE ALL ON FUNCTION public.rpc_admin_whatsapp_orders(), public.rpc_admin_save_whatsapp_orders(jsonb), public.rpc_admin_test_whatsapp_order(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_admin_whatsapp_orders(), public.rpc_admin_save_whatsapp_orders(jsonb), public.rpc_admin_test_whatsapp_order(text) TO authenticated;

DO $$ BEGIN
  PERFORM cron.schedule('cmms-whatsapp-answers', '*/10 * * * *', 'SELECT private.collect_whatsapp()');
EXCEPTION WHEN others THEN
  RAISE WARNING 'pg_cron is not available (%). Meta''s answers are read when the admin opens the page.', SQLERRM;
END $$;

NOTIFY pgrst, 'reload schema';
