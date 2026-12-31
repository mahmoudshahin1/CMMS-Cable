-- One trade per report.
--   * "both" is no longer offered; a report that still arrives that way (an older
--     phone) is recorded as mechanical, so it is not lost.
--   * a lead hands a fault to the other trade; the stop keeps counting.
--   * finishing asks for nothing, and giving a fault to a technician is hidden
--     (both can be switched back on in the admin pages).

CREATE OR REPLACE FUNCTION private.one_trade()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $$
BEGIN
  -- An admin edit of an old order keeps what it had.
  IF TG_OP = 'UPDATE' AND NEW.breakdown_type IS NOT DISTINCT FROM OLD.breakdown_type THEN RETURN NEW; END IF;
  IF NEW.breakdown_type = 'mechanical_electrical' THEN
    NEW.breakdown_type := 'mechanical';
    NEW.failure_categories := array_remove(coalesce(NEW.failure_categories, '{}'::text[]), 'electrical');
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_one_trade ON public.work_orders;
CREATE TRIGGER trg_one_trade BEFORE INSERT OR UPDATE OF breakdown_type ON public.work_orders
  FOR EACH ROW EXECUTE FUNCTION private.one_trade();

CREATE OR REPLACE FUNCTION private.one_trade_stop()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.category IS NOT DISTINCT FROM OLD.category THEN RETURN NEW; END IF;
  IF NEW.category = 'mechanical_electrical' THEN NEW.category := 'mechanical'; END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_one_trade_stop ON public.machine_internal_stops;
CREATE TRIGGER trg_one_trade_stop BEFORE INSERT OR UPDATE OF category ON public.machine_internal_stops
  FOR EACH ROW EXECUTE FUNCTION private.one_trade_stop();

CREATE OR REPLACE FUNCTION private.sync_wo_specialty_tracks(p_wo_id uuid, p_breakdown_type text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF p_breakdown_type IN ('mechanical', 'electrical', 'mechanical_electrical') THEN
    INSERT INTO public.work_order_specialty_tracks (work_order_id, specialty, status)
    VALUES (p_wo_id, CASE WHEN p_breakdown_type = 'electrical' THEN 'electrical' ELSE 'mechanical' END, 'open')
    ON CONFLICT (work_order_id, specialty) DO NOTHING;
  END IF;
END $$;

-- A supervisor of one trade does not start the other trade's fault: it is handed over first.
CREATE OR REPLACE FUNCTION private.trade_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_spec text;
BEGIN
  IF NEW.breakdown_type NOT IN ('mechanical', 'electrical')
     OR coalesce(private.current_app_role(), '') NOT IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR') THEN
    RETURN NEW;
  END IF;
  SELECT lower(btrim(coalesce(specialty, ''))) INTO v_spec FROM public.user_profiles WHERE id = auth.uid();
  IF v_spec IN ('mechanical', 'electrical') AND v_spec <> NEW.breakdown_type THEN
    RAISE EXCEPTION 'FORBIDDEN: this fault is with the % trade', NEW.breakdown_type USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_trade_guard ON public.work_orders;
CREATE TRIGGER trg_trade_guard BEFORE UPDATE OF status ON public.work_orders
  FOR EACH ROW WHEN (NEW.status = 'inProgress' AND OLD.status IN ('open', 'assigned'))
  EXECUTE FUNCTION private.trade_guard();

UPDATE public.app_settings
SET value = (value::jsonb || '{"require_root_cause": false}'::jsonb)::text
WHERE key = 'order_flow';

INSERT INTO public.app_settings (key, value) VALUES ('features', '{}') ON CONFLICT (key) DO NOTHING;
UPDATE public.app_settings
SET value = (value::jsonb || '{"technician_assign": "off"}'::jsonb)::text
WHERE key = 'features';

CREATE OR REPLACE FUNCTION public.rpc_transfer_order_trade(p_command_id uuid, p_wo_id uuid, p_to text, p_note text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_me uuid := auth.uid();
  v_role text;
  v_spec text;
  v_from text;
  v_old public.work_orders;
  v_done jsonb;
  v_now timestamptz := now();
  v_code text;
  v_title text;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_me IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT result INTO v_done FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_done IS NOT NULL THEN RETURN v_done; END IF;
  IF p_to IS NULL OR p_to NOT IN ('mechanical', 'electrical') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: trade' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_old FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND OR NOT private.can_view_work_order(p_wo_id) THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING ERRCODE = 'P0002';
  END IF;
  v_from := coalesce(v_old.breakdown_type,
                     CASE WHEN 'electrical' = ANY (v_old.failure_categories) THEN 'electrical' ELSE 'mechanical' END);

  v_role := private.current_app_role();
  SELECT lower(btrim(coalesce(specialty, ''))) INTO v_spec FROM public.user_profiles WHERE id = v_me;
  -- The engineer moves either way; a supervisor hands over only their own trade's faults.
  IF NOT private.can('order_execute') OR NOT private.is_maintenance_lead()
     OR (v_role <> 'MAINTENANCE_ENGINEER' AND v_spec IN ('mechanical', 'electrical') AND v_spec <> v_from) THEN
    RAISE EXCEPTION 'FORBIDDEN: only the trade that has the fault, or the engineer, can hand it over' USING ERRCODE = '42501';
  END IF;

  IF v_old.status NOT IN ('open', 'assigned', 'inProgress', 'pendingParts') OR v_old.type NOT IN ('breakdown', 'corrective') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: a % order in status % cannot change trade', v_old.type, v_old.status USING ERRCODE = 'P0001';
  END IF;
  IF v_from = 'mechanical_electrical' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: an old order with both trades is finished by each of them' USING ERRCODE = 'P0001';
  END IF;
  IF p_to = v_from THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: the fault is already with %', p_to USING ERRCODE = 'P0001';
  END IF;

  -- A report sent with no text is titled after its trade ("DR01: ميكانيكي"): the title follows.
  -- A title somebody typed is left alone.
  SELECT code INTO v_code FROM public.machines WHERE id = v_old.machine_id;
  v_title := CASE v_old.title
    WHEN v_code || ': ' || CASE v_from WHEN 'electrical' THEN 'كهربائي' ELSE 'ميكانيكي' END
      THEN v_code || ': ' || CASE p_to WHEN 'electrical' THEN 'كهربائي' ELSE 'ميكانيكي' END
    WHEN v_code || ': ' || CASE v_from WHEN 'electrical' THEN 'Electrical' ELSE 'Mechanical' END
      THEN v_code || ': ' || CASE p_to WHEN 'electrical' THEN 'Electrical' ELSE 'Mechanical' END
    ELSE v_old.title END;

  -- The old trade's tracks and helpers go first: the new trade starts clean.
  DELETE FROM public.work_order_specialty_tracks WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_helpers WHERE work_order_id = p_wo_id;
  DELETE FROM public.work_order_approvals WHERE work_order_id = p_wo_id;

  -- created_at and down_since stay, so the stop keeps counting from the first report.
  UPDATE public.work_orders
  SET breakdown_type = p_to,
      title = v_title,
      failure_categories = ARRAY[p_to],
      failure_code = NULL,
      status = 'open',
      assigned_to_technician_id = NULL,
      assigned_by_supervisor_id = NULL,
      started_at = NULL,
      acknowledged_at = NULL,
      acknowledged_by = NULL,
      -- A partial run ends here; the earlier stop is already on record.
      running_percent = NULL,
      partial_since = NULL,
      down_since = CASE WHEN v_old.partial_since IS NOT NULL THEN v_now ELSE down_since END,
      version = version + 1,
      updated_at = v_now
  WHERE id = p_wo_id;
  PERFORM private.sync_wo_specialty_tracks(p_wo_id, p_to);
  -- Nobody is working on it now, unless another order on the machine is.
  -- An order that was running in part had set the machine's state too, started or not.
  IF v_old.status IN ('inProgress', 'pendingParts') OR v_old.running_percent IS NOT NULL THEN
    UPDATE public.machines m
    SET status = CASE
          -- Somebody is still on another order that has the machine stopped.
          WHEN EXISTS (SELECT 1 FROM public.work_orders o
                 WHERE o.machine_id = m.id AND o.id <> p_wo_id AND o.running_percent IS NULL
                   AND o.status IN ('inProgress', 'pendingParts')) THEN 'underRepair'
          WHEN v_old.type = 'breakdown' OR EXISTS (SELECT 1 FROM public.work_orders o
                 WHERE o.machine_id = m.id AND o.type = 'breakdown' AND o.running_percent IS NULL
                   AND o.status IN ('open', 'assigned')) THEN 'downtimeMaintenance'
          -- A corrective order does not stop a machine once nobody is on it.
          WHEN EXISTS (SELECT 1 FROM public.work_orders o
                 WHERE o.machine_id = m.id AND o.running_percent IS NOT NULL
                   AND o.status IN ('open', 'assigned', 'inProgress', 'pendingParts')) THEN 'partial'
          ELSE 'running' END,
        updated_at = v_now
    WHERE m.id = v_old.machine_id;
  END IF;

  INSERT INTO public.work_order_events (id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at, old_status, new_status, payload, shift)
  VALUES (gen_random_uuid(), p_wo_id, p_command_id, 'TRADE_CHANGED', v_me, v_now, v_now, v_old.status, 'open',
          jsonb_strip_nulls(jsonb_build_object('from', v_from, 'to', p_to, 'note', nullif(btrim(coalesce(p_note, '')), ''))),
          private.cairo_shift_at(v_now));

  SELECT to_jsonb(w) INTO v_done FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (command_id, work_order_id, command_type, actor_id, created_at, processed_at, result)
  VALUES (p_command_id, p_wo_id, 'TRANSFER_TRADE', v_me, v_now, v_now, v_done);
  RETURN v_done;
END $$;

REVOKE ALL ON FUNCTION public.rpc_transfer_order_trade(uuid, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_transfer_order_trade(uuid, uuid, text, text) TO authenticated, service_role;
