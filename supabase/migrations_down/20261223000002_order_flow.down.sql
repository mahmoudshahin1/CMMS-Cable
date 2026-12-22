-- Undoes 20261223000002_order_flow.sql. The admin's changes to the path of an order (extra approvals, names, shifts, lists) are lost.

DROP TRIGGER IF EXISTS trg_check_setting ON public.app_settings;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.app_settings;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.factories;
DROP TRIGGER IF EXISTS trg_guard_department_delete ON public.factory_departments;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.factory_departments;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.factory_roles;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.failure_codes;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.machine_internal_stops;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.machines;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.role_permissions;
DROP TRIGGER IF EXISTS trg_log_setup_change ON public.user_machine_assignments;
DROP TRIGGER IF EXISTS trg_hold_order_flow ON public.work_orders;
DROP POLICY IF EXISTS "app_settings_select_auth" ON public.app_settings;
DROP POLICY IF EXISTS "factory_departments_admin_delete" ON public.factory_departments;
DROP POLICY IF EXISTS "internal_stops_admin_delete" ON public.machine_internal_stops;
DROP POLICY IF EXISTS "internal_stops_admin_edit" ON public.machine_internal_stops;
DROP TABLE IF EXISTS public.order_approval_steps CASCADE;
DROP TABLE IF EXISTS public.work_order_approvals CASCADE;
DELETE FROM public.app_settings WHERE key IN ('common_faults', 'due_hours', 'features', 'internal_stop_reasons', 'order_flow', 'shifts');
REVOKE DELETE ON public.machine_internal_stops FROM authenticated;
REVOKE UPDATE (category, ended_at, reason, started_at) ON public.machine_internal_stops FROM authenticated;

CREATE OR REPLACE FUNCTION public.guard_audit_immutability()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  RAISE EXCEPTION 'FORBIDDEN: Audit events and parts records are strictly immutable'
    USING errcode = '42501';
END;
$function$
;

CREATE OR REPLACE FUNCTION private.cairo_shift_at(p_ts timestamp with time zone DEFAULT now())
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
DECLARE
  v_local TIMESTAMP := coalesce(p_ts, NOW()) AT TIME ZONE 'Africa/Cairo';
  v_mins INT := EXTRACT(HOUR FROM v_local)::int * 60 + EXTRACT(MINUTE FROM v_local)::int;
BEGIN
  IF v_mins >= 450 AND v_mins < 930 THEN
    RETURN 'shift1';
  ELSIF v_mins >= 930 AND v_mins < 1410 THEN
    RETURN 'shift2';
  ELSE
    RETURN 'shift3';
  END IF;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.set_default_work_order_due_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  v_base TIMESTAMPTZ := COALESCE(NEW.created_at, NOW());
BEGIN
  IF NEW.due_at IS NULL THEN
    NEW.due_at := CASE LOWER(COALESCE(NEW.priority, 'medium'))
      WHEN 'critical' THEN v_base + INTERVAL '4 hours'
      WHEN 'high'     THEN v_base + INTERVAL '24 hours'
      WHEN 'medium'   THEN v_base + INTERVAL '72 hours'
      WHEN 'low'      THEN v_base + INTERVAL '7 days'
      ELSE v_base + INTERVAL '72 hours'
    END;
  END IF;
  RETURN NEW;
END;
$function$
;

CREATE POLICY app_settings_select_auth ON public.app_settings
  FOR SELECT TO authenticated
  USING (key IN ('admin_contact_email', 'idle_timeout_minutes') OR private.is_admin());

DROP FUNCTION IF EXISTS private.approval_steps_for(text,text,text,text);
DROP FUNCTION IF EXISTS private.auto_close_orders();
DROP FUNCTION IF EXISTS private.check_setting();
DROP FUNCTION IF EXISTS private.guard_department_delete();
DROP FUNCTION IF EXISTS private.hold_order_flow();
DROP FUNCTION IF EXISTS private.is_public_setting(text);
DROP FUNCTION IF EXISTS private.log_setup_change();
DROP FUNCTION IF EXISTS private.may_approve(text[],text);
DROP FUNCTION IF EXISTS public.rpc_admin_delete_order(uuid,text);
DROP FUNCTION IF EXISTS public.rpc_admin_update_order(uuid,jsonb,text);
DROP FUNCTION IF EXISTS public.rpc_approve_order_step(uuid,uuid,text);
DROP FUNCTION IF EXISTS public.rpc_order_approvals(uuid);
