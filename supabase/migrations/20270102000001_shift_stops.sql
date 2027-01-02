-- Internal stops the way people remember them: the cause, how long, and which shift.
--   * machine_internal_stops.shift and shift_day are set when the clock times were not given.
--     started_at and ended_at are then only a free place inside that shift, so the hours of a
--     machine still add up. That place moves when another stop needs it.
--   * rpc_log_internal_stop stays as it was for exact times and for older phones.
--   * rpc_stop_events can be asked for one machine, and says which stops were logged by shift.
-- A breakdown logged later over such a place is not moved around: the breakdown counts.

ALTER TABLE public.machine_internal_stops
  ADD COLUMN IF NOT EXISTS shift text CHECK (shift IN ('shift1', 'shift2', 'shift3')),
  ADD COLUMN IF NOT EXISTS shift_day date;
ALTER TABLE public.machine_internal_stops DROP CONSTRAINT IF EXISTS internal_stop_shift_and_day;
ALTER TABLE public.machine_internal_stops ADD CONSTRAINT internal_stop_shift_and_day CHECK ((shift IS NULL) = (shift_day IS NULL));
COMMENT ON COLUMN public.machine_internal_stops.shift IS
  'Set when only the shift and the length are known; the clock times are then a place inside the shift.';
COMMENT ON COLUMN public.machine_internal_stops.shift_day IS 'The day that shift began; the night shift runs into the next one.';

-- Lays one machine's stops of one shift, known by length only, around the ones with exact times.
-- In the order they were logged, each takes the smallest free stretch it fits in, away from
-- breakdowns while there is room.
-- Returns the longest stretch without an internal stop that is left.
CREATE OR REPLACE FUNCTION private.arrange_shift_stops(p_machine_id text, p_day date, p_shift text) RETURNS interval
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_span tstzrange := private.shift_span(p_day, p_shift) * tstzrange(NULL, now());
  v_free tstzmultirange;      -- no internal stop
  v_running tstzmultirange;   -- no stop of any kind
  v_place tstzrange;
  s record;
BEGIN
  IF isempty(v_span) THEN RETURN interval '0'; END IF;
  SELECT tstzmultirange(v_span) - coalesce(range_agg(tstzrange(i.started_at, i.ended_at)), '{}'::tstzmultirange) INTO v_free
  FROM public.machine_internal_stops i
  WHERE i.machine_id = p_machine_id AND (i.shift, i.shift_day) IS DISTINCT FROM (p_shift, p_day) AND tstzrange(i.started_at, i.ended_at) && v_span;
  SELECT v_free - coalesce(range_agg(m.span), '{}'::tstzmultirange) INTO v_running
  FROM public.v_machine_stops m WHERE m.machine_id = p_machine_id AND m.kind <> 'internal' AND m.span && v_span;

  FOR s IN SELECT i.id, i.started_at, i.ended_at - i.started_at AS len FROM public.machine_internal_stops i
           WHERE i.machine_id = p_machine_id AND i.shift = p_shift AND i.shift_day = p_day ORDER BY i.created_at, i.id LOOP
    v_place := NULL;
    SELECT tstzrange(upper(r) - s.len, upper(r)) INTO v_place FROM (
      SELECT 1 AS choice, r FROM unnest(v_running) r UNION ALL SELECT 2, r FROM unnest(v_free) r
    ) x WHERE upper(r) - lower(r) >= s.len ORDER BY choice, upper(r) - lower(r), upper(r) DESC LIMIT 1;
    -- No stretch is long enough (an exact stop came after it): it stays where it was.
    v_place := coalesce(v_place, tstzrange(s.started_at, s.started_at + s.len));
    IF lower(v_place) <> s.started_at THEN
      UPDATE public.machine_internal_stops SET started_at = lower(v_place), ended_at = upper(v_place) WHERE id = s.id;
    END IF;
    v_free := v_free - tstzmultirange(v_place);
    v_running := v_running - tstzmultirange(v_place);
  END LOOP;
  RETURN coalesce((SELECT max(upper(r) - lower(r)) FROM unnest(v_free) r), interval '0');
END $$;
REVOKE ALL ON FUNCTION private.arrange_shift_stops(text, date, text) FROM PUBLIC, anon, authenticated;

-- The same for every shift that touches a stretch of time.
CREATE OR REPLACE FUNCTION private.arrange_shifts_around(p_machine_id text, p_from timestamptz, p_to timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.arrange_shift_stops(p_machine_id, d.shift_day, d.shift) FROM (
    SELECT DISTINCT i.shift_day, i.shift FROM public.machine_internal_stops i
    WHERE i.machine_id = p_machine_id AND i.shift IS NOT NULL AND tstzrange(i.started_at, i.ended_at) && tstzrange(p_from, p_to)
  ) d;
END $$;
REVOKE ALL ON FUNCTION private.arrange_shifts_around(text, timestamptz, timestamptz) FROM PUBLIC, anon, authenticated;

-- An admin who corrects when it began knows the real time; who corrects the end only, corrects the length.
CREATE OR REPLACE FUNCTION private.stop_begin_known() RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$ BEGIN NEW.shift := NULL; NEW.shift_day := NULL; RETURN NEW; END $$;
DROP TRIGGER IF EXISTS trg_stop_begin_known ON public.machine_internal_stops;
CREATE TRIGGER trg_stop_begin_known BEFORE UPDATE OF started_at ON public.machine_internal_stops FOR EACH ROW
  WHEN (current_user = 'authenticated' AND NEW.started_at IS DISTINCT FROM OLD.started_at) EXECUTE FUNCTION private.stop_begin_known();
CREATE OR REPLACE FUNCTION private.stop_times_corrected() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('internal_stop:' || NEW.machine_id, 0));
  PERFORM private.arrange_shifts_around(NEW.machine_id, NEW.started_at, NEW.ended_at);
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS trg_stop_times_corrected ON public.machine_internal_stops;
CREATE TRIGGER trg_stop_times_corrected AFTER UPDATE OF started_at, ended_at ON public.machine_internal_stops FOR EACH ROW
  WHEN (current_user = 'authenticated' AND (NEW.started_at, NEW.ended_at) IS DISTINCT FROM (OLD.started_at, OLD.ended_at)) EXECUTE FUNCTION private.stop_times_corrected();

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

  -- The machine first, then the press: the same order in both functions.
  PERFORM pg_advisory_xact_lock(hashtextextended('internal_stop:' || p_machine_id, 0));
  IF p_command_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(p_command_id::text, 0));
    SELECT id INTO v_id FROM public.machine_internal_stops WHERE command_id = p_command_id;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;

  INSERT INTO public.machine_internal_stops (command_id, machine_id, started_at, ended_at, category, reason, created_by)
  VALUES (p_command_id, p_machine_id, p_started_at, p_ended_at, p_category, left(coalesce(p_reason, ''), 500), v_uid)
  RETURNING id INTO v_id;
  -- Exact times win: stops known by shift only make room.
  PERFORM private.arrange_shifts_around(p_machine_id, p_started_at, p_ended_at);
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_log_shift_stop(
  p_command_id uuid, p_machine_id text, p_day date, p_shift text, p_minutes integer, p_reason text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_id uuid;
  v_today date := (now() AT TIME ZONE 'Africa/Cairo')::date;
  v_reason text := btrim(coalesce(p_reason, ''), E' \t\r\n\u00A0');
  v_left interval;
  v_end timestamptz;
BEGIN
  PERFORM private.assert_may_log_stop(p_machine_id);
  IF p_shift IS NULL OR p_shift NOT IN ('shift1', 'shift2', 'shift3') THEN RAISE EXCEPTION 'VALIDATION: shift' USING errcode = '22023'; END IF;
  -- More than a year back is a mistyped date.
  IF p_day IS NULL OR p_day < v_today - 366 THEN RAISE EXCEPTION 'VALIDATION: shift_day' USING errcode = '22023'; END IF;
  IF p_minutes IS NULL OR p_minutes NOT BETWEEN 1 AND 1440 THEN RAISE EXCEPTION 'VALIDATION: minutes' USING errcode = '22023'; END IF;
  IF v_reason = '' THEN RAISE EXCEPTION 'VALIDATION: reason' USING errcode = '22023'; END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('internal_stop:' || p_machine_id, 0));
  IF p_command_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(p_command_id::text, 0));
    -- Sent again after a lost answer: it is already there.
    SELECT id INTO v_id FROM public.machine_internal_stops WHERE command_id = p_command_id;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;

  IF p_day > v_today OR lower(private.shift_span(p_day, p_shift)) >= now() THEN
    RAISE EXCEPTION 'VALIDATION: shift_not_started' USING errcode = '22023';
  END IF;
  v_left := private.arrange_shift_stops(p_machine_id, p_day, p_shift);
  IF make_interval(mins => p_minutes) > v_left THEN
    -- With the minutes one more stop can take, for the pages to show.
    RAISE EXCEPTION 'VALIDATION: shift_full %', floor(extract(epoch FROM v_left) / 60) USING errcode = '22023';
  END IF;

  v_end := least(upper(private.shift_span(p_day, p_shift)), now());
  INSERT INTO public.machine_internal_stops (command_id, machine_id, started_at, ended_at, category, reason, created_by, created_at, shift, shift_day)
  VALUES (p_command_id, p_machine_id, v_end - make_interval(mins => p_minutes), v_end, 'internal', left(v_reason, 500), auth.uid(), clock_timestamp(), p_shift, p_day)
  RETURNING id INTO v_id;
  PERFORM private.arrange_shift_stops(p_machine_id, p_day, p_shift);
  RETURN v_id;
END $$;
REVOKE ALL ON FUNCTION public.rpc_log_shift_stop(uuid, text, date, text, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_log_shift_stop(uuid, text, date, text, integer, text) TO authenticated;

-- Older phones call it with the two times only, which still works.
DROP FUNCTION IF EXISTS public.rpc_stop_events(timestamptz, timestamptz);
CREATE OR REPLACE FUNCTION public.rpc_stop_events(p_from timestamp with time zone, p_to timestamp with time zone, p_machine_id text DEFAULT NULL)
 RETURNS TABLE(event_id uuid, work_order_id uuid, work_order_code text, machine_id text, code text, name text, department text, kind text, title text, cause text, action_taken text, technician text, status text, started_at timestamp with time zone, ended_at timestamp with time zone, hours numeric, shift text, shift_day date)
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
                THEN greatest(coalesce(o.down_since, o.created_at), coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at, NULL::text AS shift, NULL::date AS shift_day
    FROM public.work_orders o
    WHERE o.type = 'breakdown' AND o.partial_since IS NULL
    UNION ALL
    -- The same order, before it came back, or before the machine ran in part.
    SELECT s.id, o.id, o.code, s.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical') THEN o.breakdown_type ELSE 'unspecified' END,
           o.title, o.root_cause, o.actions_taken, o.assigned_to_technician_id, 'completed', s.started_at, s.ended_at, NULL, NULL
    FROM public.work_order_past_stops s JOIN public.work_orders o ON o.id = s.work_order_id
    UNION ALL
    SELECT s.id, NULL, NULL, s.machine_id, 'internal', s.reason, s.category, NULL, NULL, 'closed', s.started_at, s.ended_at, s.shift, s.shift_day
    FROM public.machine_internal_stops s
    UNION ALL
    -- Old downtime log entries that never became a work order.
    SELECT l.id, NULL, NULL, l.machine_id,
           CASE l.category WHEN 'mechanicalBreakdown' THEN 'mechanical' WHEN 'electricalBreakdown' THEN 'electrical'
                ELSE CASE WHEN l.is_maintenance_requested OR l.category = 'utilityFailure' THEN 'unspecified' ELSE 'internal' END END,
           l.reason, NULL, NULL, NULL, CASE WHEN l.ended_at IS NULL THEN 'open' ELSE 'closed' END, l.started_at, l.ended_at, NULL, NULL
    FROM public.downtime_logs l
    WHERE l.work_order_id IS NULL
  )
  SELECT e.event_id, e.work_order_id, e.work_order_code, m.id, m.code, m.name, m.department,
         e.kind, coalesce(e.title, ''), coalesce(e.cause, ''), coalesce(e.action_taken, ''), coalesce(p.full_name, ''), e.status,
         e.started_at, e.ended_at,
         round(extract(epoch FROM least(coalesce(e.ended_at, now()), p_to, now()) - greatest(e.started_at, p_from))::numeric / 3600, 2), e.shift, e.shift_day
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
WHERE key = 'internal_stop_reasons' AND NOT value::jsonb ? 'راحة' AND jsonb_array_length(value::jsonb) < 200;
-- No longer on trial. Whoever switched it off keeps it off.
UPDATE public.app_settings SET value = jsonb_set(value::jsonb, '{internal_stops}', '"on"')::text
WHERE key = 'features' AND coalesce(value::jsonb ->> 'internal_stops', 'trial') = 'trial';

NOTIFY pgrst, 'reload schema';
