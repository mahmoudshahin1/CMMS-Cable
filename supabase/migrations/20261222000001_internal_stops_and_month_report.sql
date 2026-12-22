-- Internal machine stops (never sent to maintenance) + per-machine monthly report.

CREATE TABLE IF NOT EXISTS public.machine_internal_stops (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  command_id  uuid UNIQUE,
  machine_id  text NOT NULL REFERENCES public.machines(id),
  started_at  timestamptz NOT NULL,
  ended_at    timestamptz NOT NULL,
  category    text NOT NULL CHECK (category IN ('mechanical','electrical','mechanical_electrical','internal')),
  reason      text NOT NULL DEFAULT '',
  created_by  uuid REFERENCES auth.users(id) ON DELETE SET NULL DEFAULT auth.uid(),
  created_at  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT internal_stop_order CHECK (ended_at > started_at),
  CONSTRAINT internal_stop_max_24h CHECK (ended_at - started_at <= interval '24 hours')
);
CREATE INDEX IF NOT EXISTS idx_internal_stops_machine_time ON public.machine_internal_stops (machine_id, started_at);

ALTER TABLE public.machine_internal_stops ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS block_until_password_changed ON public.machine_internal_stops;
CREATE POLICY block_until_password_changed ON public.machine_internal_stops AS RESTRICTIVE TO authenticated
  USING (NOT private.must_change_password()) WITH CHECK (NOT private.must_change_password());

DROP POLICY IF EXISTS factory_isolation ON public.machine_internal_stops;
CREATE POLICY factory_isolation ON public.machine_internal_stops AS RESTRICTIVE FOR SELECT TO authenticated
  USING (private.can_access_machine(machine_id));

-- Visible to admins/plant managers, to the engineers/supervisors who own the machine's
-- department, and to whoever logged it. Maintenance technicians never see it.
DROP POLICY IF EXISTS internal_stops_select ON public.machine_internal_stops;
CREATE POLICY internal_stops_select ON public.machine_internal_stops FOR SELECT TO authenticated
  USING (
    upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER')
    OR created_by = auth.uid()
    OR (
      upper(coalesce(private.current_app_role(), '')) IN
        ('PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'MAINTENANCE_ENGINEER', 'OPERATOR')
      AND private.user_owns_department(auth.uid(), private.machine_department(machine_id))
    )
  );

REVOKE ALL ON public.machine_internal_stops FROM anon, authenticated;
GRANT SELECT ON public.machine_internal_stops TO authenticated;

CREATE OR REPLACE FUNCTION public.rpc_log_internal_stop(
  p_command_id uuid, p_machine_id text, p_started_at timestamptz, p_ended_at timestamptz,
  p_category text, p_reason text DEFAULT ''
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_role text := upper(coalesce(private.current_app_role(), ''));
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED' USING errcode = '42501'; END IF;
  IF private.must_change_password() THEN RAISE EXCEPTION 'PASSWORD_CHANGE_REQUIRED' USING errcode = '42501'; END IF;
  IF v_role NOT IN ('ADMIN','PLANT_MANAGER','PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER','OPERATOR') THEN
    RAISE EXCEPTION 'FORBIDDEN: role cannot log internal stops' USING errcode = '42501';
  END IF;
  IF NOT private.can_access_machine(p_machine_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: machine not accessible' USING errcode = '42501';
  END IF;
  IF v_role NOT IN ('ADMIN','PLANT_MANAGER')
     AND NOT private.user_owns_department(v_uid, private.machine_department(p_machine_id)) THEN
    RAISE EXCEPTION 'FORBIDDEN: machine is outside your departments' USING errcode = '42501';
  END IF;
  IF p_ended_at <= p_started_at OR p_ended_at - p_started_at > interval '24 hours' THEN
    RAISE EXCEPTION 'VALIDATION: invalid time range' USING errcode = '22023';
  END IF;
  IF p_ended_at > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'VALIDATION: end time is in the future' USING errcode = '22023';
  END IF;
  IF p_category NOT IN ('mechanical','electrical','mechanical_electrical','internal') THEN
    RAISE EXCEPTION 'VALIDATION: bad category' USING errcode = '22023';
  END IF;

  IF p_command_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(p_command_id::text, 0));
    SELECT id INTO v_id FROM public.machine_internal_stops WHERE command_id = p_command_id;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;

  INSERT INTO public.machine_internal_stops (command_id, machine_id, started_at, ended_at, category, reason, created_by)
  VALUES (p_command_id, p_machine_id, p_started_at, p_ended_at, p_category, left(coalesce(p_reason, ''), 500), v_uid)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.rpc_log_internal_stop(uuid, text, timestamptz, timestamptz, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_log_internal_stop(uuid, text, timestamptz, timestamptz, text, text) TO authenticated;

-- Monthly report per machine. SECURITY INVOKER: RLS decides which machines/rows the caller sees.
CREATE OR REPLACE FUNCTION public.rpc_machine_month_report(p_month date DEFAULT NULL, p_department text DEFAULT NULL)
RETURNS TABLE (
  machine_id text, code text, name text, department text,
  calendar_hours numeric, running_hours numeric,
  downtime_hours numeric, breakdown_count integer,
  mechanical_count integer, electrical_count integer, both_count integer,
  internal_stop_hours numeric, internal_stop_count integer
)
LANGUAGE sql STABLE SET search_path = ''
AS $$
  WITH b AS (
    SELECT date_trunc('month', coalesce(p_month, current_date))::timestamptz AS ms
  ), r AS (SELECT ms, ms + interval '1 month' AS me FROM b),
  win AS (
    SELECT ms, me, greatest(extract(epoch FROM (least(now(), me) - ms)) / 3600.0, 0) AS cal_h FROM r
  )
  SELECT m.id, m.code, m.name, m.department,
    round(w.cal_h, 1),
    -- running = elapsed − every logged stop (process stops included) − internal stops
    round(greatest(w.cal_h - coalesce(d.all_mins, 0) / 60.0 - coalesce(i.mins, 0) / 60.0, 0), 1),
    round(coalesce(d.mins, 0) / 60.0, 1),
    coalesce(wo.total, 0)::int, coalesce(wo.mech, 0)::int, coalesce(wo.elec, 0)::int, coalesce(wo.both, 0)::int,
    round(coalesce(i.mins, 0) / 60.0, 1), coalesce(i.cnt, 0)::int
  FROM public.machines m
  CROSS JOIN win w
  LEFT JOIN LATERAL (
    SELECT
      sum(greatest(extract(epoch FROM (least(coalesce(l.ended_at, now()), w.me) - greatest(l.started_at, w.ms))) / 60.0, 0))
        FILTER (WHERE l.is_maintenance_requested OR l.category IN ('mechanicalBreakdown','electricalBreakdown','utilityFailure')) AS mins,
      sum(greatest(extract(epoch FROM (least(coalesce(l.ended_at, now()), w.me) - greatest(l.started_at, w.ms))) / 60.0, 0)) AS all_mins
    FROM public.downtime_logs l
    WHERE l.machine_id = m.id AND l.started_at < w.me AND coalesce(l.ended_at, now()) > w.ms
  ) d ON true
  LEFT JOIN LATERAL (
    SELECT sum(greatest(extract(epoch FROM (least(s.ended_at, w.me) - greatest(s.started_at, w.ms))) / 60.0, 0)) AS mins, count(*) AS cnt
    FROM public.machine_internal_stops s
    WHERE s.machine_id = m.id AND s.started_at < w.me AND s.ended_at > w.ms
  ) i ON true
  LEFT JOIN LATERAL (
    SELECT count(*) AS total,
           count(*) FILTER (WHERE o.breakdown_type = 'mechanical') AS mech,
           count(*) FILTER (WHERE o.breakdown_type = 'electrical') AS elec,
           count(*) FILTER (WHERE o.breakdown_type = 'mechanical_electrical') AS both
    FROM public.work_orders o
    WHERE o.machine_id = m.id AND o.type = 'breakdown' AND o.created_at >= w.ms AND o.created_at < w.me
  ) wo ON true
  WHERE p_department IS NULL OR m.department = p_department
  ORDER BY m.department, m.code;
$$;
REVOKE ALL ON FUNCTION public.rpc_machine_month_report(date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_machine_month_report(date, text) TO authenticated;
