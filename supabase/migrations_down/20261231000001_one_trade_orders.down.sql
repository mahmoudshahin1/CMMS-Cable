DROP FUNCTION IF EXISTS public.rpc_transfer_order_trade(uuid, uuid, text, text);
DROP TRIGGER IF EXISTS trg_trade_guard ON public.work_orders;
DROP FUNCTION IF EXISTS private.trade_guard();
DROP TRIGGER IF EXISTS trg_one_trade ON public.work_orders;
DROP TRIGGER IF EXISTS trg_one_trade_stop ON public.machine_internal_stops;
DROP FUNCTION IF EXISTS private.one_trade();
DROP FUNCTION IF EXISTS private.one_trade_stop();
UPDATE public.app_settings SET value = (value::jsonb || '{"require_root_cause": true}'::jsonb)::text WHERE key = 'order_flow';
UPDATE public.app_settings SET value = (value::jsonb - 'technician_assign')::text WHERE key = 'features';

CREATE OR REPLACE FUNCTION private.sync_wo_specialty_tracks(p_wo_id uuid, p_breakdown_type text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF p_breakdown_type IN ('mechanical', 'mechanical_electrical') THEN
    INSERT INTO public.work_order_specialty_tracks (work_order_id, specialty, status)
    VALUES (p_wo_id, 'mechanical', 'open')
    ON CONFLICT (work_order_id, specialty) DO NOTHING;
  END IF;
  IF p_breakdown_type IN ('electrical', 'mechanical_electrical') THEN
    INSERT INTO public.work_order_specialty_tracks (work_order_id, specialty, status)
    VALUES (p_wo_id, 'electrical', 'open')
    ON CONFLICT (work_order_id, specialty) DO NOTHING;
  END IF;
END;
$function$;
