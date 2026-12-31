UPDATE public.app_settings
SET value = (value::jsonb - 'auto_engineers' || jsonb_build_object('days',
      (SELECT coalesce(jsonb_agg(x), '[]') FROM jsonb_array_elements(value::jsonb -> 'days') x WHERE x <> '5')))::text
WHERE key = 'daily_report';

CREATE OR REPLACE FUNCTION private.check_daily_report_setting()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO ''
AS $$
DECLARE v jsonb := NEW.value::jsonb;
BEGIN
  IF coalesce(jsonb_typeof(v -> 'enabled'), '') <> 'boolean' OR coalesce(v ->> 'time', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' OR coalesce(jsonb_typeof(v -> 'days'), '') <> 'array' THEN
    RAISE EXCEPTION 'VALIDATION: daily_report' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END $$;

DROP FUNCTION IF EXISTS public.rpc_admin_engineers_without_email();

-- As 20261223000005 wrote them.
CREATE OR REPLACE FUNCTION private.queue_daily_reports()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v jsonb := private.setting('daily_report')::jsonb;
  v_now timestamp := now() AT TIME ZONE 'Africa/Cairo';
  n int := 0;
BEGIN
  IF coalesce((v ->> 'enabled')::boolean, false) AND v_now::time >= (v ->> 'time')::time AND (v -> 'days') @> to_jsonb(extract(dow FROM v_now)::int) THEN
    INSERT INTO public.report_mails (day, kind, user_id, to_email)
    SELECT v_now::date, 'daily', r.user_id, coalesce(nullif(r.email, ''), u.email, '')
    FROM public.report_recipients r JOIN public.user_profiles u ON u.id = r.user_id
    WHERE r.is_active AND u.is_active
    ON CONFLICT DO NOTHING;
    GET DIAGNOSTICS n = ROW_COUNT;
  END IF;
  -- Three tries, ten minutes apart; a message left half-way is taken up again.
  UPDATE public.report_mails SET status = 'waiting', updated_at = now()
  WHERE status IN ('failed', 'sending') AND kind = 'daily' AND attempts < 3 AND day = v_now::date AND updated_at < now() - interval '10 minutes';
  IF EXISTS (SELECT 1 FROM public.report_mails WHERE status = 'waiting') THEN PERFORM private.wake_mail_sender(); END IF;
  RETURN n;
END $function$;

CREATE OR REPLACE FUNCTION private.report_data(p_user uuid, p_day date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_from timestamptz := p_day::timestamp AT TIME ZONE 'Africa/Cairo';
  v_to timestamptz := (p_day + 1)::timestamp AT TIME ZONE 'Africa/Cairo';
  v_ids text[] := ARRAY(SELECT private.report_machines(p_user));
  -- Internal stops are production's business: maintenance supervisors and technicians do not get them.
  v_internal boolean := (SELECT upper(private.effective_role(role)) NOT IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'TECHNICIAN', 'MAINTENANCE_TECH') FROM public.user_profiles WHERE id = p_user);
BEGIN
  RETURN jsonb_build_object(
    'name', (SELECT full_name FROM public.user_profiles WHERE id = p_user),
    'day', p_day, 'internal', v_internal,
    'machines', (SELECT coalesce(jsonb_agg(jsonb_build_object('code', r.code, 'name', r.name, 'department', coalesce(d.name_ar, r.department), 'status', r.status,
        'running', CASE WHEN r.calendar_hours > 0 THEN least(CASE WHEN r.downtime_hours > 0 THEN 99 ELSE 100 END, round((r.calendar_hours - r.downtime_hours - CASE WHEN v_internal THEN r.internal_stop_hours ELSE 0 END) / r.calendar_hours * 100)) ELSE 0 END,
        'breakdown_hours', r.downtime_hours, 'breakdowns', r.breakdown_count, 'internal_hours', CASE WHEN v_internal THEN r.internal_stop_hours ELSE 0 END)
        ORDER BY r.downtime_hours DESC, r.internal_stop_hours DESC, r.code), '[]')
      FROM public.rpc_machine_report(v_from, v_to) r LEFT JOIN public.factory_departments d ON d.code = r.department WHERE r.machine_id = ANY (v_ids)),
    'stops', (SELECT coalesce(jsonb_agg(jsonb_build_object('order', e.work_order_code, 'code', e.code, 'title', e.title, 'kind', e.kind, 'hours', e.hours, 'technician', e.technician, 'open', e.ended_at IS NULL)
        ORDER BY e.hours DESC), '[]')
      FROM public.rpc_stop_events(v_from, v_to) e WHERE e.machine_id = ANY (v_ids) AND e.hours > 0 AND (v_internal OR e.kind <> 'internal')),
    'open', (SELECT coalesce(jsonb_agg(jsonb_build_object('order', w.code, 'code', m.code, 'title', w.title, 'status', w.status, 'priority', w.priority,
        'hours', round(extract(epoch FROM now() - w.created_at) / 3600), 'late', coalesce(w.due_at < now(), false)) ORDER BY w.created_at), '[]')
      FROM public.work_orders w JOIN public.machines m ON m.id = w.machine_id
      WHERE w.machine_id = ANY (v_ids) AND w.type IN ('breakdown', 'corrective') AND w.status <> 'verifiedClosed'));
END $function$;

NOTIFY pgrst, 'reload schema';
