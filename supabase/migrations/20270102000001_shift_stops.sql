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
-- The longest first, each in the smallest free stretch it fits in, and away from breakdowns
-- while everything still fits that way. When one of them fits nowhere any more, because of an
-- exact stop that came later, the others keep their places and only p_last looks for a gap.
-- With no place for it, nothing moves and the answer is false.
-- The moves are the system's own, so the admin log leaves them out (cmms.arranging).
CREATE OR REPLACE FUNCTION private.arrange_shift_stops(p_machine_id text, p_day date, p_shift text, p_last uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_span tstzrange := private.shift_span(p_day, p_shift) * tstzrange(NULL, now());
  v_stretches tstzmultirange := private.free_of_exact_stops(p_machine_id, p_day, p_shift);
  v_breakdowns tstzmultirange;
  v_free tstzmultirange;
  v_ids uuid[];
  v_places tstzrange[];
  v_place tstzrange;
  s record;
BEGIN
  SELECT coalesce(range_agg(m.span), '{}'::tstzmultirange) INTO v_breakdowns
  FROM public.v_machine_stops m WHERE m.machine_id = p_machine_id AND m.kind <> 'internal' AND m.span && v_span;

  <<tries>>
  FOR v_try IN 1..3 LOOP
    v_free := v_stretches;
    v_ids := '{}';
    v_places := '{}';
    FOR s IN SELECT i.id, i.ended_at - i.started_at AS len FROM public.machine_internal_stops i
             WHERE i.machine_id = p_machine_id AND i.shift = p_shift AND i.shift_day = p_day
             ORDER BY (v_try = 3 AND i.id = p_last), len DESC, i.created_at, i.id LOOP
      v_place := NULL;
      SELECT tstzrange(upper(r) - s.len, upper(r)) INTO v_place
      FROM unnest(CASE WHEN v_try = 1 THEN v_free - v_breakdowns ELSE v_free END) r
      WHERE upper(r) - lower(r) >= s.len ORDER BY upper(r) - lower(r), upper(r) DESC LIMIT 1;
      CONTINUE tries WHEN v_place IS NULL;
      v_free := v_free - tstzmultirange(v_place);
      v_ids := v_ids || s.id;
      v_places := v_places || v_place;
    END LOOP;
    PERFORM set_config('cmms.arranging', 'on', true);
    UPDATE public.machine_internal_stops i SET started_at = lower(x.place), ended_at = upper(x.place)
    FROM unnest(v_ids, v_places) AS x(id, place) WHERE i.id = x.id AND i.started_at <> lower(x.place);
    PERFORM set_config('cmms.arranging', '', true);
    RETURN true;
  END LOOP;

  SELECT tstzrange(upper(r) - x.len, upper(r)) INTO v_place
  FROM (SELECT i.ended_at - i.started_at AS len FROM public.machine_internal_stops i WHERE i.id = p_last) x,
       unnest(private.gaps_between_stops(p_machine_id, p_day, p_shift, p_last)) r
  WHERE upper(r) - lower(r) >= x.len ORDER BY upper(r) - lower(r), upper(r) DESC LIMIT 1;
  IF v_place IS NULL THEN RETURN false; END IF;
  PERFORM set_config('cmms.arranging', 'on', true);
  UPDATE public.machine_internal_stops SET started_at = lower(v_place), ended_at = upper(v_place) WHERE id = p_last;
  PERFORM set_config('cmms.arranging', '', true);
  RETURN true;
END $$;

-- The shift up to now, without the stops whose times are known.
CREATE OR REPLACE FUNCTION private.free_of_exact_stops(p_machine_id text, p_day date, p_shift text) RETURNS tstzmultirange
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT tstzmultirange(w.span) - coalesce(
    (SELECT range_agg(tstzrange(i.started_at, i.ended_at)) FROM public.machine_internal_stops i
     WHERE i.machine_id = p_machine_id AND i.shift IS NULL AND tstzrange(i.started_at, i.ended_at) && w.span), '{}'::tstzmultirange)
  FROM (SELECT private.shift_span(p_day, p_shift) * tstzrange(NULL, now()) AS span) w
$$;

-- What is left of it beside the stops known by length, where they are now (p_id is left out).
CREATE OR REPLACE FUNCTION private.gaps_between_stops(p_machine_id text, p_day date, p_shift text, p_id uuid) RETURNS tstzmultirange
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT private.free_of_exact_stops(p_machine_id, p_day, p_shift) - coalesce(
    (SELECT range_agg(tstzrange(i.started_at, i.ended_at)) FROM public.machine_internal_stops i
     WHERE i.machine_id = p_machine_id AND i.shift = p_shift AND i.shift_day = p_day AND i.id <> p_id), '{}'::tstzmultirange)
$$;

-- The longest stop that still fits beside the ones already there (p_id is left out), in minutes.
CREATE OR REPLACE FUNCTION private.shift_room(p_machine_id text, p_day date, p_shift text, p_id uuid) RETURNS integer
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_free tstzmultirange := private.free_of_exact_stops(p_machine_id, p_day, p_shift);
  v_all_fit boolean := true;
  v_place tstzrange;
  s record;
BEGIN
  FOR s IN SELECT i.ended_at - i.started_at AS len FROM public.machine_internal_stops i
           WHERE i.machine_id = p_machine_id AND i.shift = p_shift AND i.shift_day = p_day AND i.id <> p_id
           ORDER BY len DESC, i.created_at, i.id LOOP
    v_place := NULL;
    SELECT tstzrange(upper(r) - s.len, upper(r)) INTO v_place FROM unnest(v_free) r
    WHERE upper(r) - lower(r) >= s.len ORDER BY upper(r) - lower(r), upper(r) DESC LIMIT 1;
    v_all_fit := v_place IS NOT NULL;
    EXIT WHEN NOT v_all_fit;
    v_free := v_free - tstzmultirange(v_place);
  END LOOP;
  -- As they would be laid out again, or as they lie now: whichever leaves the longer gap.
  RETURN coalesce((SELECT floor(extract(epoch FROM max(upper(r) - lower(r))) / 60) FROM (
    SELECT unnest(v_free) AS r WHERE v_all_fit
    UNION ALL SELECT unnest(private.gaps_between_stops(p_machine_id, p_day, p_shift, p_id))) x), 0);
END $$;

-- An exact stop has come or changed: the shifts it touches make room where they can.
CREATE OR REPLACE FUNCTION private.arrange_shifts_around(p_machine_id text, p_from timestamptz, p_to timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  s record;
BEGIN
  FOR s IN SELECT i.id, i.shift_day, i.shift FROM public.machine_internal_stops i
           WHERE i.machine_id = p_machine_id AND i.shift IS NOT NULL AND tstzrange(i.started_at, i.ended_at) && tstzrange(p_from, p_to)
           ORDER BY i.started_at LOOP
    PERFORM private.arrange_shift_stops(p_machine_id, s.shift_day, s.shift, s.id);
  END LOOP;
END $$;
REVOKE ALL ON FUNCTION private.arrange_shift_stops(text, date, text, uuid), private.free_of_exact_stops(text, date, text),
  private.gaps_between_stops(text, date, text, uuid),
  private.shift_room(text, date, text, uuid), private.arrange_shifts_around(text, timestamptz, timestamptz) FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_log_setup_change ON public.machine_internal_stops;
CREATE TRIGGER trg_log_setup_change AFTER INSERT OR UPDATE OR DELETE ON public.machine_internal_stops FOR EACH ROW
  WHEN (coalesce(current_setting('cmms.arranging', true), '') <> 'on') EXECUTE FUNCTION private.log_setup_change();

-- The admin corrects a stop: the length when only the shift is known, the times otherwise.
-- Only through here, because a stop known by its shift may have moved since the page was opened.
CREATE OR REPLACE FUNCTION public.rpc_admin_update_stop(
  p_id uuid, p_category text, p_reason text, p_minutes integer DEFAULT NULL, p_started_at timestamptz DEFAULT NULL, p_ended_at timestamptz DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_machine text;
  v public.machine_internal_stops;
  v_len interval;
  v_from timestamptz;
  v_to timestamptz;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING errcode = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT machine_id INTO v_machine FROM public.machine_internal_stops WHERE id = p_id;
  IF v_machine IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended('internal_stop:' || v_machine, 0));
    SELECT * INTO v FROM public.machine_internal_stops WHERE id = p_id;
  END IF;
  IF v.id IS NULL THEN RAISE EXCEPTION 'NOT_FOUND: internal stop' USING errcode = 'P0002'; END IF;

  IF v.shift IS NOT NULL THEN
    IF p_minutes NOT BETWEEN 1 AND 1440 THEN RAISE EXCEPTION 'VALIDATION: minutes' USING errcode = '22023'; END IF;
    v_len := coalesce(make_interval(mins => p_minutes), v.ended_at - v.started_at);
    UPDATE public.machine_internal_stops SET category = p_category, reason = left(coalesce(p_reason, ''), 500), ended_at = started_at + v_len WHERE id = p_id;
    IF NOT private.arrange_shift_stops(v.machine_id, v.shift_day, v.shift, p_id) AND v_len > v.ended_at - v.started_at THEN
      RAISE EXCEPTION 'VALIDATION: shift_full %', private.shift_room(v.machine_id, v.shift_day, v.shift, p_id) USING errcode = '22023';
    END IF;
  ELSE
    v_from := coalesce(p_started_at, v.started_at);
    v_to := coalesce(p_ended_at, v.ended_at);
    IF v_to <= v_from OR v_to - v_from > interval '24 hours' THEN RAISE EXCEPTION 'VALIDATION: invalid time range' USING errcode = '22023'; END IF;
    UPDATE public.machine_internal_stops SET category = p_category, reason = left(coalesce(p_reason, ''), 500), started_at = v_from, ended_at = v_to WHERE id = p_id;
    PERFORM private.arrange_shifts_around(v.machine_id, v_from, v_to);
  END IF;
END $$;
REVOKE ALL ON FUNCTION public.rpc_admin_update_stop(uuid, text, text, integer, timestamptz, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_admin_update_stop(uuid, text, text, integer, timestamptz, timestamptz) TO authenticated;
REVOKE UPDATE (started_at, ended_at, category, reason) ON public.machine_internal_stops FROM authenticated;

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

  v_end := least(upper(private.shift_span(p_day, p_shift)), now());
  INSERT INTO public.machine_internal_stops (command_id, machine_id, started_at, ended_at, category, reason, created_by, shift, shift_day)
  VALUES (p_command_id, p_machine_id, v_end - make_interval(mins => p_minutes), v_end, 'internal', left(v_reason, 500), auth.uid(), p_shift, p_day)
  RETURNING id INTO v_id;
  IF NOT private.arrange_shift_stops(p_machine_id, p_day, p_shift, v_id) THEN
    -- With the minutes one more stop can take, for the pages to show. The insert goes with it.
    RAISE EXCEPTION 'VALIDATION: shift_full %', private.shift_room(p_machine_id, p_day, p_shift, v_id) USING errcode = '22023';
  END IF;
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

-- A maintenance engineer opens any machine of their factory and sees all that stopped it,
-- its internal stops too. The others keep to their own departments.
ALTER POLICY internal_stops_select ON public.machine_internal_stops USING (
  (SELECT upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER', 'MAINTENANCE_ENGINEER'))
  OR created_by = (SELECT auth.uid())
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) IN ('PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'OPERATOR'))
      AND machine_id IN (SELECT private.my_owned_machine_ids()))
);

-- A break is the cause people asked for that the list did not have.
UPDATE public.app_settings SET value = jsonb_insert(value::jsonb, '{1}', '"راحة"', true)::text
WHERE key = 'internal_stop_reasons' AND NOT value::jsonb ? 'راحة' AND jsonb_array_length(value::jsonb) < 200;
-- No longer on trial. Whoever switched it off keeps it off.
UPDATE public.app_settings SET value = jsonb_set(value::jsonb, '{internal_stops}', '"on"')::text
WHERE key = 'features' AND coalesce(value::jsonb ->> 'internal_stops', 'trial') = 'trial';

NOTIFY pgrst, 'reload schema';
