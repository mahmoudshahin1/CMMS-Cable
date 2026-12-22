-- Undoes 20261223000004_attendance.sql. All workers and recorded attendance are lost.

DROP TRIGGER IF EXISTS trg_check_attendance_setting ON public.app_settings;
DROP TABLE IF EXISTS public.attendance_days CASCADE;
DROP TABLE IF EXISTS public.employees CASCADE;
DELETE FROM public.app_settings WHERE key IN ('attendance');
DELETE FROM public.permission_actions WHERE code = 'attendance_manage';

CREATE OR REPLACE FUNCTION private.is_public_setting(p_key text)
 RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO ''
AS $$ SELECT p_key IN ('admin_contact_email', 'idle_timeout_minutes', 'order_flow', 'due_hours', 'shifts',
                       'common_faults', 'internal_stop_reasons', 'features') $$;

DROP POLICY IF EXISTS app_settings_select_auth ON public.app_settings;
CREATE POLICY app_settings_select_auth ON public.app_settings FOR SELECT TO authenticated
  USING (private.is_public_setting(key) OR (SELECT private.is_admin()));

CREATE OR REPLACE FUNCTION private.check_setting()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO ''
AS $$
DECLARE
  v jsonb;
  k text;
BEGIN
  NEW.updated_at := now();
  IF NEW.key = 'idle_timeout_minutes' AND NEW.value !~ '^(0|[1-9][0-9]{0,3})$' THEN
    RAISE EXCEPTION 'VALIDATION: idle_timeout_minutes' USING ERRCODE = '22023';
  END IF;
  IF NEW.key NOT IN ('order_flow', 'due_hours', 'shifts', 'common_faults', 'internal_stop_reasons', 'features', 'daily_report') THEN
    RETURN NEW;
  END IF;
  BEGIN
    v := NEW.value::jsonb;
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION 'VALIDATION: % is not valid', NEW.key USING ERRCODE = '22023';
  END;
  IF NEW.key IN ('common_faults', 'internal_stop_reasons') THEN
    IF jsonb_typeof(v) <> 'array' OR jsonb_array_length(v) > 200 THEN
      RAISE EXCEPTION 'VALIDATION: % must be a list', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF jsonb_typeof(v) <> 'object' THEN
    RAISE EXCEPTION 'VALIDATION: % is not valid', NEW.key USING ERRCODE = '22023';
  END IF;
  IF NEW.key = 'due_hours' THEN
    FOREACH k IN ARRAY ARRAY['critical', 'high', 'medium', 'low'] LOOP
      IF coalesce(jsonb_typeof(v -> k), '') <> 'number' OR (v ->> k)::numeric NOT BETWEEN 0.25 AND 8760 THEN
        RAISE EXCEPTION 'VALIDATION: due_hours %', k USING ERRCODE = '22023';
      END IF;
    END LOOP;
  ELSIF NEW.key = 'shifts' THEN
    FOREACH k IN ARRAY ARRAY['shift1', 'shift2', 'shift3'] LOOP
      IF coalesce(v ->> k, '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN
        RAISE EXCEPTION 'VALIDATION: shifts %', k USING ERRCODE = '22023';
      END IF;
    END LOOP;
  ELSIF NEW.key = 'order_flow' THEN
    IF coalesce(v ->> 'test_run', 'optional') NOT IN ('off', 'optional', 'required')
       OR coalesce(v ->> 'auto_close_hours', '0') !~ '^[0-9]{1,4}$' THEN
      RAISE EXCEPTION 'VALIDATION: order_flow' USING ERRCODE = '22023';
    END IF;
    FOREACH k IN ARRAY ARRAY['require_root_cause', 'require_failure_code', 'require_photo', 'reviewer_must_differ', 'allow_pending_parts'] LOOP
      IF v ? k AND jsonb_typeof(v -> k) <> 'boolean' THEN
        RAISE EXCEPTION 'VALIDATION: order_flow %', k USING ERRCODE = '22023';
      END IF;
    END LOOP;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_check_setting ON public.app_settings;
CREATE TRIGGER trg_check_setting BEFORE INSERT OR UPDATE ON public.app_settings FOR EACH ROW EXECUTE FUNCTION private.check_setting();

INSERT INTO public.app_settings (key, value) VALUES
  ('idle_timeout_minutes', '60'),
  ('order_flow', '{"test_run":"optional","require_root_cause":true,"require_failure_code":true,"require_photo":false,"reviewer_must_differ":true,"allow_pending_parts":true,"auto_close_hours":0,"names":{}}'),
  ('due_hours', '{"critical":4,"high":24,"medium":72,"low":168}'),
  ('shifts', '{"shift1":"07:30","shift2":"15:30","shift3":"23:30"}'),
  ('features', '{"internal_stops":"trial"}'),
  ('internal_stop_reasons', '["تغيير طلبية","تغيير مقاس","ضبط الماكينة","انتظار خامة","تنظيف وتشحيم"]'),
  ('common_faults', '[
    {"kind":"mechanical","ar":"قطع سلك في الكابستان","en":"Wire break on the capstan"},
    {"kind":"electrical","ar":"حمل زائد على المحرك","en":"Motor overload, inverter trip"},
    {"kind":"mechanical","ar":"انزلاق سير الجر","en":"Capstan belt slip"},
    {"kind":"electrical","ar":"ارتفاع حرارة سخان المنطقة 3","en":"Zone 3 heater too hot"},
    {"kind":"electrical","ar":"قوس كهربي في جهاز اختبار الشرر","en":"Spark tester arc"},
    {"kind":"mechanical","ar":"انخفاض ضغط رأس البثق","en":"Extruder head pressure drop"},
    {"kind":"mechanical","ar":"وصول ذراع الشد للحد الأقصى","en":"Dancer arm at its limit"},
    {"kind":"mechanical","ar":"انحشار ميكانيزم التوزيع","en":"Traverse mechanism jam"},
    {"kind":"mechanical","ar":"فصل طلمبة مياه حوض التبريد","en":"Cooling pump trip"}
  ]')
ON CONFLICT (key) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 2. Shift hours and due times follow the settings
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.cairo_shift_at(p_ts timestamp with time zone DEFAULT now())
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  -- The last shift that has started today; before the first one, last night's.
  SELECT s.name
  FROM (SELECT coalesce(private.setting('shifts')::jsonb, '{"shift1":"07:30","shift2":"15:30","shift3":"23:30"}'::jsonb) AS v) c,
       LATERAL (VALUES ('shift1'), ('shift2'), ('shift3')) AS s(name),
       LATERAL (SELECT (c.v ->> s.name)::time AS starts, (coalesce(p_ts, now()) AT TIME ZONE 'Africa/Cairo')::time AS clock) t
  ORDER BY (t.starts <= t.clock) DESC, t.starts DESC
  LIMIT 1
$$;

DROP FUNCTION IF EXISTS private.check_attendance_setting();
DROP FUNCTION IF EXISTS private.employee_factory();
DROP FUNCTION IF EXISTS private.my_attendance_departments();
DROP FUNCTION IF EXISTS public.rpc_admin_attendance_samples(boolean);
DROP FUNCTION IF EXISTS public.rpc_attendance_save(jsonb);
