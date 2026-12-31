-- WhatsApp about faults, against a stand-in: what would be sent is read from net._sent.
-- Run on a THROWAWAY database whose net functions only record (never one that can reach Meta).
--   psql -v ON_ERROR_STOP=1 -f deploy/factory/tests/sql/whatsapp_test.sql
BEGIN;
INSERT INTO auth.users (id, email)
SELECT format('e0000000-0000-0000-0000-00000000000%s', n)::uuid, format('w%s@test.local', n) FROM generate_series(1, 4) n;
INSERT INTO public.user_profiles (id, full_name, role, department, specialty) VALUES
  ('e0000000-0000-0000-0000-000000000001', 'W production', 'PRODUCTION_SUPERVISOR', 'drawing', NULL),
  ('e0000000-0000-0000-0000-000000000002', 'W mechanical', 'MAINTENANCE_SUPERVISOR', NULL, 'mechanical'),
  ('e0000000-0000-0000-0000-000000000003', 'W no phone', 'MAINTENANCE_SUPERVISOR', NULL, 'mechanical'),
  ('e0000000-0000-0000-0000-000000000004', 'W admin', 'ADMIN', NULL, NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, department = EXCLUDED.department, specialty = EXCLUDED.specialty;
INSERT INTO public.user_contacts (user_id, phone) VALUES ('e0000000-0000-0000-0000-000000000002', '0100 000 0001')
ON CONFLICT (user_id) DO UPDATE SET phone = EXCLUDED.phone;

CREATE FUNCTION pg_temp.act_as(p_user int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', format('{"sub":"e0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p_user), true)
$$;
CREATE FUNCTION pg_temp.ok(p_what text, p_ok boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok IS NOT TRUE THEN RAISE EXCEPTION 'FAIL: %', p_what; END IF;
  RAISE NOTICE 'ok: %', p_what;
END $$;
CREATE FUNCTION pg_temp.refusal(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE p_sql;
  RETURN 'accepted';
EXCEPTION WHEN others THEN
  RETURN SQLSTATE;
END $$;

DO $$
DECLARE
  v_machine text := (SELECT min(id) FROM public.machines WHERE department = 'drawing');
  v_wo uuid := gen_random_uuid();
  v_body jsonb;
BEGIN
  UPDATE public.user_profiles SET must_change_password = false WHERE id::text LIKE 'e0000000-%';
  PERFORM pg_temp.ok('numbers are written as Meta wants them',
    private.wa_number('0100 000 0001') = '201000000001' AND private.wa_number('+20 100 000 0001') = '201000000001'
    AND private.wa_number('0020-100-000-0001') = '201000000001' AND private.wa_number('123') IS NULL
    AND private.wa_number('1000000001') = '201000000001' AND private.wa_number('+20 0100 000 0001') = '201000000001'
    AND private.wa_number('٠١٠٠٠٠٠٠٠٠١') = '201000000001' AND private.wa_number('+1 212 555 0100') = '12125550100');

  -- A made-up account: nothing here can reach Meta.
  UPDATE private.whatsapp SET api_url = 'http://meta.invalid', phone_id = '1', token_id = vault.create_secret('test-token');
  DELETE FROM net._sent WHERE true;
  PERFORM pg_temp.act_as(1);
  PERFORM public.rpc_create_work_order(gen_random_uuid(), gen_random_uuid(), 'W off', '', v_machine, 'breakdown', 'high',
                                       p_breakdown_type => 'mechanical');
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
  PERFORM pg_temp.ok('nothing is sent until the admin switches it on', NOT EXISTS (SELECT 1 FROM net._sent WHERE url LIKE 'http://meta.invalid%'));

  PERFORM pg_temp.act_as(4);
  PERFORM pg_temp.ok('a bad number is refused',
    pg_temp.refusal($q$SELECT public.rpc_admin_save_whatsapp_orders('{"enabled":true,"template":"cmms_new_breakdown","numbers":["12"]}')$q$) = '22023');
  PERFORM public.rpc_admin_save_whatsapp_orders('{"enabled":true,"template":"cmms_new_breakdown","numbers":["01000000009","0100 000 0001"]}');
  PERFORM pg_temp.act_as(1);
  -- Written five hours ago on a phone that was out of reach.
  PERFORM public.rpc_create_work_order(gen_random_uuid(), v_wo, 'W on', '', v_machine, 'breakdown', 'high',
                                       p_occurred_at => now() - interval '5 hours', p_breakdown_type => 'mechanical');
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
  PERFORM pg_temp.ok('the trade''s phones and the extra numbers get it, once each, and no number is skipped or doubled',
    (SELECT array_agg(body ->> 'to' ORDER BY body ->> 'to') FROM net._sent WHERE url LIKE 'http://meta.invalid%') = ARRAY['201000000001', '201000000009']);
  SELECT body INTO v_body FROM net._sent WHERE url LIKE 'http://meta.invalid%' LIMIT 1;
  PERFORM pg_temp.ok('with the template and its five blanks', v_body -> 'template' ->> 'name' = 'cmms_new_breakdown'
    AND jsonb_array_length(v_body -> 'template' -> 'components' -> 0 -> 'parameters') = 5
    AND v_body -> 'template' -> 'components' -> 0 -> 'parameters' -> 2 ->> 'text' = 'ميكانيكا'
    AND v_body -> 'template' -> 'components' -> 0 -> 'parameters' -> 3 ->> 'text' = 'W production');
  PERFORM pg_temp.ok('and the time of the fault, not of its arrival',
    v_body -> 'template' -> 'components' -> 0 -> 'parameters' -> 4 ->> 'text' = to_char((now() - interval '5 hours') AT TIME ZONE 'Africa/Cairo', 'HH24:MI DD/MM'));
  PERFORM pg_temp.ok('each is in the log', (SELECT count(*) FROM private.whatsapp_log WHERE work_order_id = v_wo) = 2);

  PERFORM pg_temp.act_as(4);
  PERFORM pg_temp.ok('the admin sees who has no number',
    public.rpc_admin_whatsapp_orders() -> 'without_phone' @> '["W no phone"]');
  PERFORM pg_temp.act_as(2);
  PERFORM pg_temp.ok('only the admin reads the log', pg_temp.refusal('SELECT public.rpc_admin_whatsapp_orders()') = '42501');

  -- WhatsApp failing does not stop the report.
  UPDATE private.whatsapp SET order_template = 'x', token_id = vault.create_secret('t2');
  ALTER TABLE private.whatsapp_log ADD CONSTRAINT always_fails CHECK (false) NOT VALID;
  PERFORM pg_temp.act_as(1);
  v_wo := gen_random_uuid();
  PERFORM public.rpc_create_work_order(gen_random_uuid(), v_wo, 'W fails', '', v_machine, 'breakdown', 'high',
                                       p_breakdown_type => 'mechanical');
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
  PERFORM pg_temp.ok('a failed message never stops a report, nor the bell',
    EXISTS (SELECT 1 FROM public.work_orders WHERE id = v_wo) AND EXISTS (SELECT 1 FROM public.notifications WHERE work_order_id = v_wo));
END $$;
ROLLBACK;
