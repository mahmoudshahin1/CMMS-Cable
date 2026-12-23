-- What really happens in a shift, written on the order:
-- the kind of work, why it waits, whether the machine runs in part, who helps, and photos before and after.
-- And for the shift itself: how many technicians there were, and its notes.

ALTER TABLE public.work_orders
  ADD COLUMN IF NOT EXISTS work_kind text NOT NULL DEFAULT 'repair' CHECK (work_kind IN ('repair', 'machining', 'welding', 'other')),
  ADD COLUMN IF NOT EXISTS hold_reason text CHECK (hold_reason IN ('spare_part', 'purchase', 'making', 'material', 'decision', 'technician_busy')),
  ADD COLUMN IF NOT EXISTS hold_since timestamptz,
  ADD COLUMN IF NOT EXISTS running_percent smallint CHECK (running_percent BETWEEN 1 AND 99),
  ADD COLUMN IF NOT EXISTS partial_since timestamptz;
UPDATE public.work_orders SET hold_reason = 'spare_part', hold_since = updated_at WHERE status = 'pendingParts' AND hold_reason IS NULL;

ALTER TABLE public.work_order_attachments ADD COLUMN IF NOT EXISTS phase text NOT NULL DEFAULT 'before' CHECK (phase IN ('before', 'after'));

CREATE TABLE IF NOT EXISTS public.work_order_holds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  work_order_id uuid NOT NULL REFERENCES public.work_orders(id) ON DELETE CASCADE,
  reason text NOT NULL CHECK (reason IN ('spare_part', 'purchase', 'making', 'material', 'decision', 'technician_busy')),
  note text NOT NULL DEFAULT '',
  started_at timestamptz NOT NULL DEFAULT now(),
  ended_at timestamptz,
  started_by uuid REFERENCES auth.users(id) ON DELETE SET NULL
);
CREATE INDEX IF NOT EXISTS idx_wo_holds_order ON public.work_order_holds (work_order_id);
CREATE INDEX IF NOT EXISTS idx_wo_holds_time ON public.work_order_holds (started_at, ended_at);
INSERT INTO public.work_order_holds (work_order_id, reason, started_at)
  SELECT id, hold_reason, hold_since FROM public.work_orders w WHERE status = 'pendingParts'
  AND NOT EXISTS (SELECT 1 FROM public.work_order_holds h WHERE h.work_order_id = w.id);

CREATE TABLE IF NOT EXISTS public.work_order_helpers (
  work_order_id uuid NOT NULL REFERENCES public.work_orders(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  added_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  added_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (work_order_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_wo_helpers_user ON public.work_order_helpers (user_id);

CREATE TABLE IF NOT EXISTS public.shift_crew (
  day date NOT NULL,
  shift text NOT NULL CHECK (shift IN ('shift1', 'shift2', 'shift3')),
  factory_code text NOT NULL REFERENCES public.factories(code) ON UPDATE CASCADE,
  technicians smallint NOT NULL CHECK (technicians BETWEEN 0 AND 200),
  saved_by uuid DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE SET NULL,
  saved_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (day, shift, factory_code)
);

CREATE TABLE IF NOT EXISTS public.shift_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  factory_code text NOT NULL REFERENCES public.factories(code) ON UPDATE CASCADE,
  day date NOT NULL,
  shift text NOT NULL,
  work_order_id uuid REFERENCES public.work_orders(id) ON DELETE CASCADE,
  body text NOT NULL CHECK (char_length(btrim(body)) BETWEEN 1 AND 500),
  author uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_shift_notes_day ON public.shift_notes (day, shift);
CREATE INDEX IF NOT EXISTS idx_shift_notes_order ON public.shift_notes (work_order_id) WHERE work_order_id IS NOT NULL;

-- Time spent on these is not maintenance's own.
CREATE OR REPLACE FUNCTION private.hold_is_outside(p_reason text) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path = ''
AS $$ SELECT coalesce(p_reason IN ('spare_part', 'purchase', 'making', 'material'), false) $$;

CREATE OR REPLACE FUNCTION private.shift_span(p_day date, p_shift text) RETURNS tstzrange
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  WITH c AS (SELECT coalesce(private.setting('shifts')::jsonb, '{"shift1":"07:30","shift2":"15:30","shift3":"23:30"}'::jsonb) AS v),
       t AS (SELECT (v ->> p_shift)::time AS starts,
                    (v ->> CASE p_shift WHEN 'shift1' THEN 'shift2' WHEN 'shift2' THEN 'shift3' ELSE 'shift1' END)::time AS ends FROM c)
  SELECT tstzrange((p_day + starts) AT TIME ZONE 'Africa/Cairo',
                   (p_day + ends + CASE WHEN ends <= starts THEN interval '1 day' ELSE interval '0' END) AT TIME ZONE 'Africa/Cairo') FROM t
$$;
-- The day a moment belongs to: after midnight the night shift is still yesterday's.
CREATE OR REPLACE FUNCTION private.shift_day(p_ts timestamptz) RETURNS date
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT CASE WHEN p_ts <@ private.shift_span(d - 1, 'shift3') THEN d - 1 ELSE d END
  FROM (SELECT (p_ts AT TIME ZONE 'Africa/Cairo')::date AS d) x
$$;

CREATE OR REPLACE FUNCTION private.shift_note_stamp() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$ BEGIN
  NEW.created_at := now();
  NEW.day := private.shift_day(now());
  NEW.shift := private.cairo_shift_at(now());
  IF NEW.work_order_id IS NOT NULL THEN
    SELECT m.factory_code INTO NEW.factory_code FROM public.work_orders w JOIN public.machines m ON m.id = w.machine_id WHERE w.id = NEW.work_order_id;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_shift_note_stamp ON public.shift_notes;
CREATE TRIGGER trg_shift_note_stamp BEFORE INSERT ON public.shift_notes FOR EACH ROW EXECUTE FUNCTION private.shift_note_stamp();

-- Maintenance, production leads and the plant manager follow the shift.
CREATE OR REPLACE FUNCTION private.follows_shift() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$ SELECT private.can('order_assign') OR private.can('order_execute') OR private.is_production_side()
          OR upper(coalesce(private.current_app_role(), '')) IN ('ADMIN', 'PLANT_MANAGER') $$;

DO $$ DECLARE t text; BEGIN
  FOREACH t IN ARRAY ARRAY['work_order_holds', 'work_order_helpers', 'shift_crew', 'shift_notes'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
    EXECUTE format('GRANT SELECT ON public.%I TO authenticated', t);
    EXECUTE format('GRANT ALL ON public.%I TO service_role', t);
    EXECUTE format('CREATE POLICY block_until_password_changed ON public.%I AS RESTRICTIVE FOR ALL TO authenticated USING (NOT (SELECT private.must_change_password())) WITH CHECK (NOT private.must_change_password())', t);
  END LOOP;
END $$;
CREATE POLICY holds_read ON public.work_order_holds FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.work_orders w WHERE w.id = work_order_id));
CREATE POLICY helpers_read ON public.work_order_helpers FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.work_orders w WHERE w.id = work_order_id));
CREATE POLICY crew_read ON public.shift_crew FOR SELECT TO authenticated USING ((SELECT private.follows_shift()) AND factory_code IN (SELECT private.my_factory_codes()));
CREATE POLICY crew_add ON public.shift_crew FOR INSERT TO authenticated WITH CHECK (private.can('order_assign') AND private.can_access_factory(factory_code) AND saved_by = auth.uid());
CREATE POLICY crew_change ON public.shift_crew FOR UPDATE TO authenticated USING (private.can('order_assign') AND private.can_access_factory(factory_code)) WITH CHECK (private.can('order_assign') AND private.can_access_factory(factory_code) AND saved_by = auth.uid());
CREATE POLICY notes_read ON public.shift_notes FOR SELECT TO authenticated USING ((SELECT private.follows_shift()) AND factory_code IN (SELECT private.my_factory_codes()));
CREATE POLICY notes_add ON public.shift_notes FOR INSERT TO authenticated WITH CHECK (private.follows_shift() AND private.can_access_factory(factory_code) AND author = auth.uid() AND (work_order_id IS NULL OR private.can_view_work_order(work_order_id)));
CREATE POLICY notes_delete ON public.shift_notes FOR DELETE TO authenticated USING ((author = auth.uid() AND created_at > now() - interval '1 day') OR private.is_admin());
GRANT INSERT, UPDATE ON public.shift_crew TO authenticated;
GRANT INSERT, DELETE ON public.shift_notes TO authenticated;
ALTER PUBLICATION supabase_realtime ADD TABLE public.shift_notes;

CREATE OR REPLACE FUNCTION private.my_track_order_ids()
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ SELECT t.work_order_id FROM public.work_order_specialty_tracks t WHERE t.assigned_to = auth.uid()
  UNION SELECT h.work_order_id FROM public.work_order_helpers h WHERE h.user_id = auth.uid() $function$;

CREATE OR REPLACE FUNCTION private.keep_order_facts()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.status = OLD.status OR current_setting('cmms.flow_override', true) = 'on' THEN RETURN NEW; END IF;

  IF OLD.status IN ('completed', 'verified', 'verifiedClosed') AND NEW.status IN ('open', 'assigned', 'inProgress', 'pendingParts') THEN
    IF NEW.type = 'breakdown' AND OLD.partial_since IS NULL THEN
      INSERT INTO public.work_order_past_stops (work_order_id, machine_id, started_at, ended_at)
      VALUES (OLD.id, OLD.machine_id, coalesce(OLD.down_since, OLD.created_at),
              greatest(coalesce(OLD.down_since, OLD.created_at), coalesce(OLD.completed_at, OLD.closed_at, OLD.updated_at)));
    END IF;
    IF NEW.type = 'breakdown' THEN
      NEW.down_since := now();
      NEW.partial_since := NULL;
      NEW.running_percent := NULL;
    END IF;
    NEW.completed_at := NULL;
    NEW.closed_at := NULL;
    NEW.closed_by := NULL;
    NEW.downtime_minutes := NULL;
    -- Opened again: a lead gives it out again, like a new one.
    IF NEW.status = 'open' THEN NEW.assigned_to_technician_id := NULL; END IF;
  END IF;

  -- The waiting is over. What was not maintenance's own time is given back to the due date.
  IF OLD.status = 'pendingParts' THEN
    UPDATE public.work_order_holds SET ended_at = now() WHERE work_order_id = NEW.id AND ended_at IS NULL;
    IF NEW.due_at IS NOT NULL AND NEW.due_at = OLD.due_at AND OLD.hold_since IS NOT NULL AND private.hold_is_outside(OLD.hold_reason) THEN
      NEW.due_at := NEW.due_at + (now() - OLD.hold_since);
    END IF;
    NEW.hold_reason := NULL;
    NEW.hold_since := NULL;
  END IF;

  -- The stop ended when the machine went back in part, not when the order was finished.
  IF NEW.status = 'completed' AND NEW.type = 'breakdown'
     AND (NEW.partial_since IS NOT NULL OR EXISTS (SELECT 1 FROM public.work_order_events e WHERE e.work_order_id = NEW.id AND e.event_type = 'PARTIAL_RUN'))
     AND coalesce(NEW.downtime_minutes, 2147483647) >= floor(extract(epoch FROM now() - NEW.created_at) / 60) - 1 THEN
    NEW.downtime_minutes := round((
      coalesce((SELECT sum(extract(epoch FROM s.ended_at - s.started_at)) FROM public.work_order_past_stops s WHERE s.work_order_id = NEW.id), 0)
      + CASE WHEN NEW.partial_since IS NULL THEN extract(epoch FROM now() - coalesce(NEW.down_since, NEW.created_at)) ELSE 0 END) / 60);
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
  v_has_partial BOOLEAN;
BEGIN
  -- When a breakdown work order is created, machine enters maintenance downtime
  IF NEW.type = 'breakdown' AND (TG_OP = 'INSERT' OR (NEW.status = 'open' AND OLD.status IN ('completed', 'verified', 'verifiedClosed'))) THEN
    UPDATE public.machines
    SET status = 'downtimeMaintenance',
        updated_at = NOW()
    WHERE id = NEW.machine_id;

  -- Started in part, or stopped again. Another full stop on the same machine keeps it stopped.
  ELSIF TG_OP = 'UPDATE' AND NEW.running_percent IS DISTINCT FROM OLD.running_percent
        AND NEW.status IN ('open', 'assigned', 'inProgress', 'pendingParts') THEN
    UPDATE public.machines
    SET status = CASE
          WHEN NEW.running_percent IS NULL THEN CASE WHEN NEW.status IN ('inProgress', 'pendingParts') THEN 'underRepair' ELSE 'downtimeMaintenance' END
          WHEN EXISTS (SELECT 1 FROM public.work_orders o WHERE o.machine_id = NEW.machine_id AND o.id <> NEW.id AND o.type = 'breakdown'
                       AND o.running_percent IS NULL AND o.status IN ('open', 'assigned', 'inProgress', 'pendingParts')) THEN status
          ELSE 'partial' END,
        updated_at = NOW()
    WHERE id = NEW.machine_id;

  -- When work order moves to inProgress, machine enters underRepair
  ELSIF NEW.status = 'inProgress' AND NEW.running_percent IS NULL AND (TG_OP = 'INSERT' OR OLD.status <> 'inProgress') THEN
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
        AND running_percent IS NULL
        AND status IN ('open', 'assigned', 'inProgress', 'pendingParts')
    ) INTO v_has_active_breakdown;
    SELECT EXISTS (
      SELECT 1 FROM public.work_orders
      WHERE machine_id = NEW.machine_id AND id <> NEW.id AND running_percent IS NOT NULL
        AND status IN ('open', 'assigned', 'inProgress', 'pendingParts')
    ) INTO v_has_partial;

    -- Only restore running status if NO OTHER active breakdown remains
    IF NOT v_has_active_breakdown THEN
      UPDATE public.machines
      SET status = CASE WHEN v_has_partial THEN 'partial' ELSE 'running' END,
          last_maintenance_at = COALESCE(NEW.closed_at, NEW.completed_at, NOW()),
          updated_at = NOW()
      WHERE id = NEW.machine_id;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

DROP FUNCTION IF EXISTS public.rpc_set_pending_parts(uuid, uuid, integer, text, text, text, timestamptz);
CREATE OR REPLACE FUNCTION public.rpc_set_pending_parts(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_note text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now(), p_reason text DEFAULT 'spare_part'::text)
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
  v_reason TEXT := coalesce(nullif(trim(p_reason), ''), 'spare_part');
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();
  IF NOT (private.can('order_execute') OR private.can('order_assign')) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only assigned Maintenance staff can set waiting for parts' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_reason NOT IN ('spare_part', 'purchase', 'making', 'material', 'decision', 'technician_busy') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: unknown_hold_reason' USING errcode = 'P0001';
  END IF;
  -- The reason says enough by itself; phones that do not send one must still explain.
  IF v_note IS NULL AND v_reason = 'spare_part' THEN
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
  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id AND NOT private.can('order_assign')
     AND NOT EXISTS (SELECT 1 FROM private.my_track_order_ids() t WHERE t = p_wo_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;
  IF v_current_wo.status <> 'inProgress' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot set pendingParts from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'pendingParts',
      hold_reason = v_reason,
      hold_since = v_server_time,
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;
  INSERT INTO public.work_order_holds (work_order_id, reason, note, started_at, started_by)
  VALUES (p_wo_id, v_reason, coalesce(v_note, ''), v_server_time, v_caller_id);

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'WAITING_FOR_PARTS', v_caller_id,
    p_occurred_at, v_server_time, 'inProgress', 'pendingParts',
    jsonb_build_object('note', v_note, 'reason', v_reason),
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
REVOKE ALL ON FUNCTION public.rpc_set_pending_parts(uuid, uuid, integer, text, text, text, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_set_pending_parts(uuid, uuid, integer, text, text, text, timestamptz, text) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.rpc_add_work_order_attachment(uuid, uuid, text, text);
CREATE OR REPLACE FUNCTION public.rpc_add_work_order_attachment(p_command_id uuid, p_wo_id uuid, p_storage_path text, p_kind text DEFAULT 'photo'::text, p_phase text DEFAULT NULL::text)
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
    work_order_id, kind, storage_path, uploaded_by, created_at, phase
  ) VALUES (
    p_wo_id, v_kind, v_clean_path, v_caller_id, v_server_time,
    CASE WHEN p_phase IN ('before', 'after') THEN p_phase WHEN v_wo_status IN ('completed', 'verified', 'verifiedClosed') THEN 'after' ELSE 'before' END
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
REVOKE ALL ON FUNCTION public.rpc_add_work_order_attachment(uuid, uuid, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_add_work_order_attachment(uuid, uuid, text, text, text) TO authenticated, service_role;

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

CREATE OR REPLACE VIEW public.v_machine_stops WITH (security_invoker = true) AS
SELECT o.machine_id,
    'breakdown'::text AS kind,
    tstzrange(COALESCE(o.down_since, o.created_at), GREATEST(COALESCE(o.down_since, o.created_at),
        CASE
            WHEN (o.status = ANY (ARRAY['completed'::text, 'verified'::text, 'verifiedClosed'::text])) THEN COALESCE(o.completed_at, o.closed_at, o.updated_at)
            ELSE now()
        END)) AS span
   FROM work_orders o
  WHERE (o.type = 'breakdown'::text) AND o.partial_since IS NULL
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

-- The machine runs in part (1 to 99), or stopped again (null). The order stays open either way.
CREATE OR REPLACE FUNCTION public.rpc_set_running(p_command_id uuid, p_wo_id uuid, p_percent integer DEFAULT NULL, p_note text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_me uuid := auth.uid();
  v_old public.work_orders;
  v_done jsonb;
  v_now timestamptz := now();
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_me IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT result INTO v_done FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_done IS NOT NULL THEN RETURN v_done; END IF;
  IF p_percent IS NOT NULL AND p_percent NOT BETWEEN 1 AND 99 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: running_percent' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_old FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND OR NOT private.can_view_work_order(p_wo_id) THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING ERRCODE = 'P0002';
  END IF;
  IF NOT (private.can('order_assign')
          OR (private.can('order_execute') AND (v_old.assigned_to_technician_id = v_me OR p_wo_id IN (SELECT private.my_track_order_ids())))
          OR (private.can('order_test') AND private.user_owns_department(v_me, private.machine_department(v_old.machine_id)))) THEN
    RAISE EXCEPTION 'FORBIDDEN: not on this work order' USING ERRCODE = '42501';
  END IF;
  IF v_old.status NOT IN ('open', 'assigned', 'inProgress', 'pendingParts') OR v_old.type NOT IN ('breakdown', 'corrective') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: running state of a % order in status %', v_old.type, v_old.status USING ERRCODE = 'P0001';
  END IF;

  IF p_percent IS NOT NULL AND v_old.partial_since IS NULL AND v_old.type = 'breakdown' THEN
    INSERT INTO public.work_order_past_stops (work_order_id, machine_id, started_at, ended_at)
    VALUES (v_old.id, v_old.machine_id, coalesce(v_old.down_since, v_old.created_at), greatest(coalesce(v_old.down_since, v_old.created_at), v_now));
  END IF;
  UPDATE public.work_orders
  SET running_percent = p_percent,
      partial_since = CASE WHEN p_percent IS NULL THEN NULL ELSE coalesce(partial_since, v_now) END,
      down_since = CASE WHEN p_percent IS NULL AND v_old.partial_since IS NOT NULL THEN v_now ELSE down_since END,
      version = version + 1, updated_at = v_now
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
  VALUES (gen_random_uuid(), p_wo_id, p_command_id, CASE WHEN p_percent IS NULL THEN 'STOPPED_AGAIN' ELSE 'PARTIAL_RUN' END, v_me, v_now, v_now, v_old.status, v_old.status,
          jsonb_strip_nulls(jsonb_build_object('percent', p_percent, 'note', nullif(btrim(coalesce(p_note, '')), ''))));
  SELECT to_jsonb(w) INTO v_done FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (command_id, work_order_id, command_type, actor_id, created_at, processed_at, result)
  VALUES (p_command_id, p_wo_id, 'SET_RUNNING', v_me, v_now, v_now, v_done);
  RETURN v_done;
END $$;

-- Everyone else who works on the order, as one list.
CREATE OR REPLACE FUNCTION public.rpc_set_order_helpers(p_wo_id uuid, p_users uuid[]) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_status text; v_new uuid[]; v_old uuid[];
BEGIN
  PERFORM private.assert_password_changed();
  IF NOT private.can('order_assign') THEN RAISE EXCEPTION 'FORBIDDEN: Only Maintenance Leads can assign work orders' USING ERRCODE = '42501'; END IF;
  SELECT status INTO v_status FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF v_status IS NULL OR NOT private.can_view_work_order(p_wo_id) THEN RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING ERRCODE = 'P0002'; END IF;
  IF v_status IN ('verified', 'verifiedClosed') THEN RAISE EXCEPTION 'ILLEGAL_STATE: order is closed' USING ERRCODE = 'P0001'; END IF;
  SELECT coalesce(array_agg(DISTINCT u.id), '{}') INTO v_new FROM public.user_profiles u
  JOIN public.work_orders w ON w.id = p_wo_id
  WHERE u.id = ANY (coalesce(p_users, '{}')) AND u.id IS DISTINCT FROM w.assigned_to_technician_id;
  IF EXISTS (SELECT 1 FROM public.user_profiles u WHERE u.id = ANY (v_new) AND NOT (u.is_active AND private.role_has(u.role, 'order_execute'))) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_assignee_role' USING ERRCODE = 'P0001';
  END IF;
  SELECT coalesce(array_agg(user_id), '{}') INTO v_old FROM public.work_order_helpers WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_helpers WHERE work_order_id = p_wo_id AND NOT user_id = ANY (v_new);
  INSERT INTO public.work_order_helpers (work_order_id, user_id, added_by) SELECT p_wo_id, x, auth.uid() FROM unnest(v_new) x ON CONFLICT DO NOTHING;
  IF NOT (v_old @> v_new AND v_new @> v_old) THEN
    UPDATE public.work_orders SET updated_at = now() WHERE id = p_wo_id;  -- open screens read the order again
    INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
    VALUES (gen_random_uuid(), p_wo_id, 'HELPERS_CHANGED', auth.uid(), now(), now(), v_status, v_status,
            jsonb_build_object('names', coalesce((SELECT string_agg(full_name, '، ' ORDER BY full_name) FROM public.user_profiles WHERE id = ANY (v_new)), '')));
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.rpc_set_order_kind(p_wo_id uuid, p_kind text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_status text;
BEGIN
  PERFORM private.assert_password_changed();
  IF p_kind NOT IN ('repair', 'machining', 'welding', 'other') THEN RAISE EXCEPTION 'INVALID_ARGUMENT: work_kind' USING ERRCODE = 'P0001'; END IF;
  SELECT status INTO v_status FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF v_status IS NULL OR NOT private.can_view_work_order(p_wo_id) THEN RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING ERRCODE = 'P0002'; END IF;
  IF NOT (private.can('order_assign') OR EXISTS (SELECT 1 FROM public.work_orders w WHERE w.id = p_wo_id AND w.assigned_to_technician_id = auth.uid())) THEN
    RAISE EXCEPTION 'FORBIDDEN: not on this work order' USING ERRCODE = '42501';
  END IF;
  IF v_status = 'verifiedClosed' THEN RAISE EXCEPTION 'ILLEGAL_STATE: order is closed' USING ERRCODE = 'P0001'; END IF;
  UPDATE public.work_orders SET work_kind = p_kind, version = version + 1, updated_at = now() WHERE id = p_wo_id AND work_kind <> p_kind;
  IF FOUND THEN
    INSERT INTO public.work_order_events (id, work_order_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload)
    VALUES (gen_random_uuid(), p_wo_id, 'KIND_SET', auth.uid(), now(), now(), v_status, v_status, jsonb_build_object('work_kind', p_kind));
  END IF;
END $$;

-- Every order a person is on now: their own, their half, or helping.
CREATE OR REPLACE FUNCTION private.people_on_orders() RETURNS TABLE (user_id uuid, work_order_id uuid, working boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT x.user_id, x.id, bool_or(x.working) FROM (
    SELECT w.assigned_to_technician_id AS user_id, w.id, w.status = 'inProgress' AS working FROM public.work_orders w
    WHERE w.status IN ('assigned', 'inProgress', 'pendingParts') AND w.assigned_to_technician_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM public.work_order_specialty_tracks t WHERE t.work_order_id = w.id AND t.assigned_to = w.assigned_to_technician_id)
    UNION ALL
    SELECT t.assigned_to, w.id, t.status = 'inProgress' AND w.status = 'inProgress' FROM public.work_order_specialty_tracks t JOIN public.work_orders w ON w.id = t.work_order_id
    WHERE t.assigned_to IS NOT NULL AND t.status IN ('assigned', 'inProgress') AND w.status IN ('assigned', 'inProgress', 'pendingParts')
    UNION ALL
    SELECT h.user_id, w.id, w.status = 'inProgress' FROM public.work_order_helpers h JOIN public.work_orders w ON w.id = h.work_order_id
    WHERE w.status IN ('assigned', 'inProgress', 'pendingParts')
  ) x GROUP BY x.user_id, x.id
$$;

CREATE OR REPLACE FUNCTION public.rpc_technicians_load()
RETURNS TABLE (id uuid, full_name text, role text, specialty text, orders integer, working_on text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT u.id, u.full_name, upper(u.role), lower(coalesce(u.specialty, '')), count(p.work_order_id)::int,
         coalesce(string_agg(w.code, '، ' ORDER BY w.code) FILTER (WHERE p.working), '')
  FROM public.user_profiles u
  LEFT JOIN private.people_on_orders() p ON p.user_id = u.id
  LEFT JOIN public.work_orders w ON w.id = p.work_order_id
  WHERE private.can('order_assign') AND u.is_active AND private.role_has(u.role, 'order_execute')
  GROUP BY u.id ORDER BY count(p.work_order_id) FILTER (WHERE p.working), count(p.work_order_id), u.full_name
$$;

CREATE OR REPLACE FUNCTION public.rpc_shift_summary(p_day date DEFAULT NULL, p_shift text DEFAULT NULL, p_factory text DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_day date := coalesce(p_day, private.shift_day(now()));
  v_shift text := coalesce(p_shift, private.cairo_shift_at(now()));
  v_span tstzrange;
  v_factories text[];
BEGIN
  IF NOT private.follows_shift() THEN RAISE EXCEPTION 'FORBIDDEN: shift summary' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF v_shift NOT IN ('shift1', 'shift2', 'shift3') THEN RAISE EXCEPTION 'INVALID_ARGUMENT: shift' USING ERRCODE = 'P0001'; END IF;
  v_span := private.shift_span(v_day, v_shift);
  SELECT coalesce(array_agg(f), '{}') INTO v_factories FROM private.my_factory_codes() f WHERE p_factory IS NULL OR f = p_factory;

  RETURN (
    WITH o AS (
      SELECT w.*, m.code AS machine_code, m.name AS machine_name FROM public.work_orders w JOIN public.machines m ON m.id = w.machine_id
      WHERE m.factory_code = ANY (v_factories)
    ), holds AS (
      SELECT h.*, extract(epoch FROM least(coalesce(h.ended_at, now()), upper(v_span), now()) - greatest(h.started_at, lower(v_span))) / 60 AS minutes
      FROM public.work_order_holds h JOIN o ON o.id = h.work_order_id
      WHERE h.started_at < upper(v_span) AND coalesce(h.ended_at, now()) > lower(v_span)
    ), did AS (
      SELECT e.actor_id, e.work_order_id, e.event_type FROM public.work_order_events e JOIN o ON o.id = e.work_order_id
      WHERE e.received_at >= lower(v_span) AND e.received_at < upper(v_span)
    ), people AS (
      SELECT u.id, u.full_name, lower(coalesce(u.specialty, '')) AS specialty,
             (SELECT count(DISTINCT d.work_order_id) FROM did d WHERE d.actor_id = u.id AND d.event_type IN ('REPAIR_COMPLETED', 'TRACK_COMPLETED')) AS finished,
             (SELECT count(*) FROM private.people_on_orders() p JOIN o ON o.id = p.work_order_id WHERE p.user_id = u.id) AS orders,
             coalesce((SELECT string_agg(o.code, '، ' ORDER BY o.code) FROM private.people_on_orders() p JOIN o ON o.id = p.work_order_id WHERE p.user_id = u.id AND p.working), '') AS working_on,
             EXISTS (SELECT 1 FROM did d WHERE d.actor_id = u.id) AS seen
      FROM public.user_profiles u WHERE u.is_active AND private.role_has(u.role, 'order_execute')
    )
    SELECT jsonb_build_object(
      'day', v_day, 'shift', v_shift, 'from', lower(v_span), 'to', upper(v_span), 'now', now() <@ v_span,
      'crew', (SELECT sum(c.technicians) FROM public.shift_crew c WHERE c.day = v_day AND c.shift = v_shift AND c.factory_code = ANY (v_factories)),
      'worked', (SELECT count(*) FROM people WHERE seen),
      'opened', (SELECT count(*) FROM o WHERE created_at >= lower(v_span) AND created_at < upper(v_span)),
      'finished', (SELECT count(*) FROM o WHERE completed_at >= lower(v_span) AND completed_at < upper(v_span)),
      'closed', (SELECT count(*) FROM o WHERE closed_at >= lower(v_span) AND closed_at < upper(v_span)),
      'open_now', (SELECT count(*) FROM o WHERE status IN ('open', 'assigned', 'inProgress', 'pendingParts')),
      'stopped_now', (SELECT count(DISTINCT machine_id) FROM o WHERE type = 'breakdown' AND running_percent IS NULL AND status IN ('open', 'assigned', 'inProgress', 'pendingParts')),
      'waiting', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', id, 'code', code, 'title', title, 'machine', machine_code, 'machine_id', machine_id, 'reason', hold_reason, 'since', hold_since,
                    'outside', private.hold_is_outside(hold_reason), 'note', coalesce((SELECT h.note FROM public.work_order_holds h WHERE h.work_order_id = o.id AND h.ended_at IS NULL ORDER BY h.started_at DESC LIMIT 1), '')) ORDER BY hold_since), '[]')
                  FROM o WHERE status = 'pendingParts'),
      'partial', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', id, 'code', code, 'title', title, 'machine', machine_code, 'machine_id', machine_id, 'percent', running_percent, 'since', partial_since) ORDER BY partial_since), '[]')
                  FROM o WHERE running_percent IS NOT NULL AND status IN ('open', 'assigned', 'inProgress', 'pendingParts')),
      'back_in_part', (SELECT count(DISTINCT work_order_id) FROM did WHERE event_type = 'PARTIAL_RUN'),
      'outside_minutes', (SELECT coalesce(round(sum(minutes)), 0) FROM holds WHERE private.hold_is_outside(reason)),
      'inside_minutes', (SELECT coalesce(round(sum(minutes)), 0) FROM holds WHERE NOT private.hold_is_outside(reason)),
      'people', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', full_name, 'specialty', specialty, 'finished', finished, 'orders', orders, 'working_on', working_on) ORDER BY finished DESC, orders DESC, full_name), '[]')
                 FROM people WHERE seen OR orders > 0)
    ));
END $$;

REVOKE ALL ON FUNCTION public.rpc_set_running(uuid, uuid, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_set_running(uuid, uuid, integer, text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.rpc_set_order_helpers(uuid, uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_set_order_helpers(uuid, uuid[]) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.rpc_set_order_kind(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_set_order_kind(uuid, text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.rpc_technicians_load() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_technicians_load() TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.rpc_shift_summary(date, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_shift_summary(date, text, text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION private.people_on_orders() FROM PUBLIC, anon, authenticated;
