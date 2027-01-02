-- Stops logged by shift stay, with the clock times they were given.
DROP FUNCTION IF EXISTS public.rpc_log_shift_stop(uuid, text, date, text, integer, text);
DROP FUNCTION IF EXISTS public.rpc_admin_update_stop(uuid, text, text, integer, timestamptz, timestamptz);
GRANT UPDATE (started_at, ended_at, category, reason) ON public.machine_internal_stops TO authenticated;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.machine_internal_stops;
CREATE TRIGGER trg_log_setup_change AFTER INSERT OR UPDATE OR DELETE ON public.machine_internal_stops FOR EACH ROW EXECUTE FUNCTION private.log_setup_change();

-- As 20261223000001 wrote it.
CREATE OR REPLACE FUNCTION public.rpc_log_internal_stop(p_command_id uuid, p_machine_id text, p_started_at timestamp with time zone, p_ended_at timestamp with time zone, p_category text, p_reason text DEFAULT ''::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_role text := upper(coalesce(private.current_app_role(), ''));
  v_id uuid;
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
DROP FUNCTION IF EXISTS private.assert_may_log_stop(text);
DROP FUNCTION IF EXISTS private.arrange_shifts_around(text, timestamptz, timestamptz);
DROP FUNCTION IF EXISTS private.arrange_shift_stops(text, date, text, uuid);
DROP FUNCTION IF EXISTS private.shift_room(text, date, text, uuid);
DROP FUNCTION IF EXISTS private.gaps_between_stops(text, date, text, uuid);
DROP FUNCTION IF EXISTS private.free_of_exact_stops(text, date, text);

-- As 20261226000002 wrote it.
DROP FUNCTION IF EXISTS public.rpc_stop_events(timestamptz, timestamptz, text);
CREATE OR REPLACE FUNCTION public.rpc_stop_events(p_from timestamp with time zone, p_to timestamp with time zone)
 RETURNS TABLE(event_id uuid, work_order_id uuid, work_order_code text, machine_id text, code text, name text, department text, kind text, title text, cause text, action_taken text, technician text, status text, started_at timestamp with time zone, ended_at timestamp with time zone, hours numeric)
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
                THEN greatest(coalesce(o.down_since, o.created_at), coalesce(o.completed_at, o.closed_at, o.updated_at)) END AS ended_at
    FROM public.work_orders o
    WHERE o.type = 'breakdown' AND o.partial_since IS NULL
    UNION ALL
    -- The same order, before it came back, or before the machine ran in part.
    SELECT s.id, o.id, o.code, s.machine_id,
           CASE WHEN o.breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical') THEN o.breakdown_type ELSE 'unspecified' END,
           o.title, o.root_cause, o.actions_taken, o.assigned_to_technician_id, 'completed', s.started_at, s.ended_at
    FROM public.work_order_past_stops s JOIN public.work_orders o ON o.id = s.work_order_id
    UNION ALL
    SELECT s.id, NULL, NULL, s.machine_id, 'internal', s.reason, s.category, NULL, NULL, 'closed', s.started_at, s.ended_at
    FROM public.machine_internal_stops s
    UNION ALL
    -- Old downtime log entries that never became a work order.
    SELECT l.id, NULL, NULL, l.machine_id,
           CASE l.category WHEN 'mechanicalBreakdown' THEN 'mechanical' WHEN 'electricalBreakdown' THEN 'electrical'
                ELSE CASE WHEN l.is_maintenance_requested OR l.category = 'utilityFailure' THEN 'unspecified' ELSE 'internal' END END,
           l.reason, NULL, NULL, NULL, CASE WHEN l.ended_at IS NULL THEN 'open' ELSE 'closed' END, l.started_at, l.ended_at
    FROM public.downtime_logs l
    WHERE l.work_order_id IS NULL
  )
  SELECT e.event_id, e.work_order_id, e.work_order_code, m.id, m.code, m.name, m.department,
         e.kind, coalesce(e.title, ''), coalesce(e.cause, ''), coalesce(e.action_taken, ''), coalesce(p.full_name, ''), e.status,
         e.started_at, e.ended_at,
         round(extract(epoch FROM least(coalesce(e.ended_at, now()), p_to, now()) - greatest(e.started_at, p_from))::numeric / 3600, 2)
  FROM events e
  JOIN public.machines m ON m.id = e.machine_id
  LEFT JOIN public.user_profiles p ON p.id = e.person
  WHERE e.started_at < p_to AND e.started_at <= now() AND coalesce(e.ended_at, now()) >= p_from
  ORDER BY e.started_at DESC
  LIMIT 1000;
$function$;
REVOKE ALL ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_stop_events(timestamptz, timestamptz) TO authenticated;

-- As 20261222000007 wrote it.
ALTER POLICY internal_stops_select ON public.machine_internal_stops USING (
  (SELECT upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER'))
  OR created_by = (SELECT auth.uid())
  OR ((SELECT upper(coalesce(private.current_app_role(), '')) IN ('PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'MAINTENANCE_ENGINEER', 'OPERATOR'))
      AND machine_id IN (SELECT private.my_owned_machine_ids()))
);

ALTER TABLE public.machine_internal_stops DROP CONSTRAINT IF EXISTS internal_stop_shift_and_day, DROP COLUMN IF EXISTS shift, DROP COLUMN IF EXISTS shift_day;

-- The list of causes stays as it is: the admin may have changed it since. "On" goes back to
-- "trial" even if the admin had chosen it: the older version knows no more than the label.
UPDATE public.app_settings SET value = jsonb_set(value::jsonb, '{internal_stops}', '"trial"')::text
WHERE key = 'features' AND value::jsonb ->> 'internal_stops' = 'on';

NOTIFY pgrst, 'reload schema';
