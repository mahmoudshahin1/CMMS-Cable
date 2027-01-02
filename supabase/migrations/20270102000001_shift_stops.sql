-- Internal stops the way people remember them: the cause, how long, and which shift.
--   * machine_internal_stops.shift is set when the clock times were not given. started_at
--     and ended_at are then only a free place inside that shift, so the hours still add up.
--   * rpc_log_internal_stop stays as it was, for exact times and for older phones.
--   * rpc_stop_events can be asked for one machine, and says which stops were logged by shift.

ALTER TABLE public.machine_internal_stops ADD COLUMN IF NOT EXISTS shift text
  CHECK (shift IN ('shift1', 'shift2', 'shift3'));
COMMENT ON COLUMN public.machine_internal_stops.shift IS
  'Set when only the shift and the length are known; the clock times are then a place inside the shift.';

-- Correcting the times by hand makes them the real ones.
CREATE OR REPLACE FUNCTION private.stop_times_known() RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF NEW.started_at IS DISTINCT FROM OLD.started_at OR NEW.ended_at IS DISTINCT FROM OLD.ended_at THEN NEW.shift := NULL; END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_stop_times_known ON public.machine_internal_stops;
CREATE TRIGGER trg_stop_times_known BEFORE UPDATE OF started_at, ended_at ON public.machine_internal_stops
  FOR EACH ROW EXECUTE FUNCTION private.stop_times_known();

-- Who may log a stop on a machine: one rule for both ways of logging.
CREATE OR REPLACE FUNCTION private.assert_may_log_stop(p_machine_id text) RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_role text := upper(coalesce(private.current_app_role(), ''));
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED' USING errcode = '42501'; END IF;
  IF private.must_change_password() THEN RAISE EXCEPTION 'PASSWORD_CHANGE_REQUIRED' USING errcode = '42501'; END IF;
  IF NOT private.can('stop_log') THEN
    RAISE EXCEPTION 'FORBIDDEN: role cannot log internal stops' USING errcode = '42501';
  END IF;
  IF NOT private.can_access_machine(p_machine_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: machine not accessible' USING errcode = '42501';
  END IF;
  IF v_role IN ('OPERATOR','PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER')
     AND NOT private.user_owns_department(v_uid, private.machine_department(p_machine_id)) THEN
    RAISE EXCEPTION 'FORBIDDEN: machine is outside your departments' USING errcode = '42501';
  END IF;
END $$;
REVOKE ALL ON FUNCTION private.assert_may_log_stop(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.rpc_log_internal_stop(p_command_id uuid, p_machine_id text, p_started_at timestamp with time zone, p_ended_at timestamp with time zone, p_category text, p_reason text DEFAULT ''::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_id uuid;
BEGIN
  PERFORM private.assert_may_log_stop(p_machine_id);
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
$function$;

CREATE OR REPLACE FUNCTION public.rpc_log_shift_stop(
  p_command_id uuid, p_machine_id text, p_day date, p_shift text, p_minutes integer, p_reason text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_id uuid;
  v_need interval;
  v_span tstzrange;
  v_free tstzmultirange;      -- no internal stop yet
  v_running tstzmultirange;   -- no stop of any kind
  v_start timestamptz;
BEGIN
  PERFORM private.assert_may_log_stop(p_machine_id);
  IF p_shift IS NULL OR p_shift NOT IN ('shift1', 'shift2', 'shift3') OR p_day IS NULL THEN
    RAISE EXCEPTION 'VALIDATION: shift' USING errcode = '22023';
  END IF;
  IF p_minutes IS NULL OR p_minutes NOT BETWEEN 1 AND 1440 THEN RAISE EXCEPTION 'VALIDATION: minutes' USING errcode = '22023'; END IF;
  IF btrim(coalesce(p_reason, '')) = '' THEN RAISE EXCEPTION 'VALIDATION: reason' USING errcode = '22023'; END IF;
  v_need := make_interval(mins => p_minutes);

  -- One at a time per machine, so two stops never take the same place.
  PERFORM pg_advisory_xact_lock(hashtextextended('internal_stop:' || p_machine_id, 0));
  -- Sent again after a lost answer: it is already there, and its own time is not "taken".
  SELECT id INTO v_id FROM public.machine_internal_stops WHERE command_id = p_command_id;
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;

  v_span := private.shift_span(p_day, p_shift) * tstzrange(NULL, now());
  IF isempty(v_span) THEN RAISE EXCEPTION 'VALIDATION: shift_not_started' USING errcode = '22023'; END IF;

  SELECT tstzmultirange(v_span) - coalesce(range_agg(s.span) FILTER (WHERE s.kind = 'internal'), '{}'::tstzmultirange),
         tstzmultirange(v_span) - coalesce(range_agg(s.span), '{}'::tstzmultirange)
    INTO v_free, v_running
  FROM public.v_machine_stops s WHERE s.machine_id = p_machine_id AND s.span && v_span;

  IF public.span_hours(v_free) * 60 < p_minutes THEN
    -- With the minutes that are left, for the pages to show.
    RAISE EXCEPTION 'VALIDATION: shift_full %', floor(public.span_hours(v_free) * 60) USING errcode = '22023';
  END IF;

  -- The latest free stretch that is long enough; over a breakdown only when there is no other.
  SELECT upper(r) - v_need INTO v_start FROM (
    SELECT 1 AS choice, r FROM unnest(v_running) r UNION ALL SELECT 2, r FROM unnest(v_free) r
  ) x WHERE upper(r) - lower(r) >= v_need ORDER BY choice, upper(r) DESC LIMIT 1;
  -- Enough time in all but in pieces: the end of the shift.
  v_start := coalesce(v_start, upper(v_span) - v_need);

  v_id := public.rpc_log_internal_stop(p_command_id, p_machine_id, v_start, v_start + v_need, 'internal', btrim(p_reason));
  UPDATE public.machine_internal_stops SET shift = p_shift WHERE id = v_id;
  RETURN v_id;
END $$;
REVOKE ALL ON FUNCTION public.rpc_log_shift_stop(uuid, text, date, text, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_log_shift_stop(uuid, text, date, text, integer, text) TO authenticated;

-- Older phones call it with the two times only, which still works.
DROP FUNCTION IF EXISTS public.rpc_stop_events(timestamptz, timestamptz);
CREATE OR REPLACE FUNCTION public.rpc_stop_events(p_from timestamp with time zone, p_to timestamp with time zone, p_machine_id text DEFAULT NULL)
 RETURNS TABLE(event_id uuid, work_order_id uuid, work_order_code text, machine_id text, code text, name text, department text, kind text, title text, cause text, action_taken text, technician text, status text, started_at timestamp with time zone, ended_at timestamp with time zone, hours numeric, shift text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  WITH events AS (
    SELECT o.id AS event_id, o.id AS work_order_id, o.code AS work_order_code, o.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical')
                THEN o.breakdown_type ELSE 'unspecified' END AS kind,
           o.title, o.root_cause AS cause, o.actions_taken AS action_taken, o.assigned_to_technician_id AS person, o.status,
           coalesce(o.down_since, o.created_at) AS started_at,
           CASE WHEN o.status IN ('completed', 'verified', 'verifiedClosed')
                THEN greatest(coalesce(o.down_since, o.created_at), coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at, NULL::text AS shift
    FROM public.work_orders o
    WHERE o.type = 'breakdown' AND o.partial_since IS NULL
    UNION ALL
    -- The same order, before it came back, or before the machine ran in part.
    SELECT s.id, o.id, o.code, s.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical') THEN o.breakdown_type ELSE 'unspecified' END,
           o.title, o.root_cause, o.actions_taken, o.assigned_to_technician_id, 'completed', s.started_at, s.ended_at, NULL
    FROM public.work_order_past_stops s JOIN public.work_orders o ON o.id = s.work_order_id
    UNION ALL
    SELECT s.id, NULL, NULL, s.machine_id, 'internal', s.reason, s.category, NULL, NULL, 'closed', s.started_at, s.ended_at, s.shift
    FROM public.machine_internal_stops s
    UNION ALL
    -- Old downtime log entries that never became a work order.
    SELECT l.id, NULL, NULL, l.machine_id,
           CASE l.category WHEN 'mechanicalBreakdown' THEN 'mechanical' WHEN 'electricalBreakdown' THEN 'electrical'
                ELSE CASE WHEN l.is_maintenance_requested OR l.category = 'utilityFailure' THEN 'unspecified' ELSE 'internal' END END,
           l.reason, NULL, NULL, NULL, CASE WHEN l.ended_at IS NULL THEN 'open' ELSE 'closed' END, l.started_at, l.ended_at, NULL
    FROM public.downtime_logs l
    WHERE l.work_order_id IS NULL
  )
  SELECT e.event_id, e.work_order_id, e.work_order_code, m.id, m.code, m.name, m.department,
         e.kind, coalesce(e.title, ''), coalesce(e.cause, ''), coalesce(e.action_taken, ''), coalesce(p.full_name, ''), e.status,
         e.started_at, e.ended_at,
         round(extract(epoch FROM least(coalesce(e.ended_at, now()), p_to, now()) - greatest(e.started_at, p_from))::numeric / 3600, 2), e.shift
  FROM events e
  JOIN public.machines m ON m.id = e.machine_id
  LEFT JOIN public.user_profiles p ON p.id = e.person
  WHERE e.started_at < p_to AND e.started_at <= now() AND coalesce(e.ended_at, now()) >= p_from
    AND (p_machine_id IS NULL OR e.machine_id = p_machine_id)
  ORDER BY e.started_at DESC
  LIMIT 1000;
$function$;
REVOKE ALL ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz, text) TO authenticated;

-- A break is the cause people asked for that the list did not have.
UPDATE public.app_settings SET value = jsonb_insert(value::jsonb, '{1}', '"راحة"', true)::text
WHERE key = 'internal_stop_reasons' AND NOT value::jsonb ? 'راحة';
-- No longer on trial. Whoever switched it off keeps it off.
UPDATE public.app_settings SET value = jsonb_set(value::jsonb, '{internal_stops}', '"on"')::text
WHERE key = 'features' AND coalesce(value::jsonb ->> 'internal_stops', 'trial') = 'trial';

NOTIFY pgrst, 'reload schema';
