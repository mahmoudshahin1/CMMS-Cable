-- An order that is waiting or running in part goes back to what the old version knows.
UPDATE public.machines SET status = 'underRepair' WHERE status = 'partial';
DROP FUNCTION IF EXISTS public.rpc_shift_summary(date, text, text), public.rpc_technicians_load(), public.rpc_set_order_kind(uuid, text), public.rpc_set_order_helpers(uuid, uuid[]), public.rpc_set_running(uuid, uuid, integer, text);
DROP FUNCTION IF EXISTS private.people_on_orders();
DROP FUNCTION IF EXISTS public.rpc_set_pending_parts(uuid, uuid, integer, text, text, text, timestamptz, text);
CREATE OR REPLACE FUNCTION public.rpc_set_pending_parts(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_note text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_note TEXT := NULLIF(TRIM(COALESCE(p_note, '')), '');
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();
  IF NOT private.can('order_execute') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only assigned Maintenance staff can set waiting for parts' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_note IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: note_required' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;
  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;
  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;
  IF v_current_wo.status <> 'inProgress' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot set pendingParts from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'pendingParts',
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'WAITING_FOR_PARTS', v_caller_id,
    p_occurred_at, v_server_time, 'inProgress', 'pendingParts',
    jsonb_build_object('note', v_note),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'SET_PENDING_PARTS', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;
REVOKE ALL ON FUNCTION public.rpc_set_pending_parts(uuid, uuid, integer, text, text, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_set_pending_parts(uuid, uuid, integer, text, text, text, timestamptz) TO authenticated, service_role;
DROP FUNCTION IF EXISTS public.rpc_add_work_order_attachment(uuid, uuid, text, text, text);
CREATE OR REPLACE FUNCTION public.rpc_add_work_order_attachment(p_command_id uuid, p_wo_id uuid, p_storage_path text, p_kind text DEFAULT 'photo'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_existing_cmd JSONB;
  v_clean_path TEXT := NULLIF(BTRIM(COALESCE(p_storage_path, '')), '');
  v_kind TEXT := LOWER(BTRIM(COALESCE(p_kind, '')));
  v_wo_status TEXT;
  v_att_row RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF v_kind NOT IN ('photo', 'voice') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_attachment_kind' USING errcode = 'P0001';
  END IF;

  IF v_clean_path IS NULL OR LEFT(v_clean_path, LENGTH(p_wo_id::TEXT) + 1) <> (p_wo_id::TEXT || '/') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: storage_path_prefix_mismatch' USING errcode = 'P0001';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'work-order-attachments' AND o.name = v_clean_path) THEN
    RAISE EXCEPTION 'NOT_FOUND: file_not_uploaded' USING errcode = 'P0002';
  END IF;

  IF NOT private.can_write_wo_attachment(v_clean_path) THEN
    RAISE EXCEPTION 'FORBIDDEN: cannot_attach_to_work_order' USING errcode = '42501';
  END IF;

  SELECT status INTO v_wo_status FROM public.work_orders WHERE id = p_wo_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  INSERT INTO public.work_order_attachments (
    work_order_id, kind, storage_path, uploaded_by, created_at
  ) VALUES (
    p_wo_id, v_kind, v_clean_path, v_caller_id, v_server_time
  )
  ON CONFLICT (storage_path) DO NOTHING
  RETURNING * INTO v_att_row;

  IF v_att_row IS NULL THEN
    SELECT * INTO v_att_row
    FROM public.work_order_attachments
    WHERE storage_path = v_clean_path;
  END IF;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, CASE v_kind WHEN 'voice' THEN 'VOICE_NOTE_ATTACHED' ELSE 'PHOTO_ATTACHED' END, v_caller_id,
    v_server_time, v_server_time, v_wo_status, v_wo_status,
    jsonb_build_object(
      'attachment_id', v_att_row.id,
      'storage_path', v_clean_path,
      'kind', v_kind
    )
  );

  v_result := to_jsonb(v_att_row);

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ADD_ATTACHMENT', v_caller_id, v_server_time, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;
REVOKE ALL ON FUNCTION public.rpc_add_work_order_attachment(uuid, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_add_work_order_attachment(uuid, uuid, text, text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION private.my_track_order_ids()
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT t.work_order_id FROM public.work_order_specialty_tracks t WHERE t.assigned_to = auth.uid() $function$;

CREATE OR REPLACE FUNCTION private.keep_order_facts()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.status = OLD.status OR current_setting('cmms.flow_override', true) = 'on' THEN RETURN NEW; END IF;

  IF OLD.status IN ('completed', 'verified', 'verifiedClosed') AND NEW.status IN ('open', 'assigned', 'inProgress', 'pendingParts') THEN
    IF NEW.type = 'breakdown' THEN
      INSERT INTO public.work_order_past_stops (work_order_id, machine_id, started_at, ended_at)
      VALUES (OLD.id, OLD.machine_id, coalesce(OLD.down_since, OLD.created_at),
              greatest(coalesce(OLD.down_since, OLD.created_at), coalesce(OLD.completed_at, OLD.closed_at, OLD.updated_at)));
      NEW.down_since := now();
    END IF;
    NEW.completed_at := NULL;
    NEW.closed_at := NULL;
    NEW.closed_by := NULL;
    NEW.downtime_minutes := NULL;
    -- Opened again: a lead gives it out again, like a new one.
    IF NEW.status = 'open' THEN NEW.assigned_to_technician_id := NULL; END IF;
  END IF;

  IF NEW.status = 'completed' AND EXISTS (SELECT 1 FROM public.work_order_specialty_tracks t
       WHERE t.work_order_id = NEW.id AND t.status <> 'completed' AND t.assigned_to IS NOT NULL AND t.assigned_to IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: incomplete_specialty_tracks' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION public.sync_machine_from_work_order()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_has_active_breakdown BOOLEAN;
BEGIN
  -- When a breakdown work order is created, machine enters maintenance downtime
  IF NEW.type = 'breakdown' AND (TG_OP = 'INSERT' OR (NEW.status = 'open' AND OLD.status IN ('completed', 'verified', 'verifiedClosed'))) THEN
    UPDATE public.machines
    SET status = 'downtimeMaintenance',
        updated_at = NOW()
    WHERE id = NEW.machine_id;

  -- When work order moves to inProgress, machine enters underRepair
  ELSIF NEW.status = 'inProgress' AND (TG_OP = 'INSERT' OR OLD.status <> 'inProgress') THEN
    UPDATE public.machines
    SET status = 'underRepair',
        updated_at = NOW()
    WHERE id = NEW.machine_id;

  -- When work order is completed or closed, check if ANY OTHER active breakdown ticket exists
  ELSIF (NEW.status IN ('completed', 'verified', 'verifiedClosed'))
        AND (TG_OP = 'UPDATE' AND OLD.status NOT IN ('completed', 'verified', 'verifiedClosed')) THEN

    -- Check if any other active breakdown ticket exists for this machine
    SELECT EXISTS (
      SELECT 1 FROM public.work_orders
      WHERE machine_id = NEW.machine_id
        AND id <> NEW.id
        AND type = 'breakdown'
        AND status IN ('open', 'assigned', 'inProgress', 'pendingParts')
    ) INTO v_has_active_breakdown;

    -- Only restore running status if NO OTHER active breakdown remains
    IF NOT v_has_active_breakdown THEN
      UPDATE public.machines
      SET status = 'running',
          last_maintenance_at = COALESCE(NEW.closed_at, NEW.completed_at, NOW()),
          updated_at = NOW()
      WHERE id = NEW.machine_id;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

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
    WHERE o.type = 'breakdown'
    UNION ALL
    -- The same order, before it came back.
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

CREATE OR REPLACE VIEW public.v_machine_stops WITH (security_invoker = true) AS
SELECT o.machine_id,
    'breakdown'::text AS kind,
    tstzrange(COALESCE(o.down_since, o.created_at), GREATEST(COALESCE(o.down_since, o.created_at),
        CASE
            WHEN (o.status = ANY (ARRAY['completed'::text, 'verified'::text, 'verifiedClosed'::text])) THEN COALESCE(o.completed_at, o.closed_at, o.updated_at)
            ELSE now()
        END)) AS span
   FROM work_orders o
  WHERE (o.type = 'breakdown'::text)
UNION ALL
 SELECT p.machine_id,
    'breakdown'::text AS kind,
    tstzrange(p.started_at, p.ended_at) AS span
   FROM work_order_past_stops p
UNION ALL
 SELECT l.machine_id,
        CASE
            WHEN (l.is_maintenance_requested OR (l.category = ANY (ARRAY['mechanicalBreakdown'::text, 'electricalBreakdown'::text, 'utilityFailure'::text]))) THEN 'breakdown'::text
            ELSE 'process'::text
        END AS kind,
    tstzrange(l.started_at, GREATEST(l.started_at, COALESCE(l.ended_at, now()))) AS span
   FROM downtime_logs l
UNION ALL
 SELECT s.machine_id,
    'internal'::text AS kind,
    tstzrange(s.started_at, s.ended_at) AS span
   FROM machine_internal_stops s;
DROP TABLE IF EXISTS public.shift_notes, public.shift_crew, public.work_order_helpers, public.work_order_holds;
DROP FUNCTION IF EXISTS private.shift_note_stamp(), private.follows_shift(), private.shift_day(timestamptz), private.shift_span(date, text), private.hold_is_outside(text);
ALTER TABLE public.work_order_attachments DROP COLUMN IF EXISTS phase;
ALTER TABLE public.work_orders DROP COLUMN IF EXISTS work_kind, DROP COLUMN IF EXISTS hold_reason, DROP COLUMN IF EXISTS hold_since, DROP COLUMN IF EXISTS running_percent, DROP COLUMN IF EXISTS partial_since;
