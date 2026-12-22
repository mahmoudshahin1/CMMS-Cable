-- =============================================================================
-- Attendance, leave and overtime of each department's workers (first version, to
-- be shown and agreed on). The company month runs from day 17 to day 16.
--
-- app_settings.attendance.status: trial = only the admin; on = also roles with the
-- "attendance_manage" permission, each for their own departments; off = nobody.
-- =============================================================================
INSERT INTO public.permission_actions (code, grp, name_ar, name_en, sort)
VALUES ('attendance_manage', 'manage', 'يسجل حضور وإجازات وإضافي قسمه', 'Record department attendance', 130)
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.app_settings (key, value) VALUES ('attendance', '{"status":"trial","month_start_day":17,"rest_days":[5],"kinds":[
  {"code":"present","ar":"حضور","en":"Present","group":"present"},
  {"code":"annual","ar":"إجازة اعتيادي","en":"Annual leave","group":"leave"},
  {"code":"casual","ar":"إجازة عارضة","en":"Casual leave","group":"leave"},
  {"code":"sick","ar":"إجازة مرضي","en":"Sick leave","group":"leave"},
  {"code":"mission","ar":"مأمورية","en":"On assignment","group":"present"},
  {"code":"unpaid","ar":"إجازة بدون أجر","en":"Unpaid leave","group":"leave"},
  {"code":"holiday","ar":"عطلة رسمية","en":"Public holiday","group":"rest"},
  {"code":"rest","ar":"راحة","en":"Day off","group":"rest"},
  {"code":"absent","ar":"غياب","en":"Absent","group":"absent"}]}')
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION private.is_public_setting(p_key text)
 RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO ''
AS $$ SELECT p_key IN ('admin_contact_email', 'idle_timeout_minutes', 'order_flow', 'due_hours', 'shifts',
                       'common_faults', 'internal_stop_reasons', 'features', 'attendance') $$;

CREATE OR REPLACE FUNCTION private.check_attendance_setting()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO ''
AS $$
DECLARE v jsonb;
BEGIN
  BEGIN v := NEW.value::jsonb; EXCEPTION WHEN others THEN RAISE EXCEPTION 'VALIDATION: attendance' USING ERRCODE = '22023'; END;
  IF coalesce(v ->> 'status', '') NOT IN ('trial', 'on', 'off')
     OR coalesce(v ->> 'month_start_day', '') !~ '^([1-9]|1[0-9]|2[0-8])$'
     OR coalesce(jsonb_typeof(v -> 'rest_days'), '') <> 'array' OR coalesce(jsonb_typeof(v -> 'kinds'), '') <> 'array' OR jsonb_array_length(v -> 'kinds') = 0
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v -> 'kinds') k WHERE coalesce(k ->> 'code', '') !~ '^[a-z][a-z0-9_]{0,29}$' OR coalesce(k ->> 'ar', '') = ''
                OR coalesce(k ->> 'group', '') NOT IN ('present', 'leave', 'rest', 'absent')) THEN
    RAISE EXCEPTION 'VALIDATION: attendance' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_check_attendance_setting ON public.app_settings;
CREATE TRIGGER trg_check_attendance_setting BEFORE INSERT OR UPDATE ON public.app_settings FOR EACH ROW WHEN (NEW.key = 'attendance')
  EXECUTE FUNCTION private.check_attendance_setting();

CREATE TABLE IF NOT EXISTS public.employees (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL CHECK (char_length(btrim(code)) BETWEEN 1 AND 30),
  name TEXT NOT NULL CHECK (char_length(btrim(name)) BETWEEN 2 AND 120),
  department TEXT NOT NULL REFERENCES public.factory_departments(code) ON UPDATE CASCADE,
  factory_code TEXT NOT NULL REFERENCES public.factories(code) ON UPDATE CASCADE,
  job_title TEXT NOT NULL DEFAULT '',
  is_active BOOLEAN NOT NULL DEFAULT true,
  is_sample BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (factory_code, code)
);
CREATE INDEX IF NOT EXISTS idx_employees_department ON public.employees (department);
CREATE OR REPLACE FUNCTION private.employee_factory()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$ BEGIN
  NEW.code := btrim(NEW.code); NEW.name := btrim(NEW.name);
  SELECT factory_code INTO NEW.factory_code FROM public.factory_departments WHERE code = NEW.department;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_employee_factory ON public.employees;
CREATE TRIGGER trg_employee_factory BEFORE INSERT OR UPDATE ON public.employees FOR EACH ROW EXECUTE FUNCTION private.employee_factory();

CREATE TABLE IF NOT EXISTS public.attendance_days (
  employee_id UUID NOT NULL REFERENCES public.employees(id) ON DELETE CASCADE,
  day DATE NOT NULL,
  kind TEXT NOT NULL DEFAULT '',             -- a code from the settings; '' = overtime only
  overtime_hours NUMERIC(4, 2) NOT NULL DEFAULT 0 CHECK (overtime_hours BETWEEN 0 AND 24),
  note TEXT NOT NULL DEFAULT '',
  recorded_by UUID REFERENCES auth.users(id),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (employee_id, day)
);
CREATE INDEX IF NOT EXISTS idx_attendance_day ON public.attendance_days (day);

CREATE OR REPLACE FUNCTION private.my_attendance_departments()
 RETURNS SETOF text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' ROWS 10
AS $$
  SELECT d.code FROM public.factory_departments d
  WHERE private.is_admin()
     OR (private.setting('attendance')::jsonb ->> 'status' = 'on' AND private.can('attendance_manage')
         AND (private.user_owns_department(auth.uid(), d.code) OR upper(coalesce(private.current_app_role(), '')) = 'PLANT_MANAGER'
              OR EXISTS (SELECT 1 FROM public.department_engineers e WHERE e.user_id = auth.uid() AND e.department = d.code)))
$$;

ALTER TABLE public.employees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_days ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.employees, public.attendance_days FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.employees TO authenticated;
GRANT SELECT ON public.attendance_days TO authenticated;
GRANT ALL ON public.employees, public.attendance_days TO service_role;
DROP POLICY IF EXISTS block_until_password_changed ON public.employees;
CREATE POLICY block_until_password_changed ON public.employees AS RESTRICTIVE FOR ALL TO authenticated USING (NOT (SELECT private.must_change_password()));
DROP POLICY IF EXISTS block_until_password_changed ON public.attendance_days;
CREATE POLICY block_until_password_changed ON public.attendance_days AS RESTRICTIVE FOR ALL TO authenticated USING (NOT (SELECT private.must_change_password()));
DROP POLICY IF EXISTS employees_read ON public.employees;
CREATE POLICY employees_read ON public.employees FOR SELECT TO authenticated USING (department IN (SELECT private.my_attendance_departments()));
DROP POLICY IF EXISTS employees_admin ON public.employees;
CREATE POLICY employees_admin ON public.employees FOR ALL TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));
DROP POLICY IF EXISTS attendance_read ON public.attendance_days;
CREATE POLICY attendance_read ON public.attendance_days FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.employees e WHERE e.id = employee_id));
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.employees;
CREATE TRIGGER trg_log_setup_change AFTER INSERT OR UPDATE OR DELETE ON public.employees FOR EACH ROW EXECUTE FUNCTION private.log_setup_change();

-- Saves many cells at once: [{employee_id, day, kind, overtime_hours, note}]. An empty cell is removed.
CREATE OR REPLACE FUNCTION public.rpc_attendance_save(p_rows jsonb)
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_kinds text[] := ARRAY(SELECT k ->> 'code' FROM jsonb_array_elements(private.setting('attendance')::jsonb -> 'kinds') k);
  v_departments text[] := ARRAY(SELECT private.my_attendance_departments());
  v_today date := (now() AT TIME ZONE 'Africa/Cairo')::date;
  x record;
  n int := 0;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF jsonb_typeof(p_rows) <> 'array' OR jsonb_array_length(p_rows) > 5000 THEN RAISE EXCEPTION 'VALIDATION: rows' USING ERRCODE = '22023'; END IF;
  FOR x IN SELECT * FROM jsonb_to_recordset(p_rows) AS r(employee_id uuid, day date, kind text, overtime_hours numeric, note text) LOOP
    IF NOT EXISTS (SELECT 1 FROM public.employees e WHERE e.id = x.employee_id AND e.department = ANY (v_departments)) THEN
      RAISE EXCEPTION 'FORBIDDEN: this worker is not in your departments' USING ERRCODE = '42501';
    END IF;
    x.kind := coalesce(x.kind, ''); x.overtime_hours := coalesce(x.overtime_hours, 0); x.note := left(btrim(coalesce(x.note, '')), 300);
    IF x.kind <> '' AND x.kind <> ALL (v_kinds) OR x.day IS NULL OR x.day > v_today + 92 OR x.day < v_today - 400 THEN
      RAISE EXCEPTION 'VALIDATION: day or kind' USING ERRCODE = '22023';
    END IF;
    IF x.kind = 'present' AND x.day > v_today THEN RAISE EXCEPTION 'VALIDATION: future_present' USING ERRCODE = '22023'; END IF;
    IF x.kind = '' AND x.overtime_hours = 0 AND x.note = '' THEN
      DELETE FROM public.attendance_days WHERE employee_id = x.employee_id AND day = x.day;
    ELSE
      INSERT INTO public.attendance_days AS t (employee_id, day, kind, overtime_hours, note, recorded_by)
      VALUES (x.employee_id, x.day, x.kind, x.overtime_hours, x.note, auth.uid())
      ON CONFLICT (employee_id, day) DO UPDATE SET kind = EXCLUDED.kind, overtime_hours = EXCLUDED.overtime_hours, note = EXCLUDED.note,
        recorded_by = EXCLUDED.recorded_by, updated_at = now();
    END IF;
    n := n + 1;
  END LOOP;
  RETURN n;
END $$;

-- Made-up workers with a filled month, only to show the page. Called with false it removes them.
CREATE OR REPLACE FUNCTION public.rpc_admin_attendance_samples(p_add boolean)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_today date := (now() AT TIME ZONE 'Africa/Cairo')::date;
  v_start date;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  DELETE FROM public.employees WHERE is_sample;
  IF NOT p_add THEN RETURN; END IF;
  v_start := date_trunc('month', v_today)::date + (private.setting('attendance')::jsonb ->> 'month_start_day')::int - 1;
  IF v_start > v_today THEN v_start := (v_start - interval '1 month')::date; END IF;
  INSERT INTO public.employees (code, name, department, factory_code, job_title, is_sample)
  SELECT 'S-' || lpad(n::text, 3, '0'), 'عامل عينة ' || n, d.code, d.factory_code, CASE WHEN n % 4 = 0 THEN 'مساعد مشغل' ELSE 'مشغل ماكينة' END, true
  FROM (SELECT code, factory_code, row_number() OVER (ORDER BY code) AS rn FROM public.factory_departments WHERE code IN ('drawing', 'stranding')) d,
       LATERAL generate_series((d.rn::int - 1) * 6 + 1, d.rn::int * 6) n;
  INSERT INTO public.attendance_days (employee_id, day, kind, overtime_hours, recorded_by)
  SELECT e.id, g.day,
         CASE WHEN extract(dow FROM g.day) = 5 THEN 'rest'
              WHEN x.h % 31 = 0 THEN 'absent' WHEN x.h % 23 = 0 THEN 'sick' WHEN x.h % 17 = 0 THEN 'annual' WHEN x.h % 29 = 0 THEN 'casual' ELSE 'present' END,
         CASE WHEN extract(dow FROM g.day) <> 5 AND x.h % 6 = 0 THEN 2 WHEN extract(dow FROM g.day) <> 5 AND x.h % 11 = 1 THEN 4 ELSE 0 END, auth.uid()
  FROM public.employees e, LATERAL (SELECT generate_series(v_start, v_today, interval '1 day')::date AS day) g,
       LATERAL (SELECT abs(hashtext(e.code || g.day::text)) AS h) x
  WHERE e.is_sample;
END $$;

REVOKE EXECUTE ON FUNCTION public.rpc_attendance_save(jsonb), public.rpc_admin_attendance_samples(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_attendance_save(jsonb), public.rpc_admin_attendance_samples(boolean) TO authenticated;
NOTIFY pgrst, 'reload schema';
