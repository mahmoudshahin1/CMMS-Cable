-- 1.5.0 added a second rpc_record_machine_process_log beside the first, with one more argument
-- and writing runtime hours that a clean installation has no columns for. A usual call matched
-- both, so it failed, and the new one could be called without signing in. Only the first one stays,
-- and it now counts every department of an operator, which was the point of the change.
DROP FUNCTION IF EXISTS public.rpc_record_machine_process_log(uuid, text, numeric, numeric, numeric, text, numeric);

CREATE OR REPLACE FUNCTION public.rpc_record_machine_process_log(
  p_id uuid, p_machine_id text, p_speed_mpm numeric, p_meter_count numeric DEFAULT 0,
  p_temperature_celsius numeric DEFAULT NULL, p_notes text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id uuid := auth.uid();
  v_role text;
  v_result jsonb;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := lower(coalesce(private.current_app_role(), ''));
  IF v_role = 'operator' THEN
    IF NOT private.user_owns_department(v_caller_id, private.machine_department(p_machine_id)) THEN
      RAISE EXCEPTION 'FORBIDDEN: machine belongs to another department' USING errcode = '42501';
    END IF;
  ELSIF v_role NOT IN ('production_supervisor', 'admin', 'plant_manager') THEN
    RAISE EXCEPTION 'FORBIDDEN: role % may not record process logs', v_role USING errcode = '42501';
  END IF;

  -- A replayed command from the phone's queue changes nothing and returns the stored row.
  INSERT INTO public.machine_process_logs (id, machine_id, operator_id, speed_mpm, meter_count, temperature_celsius, notes)
  VALUES (p_id, p_machine_id, v_caller_id, p_speed_mpm, coalesce(p_meter_count, 0), p_temperature_celsius, p_notes)
  ON CONFLICT (id) DO NOTHING;

  IF FOUND THEN
    UPDATE public.machines
       SET current_speed_mpm = p_speed_mpm,
           total_meters_produced = total_meters_produced + coalesce(p_meter_count, 0),
           updated_at = now()
     WHERE id = p_machine_id;
  END IF;

  SELECT to_jsonb(l) INTO v_result FROM public.machine_process_logs l WHERE l.id = p_id;
  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION public.rpc_record_machine_process_log(uuid, text, numeric, numeric, numeric, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.rpc_record_machine_process_log(uuid, text, numeric, numeric, numeric, text) TO authenticated, service_role;
NOTIFY pgrst, 'reload schema';
