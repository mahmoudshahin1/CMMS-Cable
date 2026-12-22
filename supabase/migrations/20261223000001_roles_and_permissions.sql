-- =============================================================================
-- The admin decides who may do what.
--
-- Until now the roles allowed to assign, repair, close... were written inside the
-- functions. They now come from role_permissions, which starts with exactly the
-- same answers, so nothing changes until the admin edits the table.
--
-- factory_roles.acts_as: a role added by the admin works like one of the built-in
-- roles (same reach: department, plant, all), with its own list of permissions.
-- Before this, an added role could sign in but saw nothing.
-- =============================================================================

ALTER TABLE public.factory_roles ADD COLUMN IF NOT EXISTS acts_as TEXT REFERENCES public.factory_roles(code);
ALTER TABLE public.factory_roles DROP CONSTRAINT IF EXISTS factory_roles_acts_as_valid;
ALTER TABLE public.factory_roles ADD CONSTRAINT factory_roles_acts_as_valid CHECK (
  acts_as IS NULL OR (acts_as <> code AND acts_as IN (
    'PLANT_MANAGER', 'MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER', 'MAINTENANCE_TECH',
    'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'OPERATOR')));

-- The roles the system is built on, in case one was never added on this server.
INSERT INTO public.factory_roles (code, name_en, name_ar, web_access) VALUES
  ('ADMIN', 'System Admin', 'مدير النظام', true),
  ('PLANT_MANAGER', 'Plant Manager', 'مدير المصنع', true),
  ('MAINTENANCE_SUPERVISOR', 'Maintenance Supervisor', 'مشرف صيانة', true),
  ('MAINTENANCE_ENGINEER', 'Maintenance Engineer', 'مهندس صيانة', true),
  ('MAINTENANCE_TECH', 'Maintenance Technician', 'فني صيانة', false),
  ('PRODUCTION_SUPERVISOR', 'Production Supervisor', 'مشرف إنتاج', true),
  ('PRODUCTION_ENGINEER', 'Production Engineer', 'مهندس إنتاج', true),
  ('OPERATOR', 'Operator', 'مشغل', false)
ON CONFLICT (code) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.permission_actions (
  code TEXT PRIMARY KEY,
  grp TEXT NOT NULL,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  sort INT NOT NULL
);
INSERT INTO public.permission_actions (code, grp, name_ar, name_en, sort) VALUES
  ('order_create',   'orders', 'يسجل بلاغ عطل',                     'Report a breakdown', 10),
  ('order_ack',      'orders', 'يستلم البلاغ (الصيانة شافته)',       'Confirm receipt of a report', 20),
  ('order_assign',   'orders', 'يحدد فني ويوزع الشغل',               'Assign technicians', 30),
  ('order_execute',  'orders', 'يتحدد له شغل ويصلّح',                 'Be assigned and repair', 40),
  ('order_test',     'orders', 'يأكد تجربة التشغيل بعد التصليح',     'Confirm the test run', 50),
  ('order_close',    'orders', 'يراجع ويقفل أو يرجّع التصليح',       'Review, close or send back', 60),
  ('order_reopen',   'orders', 'يفتح بلاغ مقفول من جديد',            'Reopen a closed order', 70),
  ('stop_log',       'orders', 'يسجل توقف داخلي',                    'Log internal stops', 80),
  ('pm_manage',      'manage', 'يعدل جداول الصيانة الوقائية',        'Edit preventive maintenance', 110),
  ('parts_manage',   'manage', 'يعدل قطع الغيار والمخزون',           'Edit spare parts', 120),
  ('page_report',    'pages',  'صفحة التقرير',                       'Report page', 210),
  ('page_analytics', 'pages',  'صفحة التحليلات',                     'Analytics page', 220),
  ('page_pm',        'pages',  'صفحة الصيانة الوقائية',              'Preventive maintenance page', 230),
  ('page_parts',     'pages',  'صفحة قطع الغيار',                    'Spare parts page', 240),
  ('page_plant',     'pages',  'صفحة أرضية المصنع',                  'Plant floor page', 250),
  ('page_requests',  'pages',  'صفحة الطلبات التانية',               'Other requests page', 260)
ON CONFLICT (code) DO UPDATE SET grp = EXCLUDED.grp, name_ar = EXCLUDED.name_ar, name_en = EXCLUDED.name_en, sort = EXCLUDED.sort;

CREATE TABLE IF NOT EXISTS public.role_permissions (
  role_code TEXT NOT NULL REFERENCES public.factory_roles(code) ON UPDATE CASCADE ON DELETE CASCADE,
  action TEXT NOT NULL REFERENCES public.permission_actions(code) ON DELETE CASCADE,
  PRIMARY KEY (role_code, action)
);
ALTER TABLE public.permission_actions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.permission_actions, public.role_permissions FROM anon, authenticated;
GRANT SELECT ON public.permission_actions, public.role_permissions TO authenticated;
GRANT INSERT, DELETE ON public.role_permissions TO authenticated;
GRANT ALL ON public.permission_actions, public.role_permissions TO service_role;

DROP POLICY IF EXISTS permission_actions_read ON public.permission_actions;
CREATE POLICY permission_actions_read ON public.permission_actions FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS role_permissions_read ON public.role_permissions;
CREATE POLICY role_permissions_read ON public.role_permissions FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS role_permissions_admin_add ON public.role_permissions;
CREATE POLICY role_permissions_admin_add ON public.role_permissions FOR INSERT TO authenticated WITH CHECK (private.is_admin());
DROP POLICY IF EXISTS role_permissions_admin_remove ON public.role_permissions;
CREATE POLICY role_permissions_admin_remove ON public.role_permissions FOR DELETE TO authenticated USING (private.is_admin());

-- Today's rules, written down once.
INSERT INTO public.role_permissions (role_code, action)
SELECT r.code, a.action
FROM (VALUES
  ('order_create',   ARRAY['OPERATOR','PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER','SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','PLANT_MANAGER']),
  ('order_ack',      ARRAY['SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER']),
  ('order_assign',   ARRAY['SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','PLANT_MANAGER']),
  ('order_execute',  ARRAY['TECHNICIAN','MAINTENANCE_TECH','SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER']),
  ('order_test',     ARRAY['OPERATOR','PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER']),
  ('order_close',    ARRAY['PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER','SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','PLANT_MANAGER']),
  ('order_reopen',   ARRAY['PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER','SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','PLANT_MANAGER']),
  ('stop_log',       ARRAY['OPERATOR','PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER','PLANT_MANAGER']),
  ('pm_manage',      ARRAY['SUPERVISOR','MAINTENANCE_SUPERVISOR','PLANT_MANAGER']),
  ('page_report',    ARRAY['PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER','SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','PLANT_MANAGER']),
  ('page_analytics', ARRAY['PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER','SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','PLANT_MANAGER']),
  ('page_pm',        ARRAY['SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','PLANT_MANAGER']),
  ('page_parts',     ARRAY['SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','PLANT_MANAGER']),
  ('page_plant',     ARRAY['OPERATOR','PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER','SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','PLANT_MANAGER']),
  ('page_requests',  ARRAY['OPERATOR','TECHNICIAN','MAINTENANCE_TECH','PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER','SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','PLANT_MANAGER'])
) AS a(action, roles)
JOIN public.factory_roles r ON r.code = ANY (a.roles)
ON CONFLICT DO NOTHING;

-- ---------------------------------------------------------------------------
-- Reading it
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.effective_role(p_role text)
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT coalesce((SELECT r.acts_as FROM public.factory_roles r WHERE r.code = upper(p_role)), p_role) $$;

CREATE OR REPLACE FUNCTION private.role_has(p_role text, p_action text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT upper(coalesce(p_role, '')) = 'ADMIN' AND p_action <> 'order_execute'
      OR EXISTS (SELECT 1 FROM public.role_permissions p WHERE p.role_code = upper(p_role) AND p.action = p_action)
$$;

-- May the signed-in, active person do this?
CREATE OR REPLACE FUNCTION private.can(p_action text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT coalesce((SELECT private.role_has(u.role, p_action) FROM public.user_profiles u WHERE u.id = auth.uid() AND u.is_active), false) $$;

CREATE OR REPLACE FUNCTION private.current_app_role()
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT private.effective_role(role) FROM public.user_profiles WHERE id = auth.uid() AND is_active $$;

CREATE OR REPLACE FUNCTION public.current_user_role()
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT private.effective_role(role) FROM public.user_profiles WHERE id = auth.uid() AND is_active $$;

-- An added role starts with the permissions of the role it works like.
CREATE OR REPLACE FUNCTION private.copy_role_permissions()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF NEW.acts_as IS NOT NULL AND (TG_OP = 'INSERT' OR OLD.acts_as IS DISTINCT FROM NEW.acts_as) THEN
    DELETE FROM public.role_permissions WHERE role_code = NEW.code;
    INSERT INTO public.role_permissions (role_code, action)
    SELECT NEW.code, action FROM public.role_permissions WHERE role_code = NEW.acts_as
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_copy_role_permissions ON public.factory_roles;
CREATE TRIGGER trg_copy_role_permissions AFTER INSERT OR UPDATE OF acts_as ON public.factory_roles
  FOR EACH ROW EXECUTE FUNCTION private.copy_role_permissions();

-- Unused roles may be deleted; roles the system is built on may not.
CREATE OR REPLACE FUNCTION private.guard_role_delete()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF OLD.code IN ('ADMIN','PLANT_MANAGER','SUPERVISOR','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','MAINTENANCE_TECH',
                  'TECHNICIAN','PRODUCTION_SUPERVISOR','PRODUCTION_ENGINEER','OPERATOR') THEN
    RAISE EXCEPTION 'VALIDATION: built_in_role' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.user_profiles WHERE upper(role) = OLD.code) THEN
    RAISE EXCEPTION 'VALIDATION: role_in_use' USING ERRCODE = '22023';
  END IF;
  RETURN OLD;
END $$;
DROP TRIGGER IF EXISTS trg_guard_role_delete ON public.factory_roles;
CREATE TRIGGER trg_guard_role_delete BEFORE DELETE ON public.factory_roles FOR EACH ROW EXECUTE FUNCTION private.guard_role_delete();
DROP POLICY IF EXISTS "Admins delete factory roles" ON public.factory_roles;
CREATE POLICY "Admins delete factory roles" ON public.factory_roles FOR DELETE TO authenticated USING (private.is_admin());
GRANT DELETE ON public.factory_roles TO authenticated;

-- Whoever assigns work can see the people who can be assigned.
DROP POLICY IF EXISTS "Assigners see assignable people" ON public.user_profiles;
CREATE POLICY "Assigners see assignable people" ON public.user_profiles FOR SELECT TO authenticated
  USING ((SELECT private.can('order_assign')) AND private.role_has(role, 'order_execute'));

ALTER POLICY pm_templates_write ON public.pm_templates USING ((SELECT private.can('pm_manage'))) WITH CHECK ((SELECT private.can('pm_manage')));
ALTER POLICY pm_template_items_write ON public.pm_template_items USING ((SELECT private.can('pm_manage'))) WITH CHECK ((SELECT private.can('pm_manage')));
ALTER POLICY "Admins manage spare parts" ON public.spare_parts USING ((SELECT private.can('parts_manage'))) WITH CHECK ((SELECT private.can('parts_manage')));
ALTER POLICY "Admins manage machine BOM" ON public.machine_bom USING ((SELECT private.can('parts_manage'))) WITH CHECK ((SELECT private.can('parts_manage')));

-- ---------------------------------------------------------------------------
-- Settings of the repair order's path, used by the functions below. The full
-- set of options is in 20261223000002_order_flow.sql.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.setting(p_key text)
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT value FROM public.app_settings WHERE key = p_key $$;
CREATE OR REPLACE FUNCTION private.flow_text(p_option text)
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT private.setting('order_flow')::jsonb ->> p_option $$;
-- These switches are on unless the admin turned them off.
CREATE OR REPLACE FUNCTION private.flow_flag(p_option text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT coalesce(private.flow_text(p_option)::boolean, true) $$;

CREATE OR REPLACE FUNCTION private.assert_can_manage_specialty_track(p_caller_id uuid, p_track_specialty text, p_track_assigned_to uuid, p_action text)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_code TEXT;
  v_role TEXT;
  v_spec TEXT;
BEGIN
  SELECT upper(coalesce(role, '')), lower(nullif(trim(coalesce(specialty, '')), ''))
  INTO v_code, v_spec
  FROM public.user_profiles
  WHERE id = p_caller_id AND is_active;

  IF v_code IS NULL THEN
    RAISE EXCEPTION 'FORBIDDEN: Inactive or missing user profile' USING errcode = '42501';
  END IF;
  v_role := upper(private.effective_role(v_code));

  -- Whoever assigns work manages the tracks; a supervisor of one trade only their own.
  IF private.role_has(v_code, 'order_assign') THEN
    IF v_role IN ('SUPERVISOR', 'MAINTENANCE_SUPERVISOR')
       AND v_spec IS NOT NULL AND v_spec <> 'both' AND v_spec <> p_track_specialty THEN
      RAISE EXCEPTION 'FORBIDDEN: Maintenance supervisor (%) cannot manage % track', v_spec, p_track_specialty
        USING errcode = '42501';
    END IF;
    RETURN;
  END IF;

  IF p_action = 'execute' AND private.role_has(v_code, 'order_execute') THEN
    IF p_track_assigned_to IS DISTINCT FROM p_caller_id THEN
      RAISE EXCEPTION 'FORBIDDEN: Technician is not assigned to this % track', p_track_specialty
        USING errcode = '42501';
    END IF;
    RETURN;
  END IF;

  RAISE EXCEPTION 'FORBIDDEN: Role % cannot % % track', v_code, p_action, p_track_specialty
    USING errcode = '42501';
END;
$function$;

-- ---------------------------------------------------------------------------
-- The order functions, unchanged except for who may call them and the switches
-- of the order's path.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_acknowledge_work_order(p_command_id uuid, p_wo_id uuid, p_occurred_at timestamp with time zone DEFAULT now())
 RETURNS work_orders
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_caller_role TEXT;
  v_caller_active BOOLEAN;
  v_caller_name TEXT;
  v_existing JSONB;
  v_wo public.work_orders;
  v_now TIMESTAMPTZ := NOW();
  v_ack_at TIMESTAMPTZ := COALESCE(p_occurred_at, v_now);
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  SELECT result INTO v_existing
  FROM public.work_order_commands
  WHERE command_id = p_command_id;

  IF v_existing IS NOT NULL THEN
    SELECT * INTO v_wo FROM public.work_orders WHERE id = p_wo_id;
    RETURN v_wo;
  END IF;

  SELECT role, is_active, full_name
  INTO v_caller_role, v_caller_active, v_caller_name
  FROM public.user_profiles
  WHERE id = v_caller_id;

  IF NOT FOUND OR NOT COALESCE(v_caller_active, FALSE) THEN
    RAISE EXCEPTION 'FORBIDDEN: Caller account is inactive' USING errcode = '42501';
  END IF;

  IF NOT private.can('order_ack') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only maintenance supervisors or engineers can acknowledge receipt'
      USING errcode = '42501';
  END IF;

  SELECT * INTO v_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  -- Clamp client timestamp so it cannot be before creation or far in the future.
  IF v_ack_at < v_wo.created_at THEN
    v_ack_at := v_now;
  ELSIF v_ack_at > v_now + INTERVAL '5 minutes' THEN
    v_ack_at := v_now;
  END IF;

  IF v_wo.acknowledged_at IS NULL THEN
    UPDATE public.work_orders
    SET acknowledged_at = v_ack_at,
        acknowledged_by = v_caller_id,
        version = version + 1,
        updated_at = v_now
    WHERE id = p_wo_id
    RETURNING * INTO v_wo;

    INSERT INTO public.work_order_events (
      id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at,
      old_status, new_status, payload
    ) VALUES (
      gen_random_uuid(), p_wo_id, p_command_id, 'ACKNOWLEDGED', v_caller_id, v_ack_at, v_now,
      v_wo.status, v_wo.status,
      jsonb_build_object(
        'actor_name', COALESCE(v_caller_name, ''),
        'actor_role', v_caller_role,
        'acknowledged_at', v_ack_at
      )
    );
  END IF;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ACKNOWLEDGE_WORK_ORDER', v_caller_id, v_now, v_now, to_jsonb(v_wo)
  );

  RETURN v_wo;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_assign_specialty_track(p_command_id uuid, p_wo_id uuid, p_specialty text, p_assignee_id uuid)
 RETURNS work_order_specialty_tracks
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_existing JSONB;
  v_track public.work_order_specialty_tracks;
  v_wo public.work_orders;
  v_assignee_role TEXT;
  v_assignee_active BOOLEAN;
  v_event_type TEXT;
  v_now TIMESTAMPTZ := NOW();
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  SELECT result INTO v_existing FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing IS NOT NULL THEN
    SELECT * INTO v_track FROM public.work_order_specialty_tracks WHERE work_order_id = p_wo_id AND specialty = lower(trim(p_specialty));
    RETURN v_track;
  END IF;

  SELECT * INTO v_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  SELECT * INTO v_track
  FROM public.work_order_specialty_tracks
  WHERE work_order_id = p_wo_id AND specialty = lower(trim(p_specialty))
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Specialty track % not found on work order %', p_specialty, p_wo_id USING errcode = 'P0002';
  END IF;

  PERFORM private.assert_can_manage_specialty_track(v_caller_id, v_track.specialty, v_track.assigned_to, 'assign');

  IF v_track.status = 'completed' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot assign completed % track', v_track.specialty USING errcode = 'P0001';
  END IF;

  SELECT role, is_active INTO v_assignee_role, v_assignee_active
  FROM public.user_profiles WHERE id = p_assignee_id;

  IF NOT FOUND OR NOT COALESCE(v_assignee_active, FALSE) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: assignee_not_active' USING errcode = 'P0001';
  END IF;

  IF NOT private.role_has(v_assignee_role, 'order_execute') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_assignee_role (%)' , v_assignee_role USING errcode = 'P0001';
  END IF;

  v_event_type := CASE
    WHEN v_track.assigned_to IS NOT NULL AND v_track.assigned_to IS DISTINCT FROM p_assignee_id THEN 'TRACK_REASSIGNED'
    ELSE 'TRACK_ASSIGNED'
  END;

  UPDATE public.work_order_specialty_tracks
  SET status = CASE WHEN status = 'open' THEN 'assigned' ELSE status END,
      assigned_to = p_assignee_id,
      assigned_by = v_caller_id,
      updated_at = v_now
  WHERE id = v_track.id
  RETURNING * INTO v_track;

  IF v_wo.status = 'open' THEN
    UPDATE public.work_orders
    SET status = 'assigned',
        assigned_to_technician_id = COALESCE(assigned_to_technician_id, p_assignee_id),
        assigned_by_supervisor_id = COALESCE(assigned_by_supervisor_id, v_caller_id),
        version = version + 1,
        updated_at = v_now
    WHERE id = p_wo_id;
  END IF;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at,
    old_status, new_status, payload
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, v_event_type, v_caller_id, v_now, v_now,
    v_wo.status, CASE WHEN v_wo.status = 'open' THEN 'assigned' ELSE v_wo.status END,
    jsonb_build_object('specialty', v_track.specialty, 'assignee_id', p_assignee_id)
  );

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ASSIGN_SPECIALTY_TRACK', v_caller_id, v_now, v_now, to_jsonb(v_track)
  );

  RETURN v_track;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_assign_work_order(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_technician_id uuid, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now(), p_due_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_assignee_role TEXT;
  v_assignee_active BOOLEAN;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_assign') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance Leads can assign work orders' USING errcode = '42501';
  END IF;

  SELECT role, is_active INTO v_assignee_role, v_assignee_active
  FROM public.user_profiles WHERE id = p_technician_id;

  IF NOT FOUND OR NOT COALESCE(v_assignee_active, FALSE) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: assignee_not_active' USING errcode = 'P0001';
  END IF;

  IF NOT private.role_has(v_assignee_role, 'order_execute') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_assignee_role (%)' , v_assignee_role USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;

  IF v_current_wo.status NOT IN ('open', 'assigned') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot assign ticket in status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET assigned_to_technician_id = p_technician_id,
      assigned_by_supervisor_id = v_caller_id,
      status = 'assigned',
      due_at = COALESCE(p_due_at, due_at),
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'ASSIGNED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'assigned',
    jsonb_build_object(
      'technician_id', p_technician_id,
      'due_at', COALESCE(p_due_at, v_current_wo.due_at)
    ),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result
  FROM public.work_orders w
  WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ASSIGN_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_close_work_order(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_comments text DEFAULT NULL::text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_is_cover BOOLEAN := FALSE;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_close') THEN
    RAISE EXCEPTION 'FORBIDDEN: Your role cannot approve and close work orders' USING errcode = '42501';
  END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF private.flow_flag('reviewer_must_differ')
     AND v_current_wo.assigned_to_technician_id IS NOT NULL
     AND v_current_wo.assigned_to_technician_id = v_caller_id THEN
    RAISE EXCEPTION 'FORBIDDEN: reviewer_must_differ' USING errcode = '42501';
  END IF;

  SELECT department INTO v_machine_dept FROM public.machines WHERE id = v_current_wo.machine_id;

  IF private.is_production_side() OR upper(coalesce(v_role, '')) = 'OPERATOR' THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: department_mismatch — Production leads can only close work orders in their own or delegated department'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.work_order_specialty_tracks
    WHERE work_order_id = p_wo_id AND status <> 'completed'
  ) THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: incomplete_specialty_tracks' USING errcode = 'P0001';
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;
  IF v_current_wo.status NOT IN ('completed', 'verified') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot close ticket in status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'verifiedClosed',
      closed_at = v_server_time,
      closed_by = v_caller_id,
      review_note = COALESCE(NULLIF(TRIM(p_comments), ''), review_note),
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'CLOSED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'verifiedClosed',
    jsonb_build_object('comments', p_comments, 'is_cover', v_is_cover),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CLOSE_WORK_ORDER', v_caller_id,
    p_occurred_at, v_server_time, v_result
  );
  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_complete_work_order(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_root_cause text, p_actions_taken text, p_repair_steps jsonb DEFAULT '[]'::jsonb, p_repair_voice_url text DEFAULT NULL::text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now(), p_failure_code text DEFAULT NULL::text, p_downtime_minutes integer DEFAULT NULL::integer, p_failure_categories text[] DEFAULT NULL::text[])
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
  v_completed_at TIMESTAMPTZ;
  v_steps JSONB := COALESCE(p_repair_steps, '[]'::jsonb);
  v_voice_url TEXT := NULLIF(TRIM(COALESCE(p_repair_voice_url, '')), '');
  v_failure_code TEXT := NULLIF(TRIM(COALESCE(p_failure_code, '')), '');
  v_fc_category TEXT;
  v_effective_cats TEXT[];
  v_downtime INT;
  v_root_cause TEXT := NULLIF(TRIM(COALESCE(p_root_cause, '')), '');
  v_missing_required INT := 0;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_execute') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance staff can complete repair' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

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

  IF v_current_wo.status NOT IN ('inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot complete repair from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  -- root_cause is required for breakdown/corrective; optional for preventive/inspection
  IF v_current_wo.type NOT IN ('preventive', 'inspection') AND v_root_cause IS NULL AND private.flow_flag('require_root_cause') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: root_cause_required' USING errcode = 'P0001';
  END IF;

  IF NULLIF(TRIM(COALESCE(p_actions_taken, '')), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: actions_taken_required' USING errcode = 'P0001';
  END IF;

  -- PM checklist required items check
  IF v_current_wo.pm_template_id IS NOT NULL THEN
    SELECT COUNT(*) INTO v_missing_required
    FROM public.pm_template_items i
    WHERE i.template_id = v_current_wo.pm_template_id
      AND i.is_required = TRUE
      AND NOT EXISTS (
        SELECT 1 FROM public.pm_readings r
        WHERE r.work_order_id = p_wo_id AND r.item_id = i.id
      );

    IF v_missing_required > 0 THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: pm_checklist_incomplete (% required items missing)', v_missing_required
        USING errcode = 'P0001';
    END IF;
  END IF;

  IF p_failure_categories IS NOT NULL THEN
    SELECT COALESCE(array_agg(DISTINCT lower(trim(c))), '{}'::text[])
    INTO v_effective_cats
    FROM unnest(p_failure_categories) AS c
    WHERE nullif(trim(c), '') IS NOT NULL;

    IF NOT private.are_valid_failure_categories(v_effective_cats) THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_category' USING errcode = 'P0001';
    END IF;
  ELSE
    v_effective_cats := COALESCE(v_current_wo.failure_categories, '{}'::text[]);
  END IF;

  IF v_current_wo.type IN ('breakdown', 'corrective') AND v_failure_code IS NULL AND private.flow_flag('require_failure_code') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: failure_code_required' USING errcode = 'P0001';
  END IF;

  IF v_failure_code IS NOT NULL THEN
    SELECT category INTO v_fc_category
    FROM public.failure_codes
    WHERE code = v_failure_code;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_code (%)' , v_failure_code USING errcode = 'P0001';
    END IF;

    IF coalesce(array_length(v_effective_cats, 1), 0) = 0 THEN
      v_effective_cats := ARRAY[v_fc_category];
    ELSIF NOT (v_fc_category = ANY(v_effective_cats)) THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: failure_code_category_mismatch' USING errcode = 'P0001';
    END IF;
  END IF;

  v_completed_at := COALESCE(v_current_wo.completed_at, v_server_time);

  IF p_downtime_minutes IS NOT NULL THEN
    IF p_downtime_minutes < 0 THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_downtime' USING errcode = 'P0001';
    END IF;
    v_downtime := p_downtime_minutes;
  ELSE
    v_downtime := GREATEST(0, ROUND(EXTRACT(EPOCH FROM (v_completed_at - v_current_wo.created_at)) / 60.0)::INT);
  END IF;

  UPDATE public.work_orders
  SET status = 'completed',
      root_cause = v_root_cause,
      actions_taken = TRIM(p_actions_taken),
      repair_steps = v_steps,
      repair_voice_url = COALESCE(v_voice_url, repair_voice_url),
      failure_code = v_failure_code,
      failure_categories = v_effective_cats,
      downtime_minutes = v_downtime,
      completed_at = v_completed_at,
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPAIR_COMPLETED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'completed',
    jsonb_build_object(
      'root_cause', v_root_cause,
      'actions_taken', TRIM(p_actions_taken),
      'repair_steps', v_steps,
      'repair_voice_url', v_voice_url,
      'failure_code', v_failure_code,
      'failure_categories', v_effective_cats,
      'downtime_minutes', v_downtime
    ),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'COMPLETE_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_complete_specialty_track(p_command_id uuid, p_wo_id uuid, p_specialty text, p_root_cause text, p_actions_taken text, p_failure_code text DEFAULT NULL::text, p_duration_minutes integer DEFAULT NULL::integer, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_existing JSONB;
  v_track public.work_order_specialty_tracks;
  v_wo public.work_orders;
  v_now TIMESTAMPTZ := NOW();
  v_duration INT;
  v_incomplete INT;
  v_wo_new_status TEXT;
  v_result JSONB;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  SELECT result INTO v_existing FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing IS NOT NULL THEN RETURN v_existing; END IF;

  IF NULLIF(TRIM(COALESCE(p_root_cause, '')), '') IS NULL AND private.flow_flag('require_root_cause') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: root_cause_required' USING errcode = 'P0001';
  END IF;
  IF p_duration_minutes IS NOT NULL AND p_duration_minutes < 0 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: negative_duration' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  SELECT * INTO v_track
  FROM public.work_order_specialty_tracks
  WHERE work_order_id = p_wo_id AND specialty = lower(trim(p_specialty))
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Specialty track % not found on work order %', p_specialty, p_wo_id USING errcode = 'P0002';
  END IF;

  PERFORM private.assert_can_manage_specialty_track(v_caller_id, v_track.specialty, v_track.assigned_to, 'execute');

  IF v_track.status = 'completed' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Track % is already completed', v_track.specialty USING errcode = 'P0001';
  END IF;

  v_duration := COALESCE(
    p_duration_minutes,
    GREATEST(0, ROUND(EXTRACT(EPOCH FROM (v_now - COALESCE(v_track.started_at, v_wo.created_at))) / 60.0)::INT)
  );

  UPDATE public.work_order_specialty_tracks
  SET status = 'completed',
      assigned_to = COALESCE(assigned_to, v_caller_id),
      started_at = COALESCE(started_at, v_now),
      completed_at = v_now,
      completed_by = v_caller_id,
      duration_minutes = v_duration,
      root_cause = NULLIF(TRIM(COALESCE(p_root_cause, '')), ''),
      actions_taken = NULLIF(TRIM(COALESCE(p_actions_taken, '')), ''),
      failure_code = NULLIF(TRIM(COALESCE(p_failure_code, '')), ''),
      notes = NULLIF(TRIM(COALESCE(p_notes, '')), ''),
      updated_at = v_now
  WHERE id = v_track.id
  RETURNING * INTO v_track;

  SELECT COUNT(*) INTO v_incomplete
  FROM public.work_order_specialty_tracks
  WHERE work_order_id = p_wo_id AND status <> 'completed';

  IF v_incomplete = 0 THEN
    v_wo_new_status := 'completed';
    UPDATE public.work_orders
    SET status = 'completed',
        completed_at = v_now,
        root_cause = COALESCE(NULLIF(TRIM(COALESCE(root_cause, '')), ''), NULLIF(TRIM(COALESCE(p_root_cause, '')), '')),
        actions_taken = COALESCE(NULLIF(TRIM(COALESCE(actions_taken, '')), ''), NULLIF(TRIM(COALESCE(p_actions_taken, '')), '')),
        failure_code = COALESCE(failure_code, NULLIF(TRIM(COALESCE(p_failure_code, '')), '')),
        downtime_minutes = COALESCE(
          downtime_minutes,
          GREATEST(0, ROUND(EXTRACT(EPOCH FROM (v_now - v_wo.created_at)) / 60.0)::INT)
        ),
        version = version + 1,
        updated_at = v_now
    WHERE id = p_wo_id;
  ELSE
    v_wo_new_status := CASE WHEN v_wo.status IN ('open', 'assigned') THEN 'inProgress' ELSE v_wo.status END;
    UPDATE public.work_orders
    SET status = v_wo_new_status,
        started_at = COALESCE(started_at, v_now),
        version = version + 1,
        updated_at = v_now
    WHERE id = p_wo_id;
  END IF;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id, occurred_at, received_at,
    old_status, new_status, payload
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'TRACK_COMPLETED', v_caller_id, v_now, v_now,
    v_wo.status, v_wo_new_status,
    jsonb_build_object(
      'specialty', v_track.specialty,
      'duration_minutes', v_duration,
      'root_cause', TRIM(p_root_cause),
      'failure_code', p_failure_code,
      'notes', p_notes,
      'remaining_tracks', v_incomplete
    )
  );

  v_result := jsonb_build_object(
    'track', to_jsonb(v_track),
    'work_order_status', v_wo_new_status,
    'remaining_tracks', v_incomplete
  );

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'COMPLETE_SPECIALTY_TRACK', v_caller_id, v_now, v_now, v_result
  );

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_confirm_test_run(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_outcome text DEFAULT 'fixed'::text, p_comments text DEFAULT NULL::text, p_confirmed_downtime_minutes integer DEFAULT NULL::integer, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_department TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_next_status TEXT;
  v_check_entry JSONB;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF private.flow_text('test_run') = 'off' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: the production test step is switched off' USING errcode = 'P0001';
  END IF;
  IF NOT private.can('order_test') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Line Operators, Production Supervisors, or Production Engineers can confirm field test runs'
      USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF p_outcome NOT IN ('fixed', 'needs_followup', 'not_fixed') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: p_outcome must be fixed, needs_followup, or not_fixed'
      USING errcode = 'P0001';
  END IF;

  IF p_outcome IN ('needs_followup', 'not_fixed')
     AND NULLIF(TRIM(COALESCE(p_comments, '')), '') IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: Comments are required when outcome is needs_followup or not_fixed'
      USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  SELECT department INTO v_machine_department
  FROM public.machines WHERE id = v_current_wo.machine_id;
  IF v_machine_department IS NULL
     OR (upper(coalesce(v_role, '')) IN ('OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER')
         AND NOT private.user_owns_department(v_caller_id, v_machine_department)) THEN
    RAISE EXCEPTION 'FORBIDDEN: You can only confirm test runs for machines in your own department'
      USING errcode = '42501';
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;
  IF v_current_wo.status <> 'completed' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot confirm test run when status is % (must be completed)', v_current_wo.status
      USING errcode = 'P0001';
  END IF;

  v_next_status := CASE WHEN p_outcome = 'fixed' THEN 'verified' ELSE 'inProgress' END;
  v_check_entry := jsonb_build_object(
    'at', v_server_time, 'by', v_caller_id, 'outcome', p_outcome,
    'notes', p_comments, 'confirmed_downtime_minutes', p_confirmed_downtime_minutes
  );

  UPDATE public.work_orders
  SET status = v_next_status, checks = checks || v_check_entry,
      version = version + 1, updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id,
    CASE WHEN p_outcome = 'fixed' THEN 'TEST_RUN_PASSED' ELSE 'TEST_RUN_REJECTED' END,
    v_caller_id, p_occurred_at, v_server_time, 'completed', v_next_status,
    v_check_entry, p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CONFIRM_TEST_RUN', v_caller_id,
    p_occurred_at, v_server_time, v_result
  );
  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_create_work_order(p_command_id uuid, p_wo_id uuid, p_title text, p_description text, p_machine_id text, p_type text, p_priority text, p_voice_note_url text DEFAULT NULL::text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now(), p_failure_categories text[] DEFAULT NULL::text[], p_breakdown_type text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_cats TEXT[] := '{}'::text[];
  v_breakdown_type TEXT := NULLIF(lower(trim(coalesce(p_breakdown_type, ''))), '');
  v_is_cover BOOLEAN := FALSE;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_create') THEN
    RAISE EXCEPTION 'FORBIDDEN: Role % cannot create work orders', v_role USING errcode = '42501';
  END IF;

  SELECT department INTO v_machine_dept FROM public.machines WHERE id = p_machine_id;
  IF v_machine_dept IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND: Machine % does not exist', p_machine_id USING errcode = 'P0002';
  END IF;

  IF upper(coalesce(v_role, '')) = 'OPERATOR' OR private.is_production_side() THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: Production users can only report for their own or delegated department machines'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  END IF;

  IF v_breakdown_type IS NOT NULL
     AND v_breakdown_type NOT IN ('mechanical', 'electrical', 'mechanical_electrical') THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_breakdown_type' USING errcode = 'P0001';
  END IF;

  IF p_failure_categories IS NOT NULL THEN
    SELECT COALESCE(array_agg(DISTINCT lower(trim(c))), '{}'::text[])
    INTO v_cats
    FROM unnest(p_failure_categories) AS c
    WHERE nullif(trim(c), '') IS NOT NULL;
  END IF;

  IF v_breakdown_type IS NOT NULL AND coalesce(array_length(v_cats, 1), 0) = 0 THEN
    v_cats := CASE v_breakdown_type
      WHEN 'mechanical' THEN ARRAY['mechanical']::text[]
      WHEN 'electrical' THEN ARRAY['electrical']::text[]
      WHEN 'mechanical_electrical' THEN ARRAY['mechanical', 'electrical']::text[]
      ELSE '{}'::text[]
    END;
  ELSIF v_breakdown_type IS NULL AND p_type = 'breakdown' AND coalesce(array_length(v_cats, 1), 0) > 0 THEN
    IF 'mechanical' = ANY(v_cats) AND 'electrical' = ANY(v_cats) THEN
      v_breakdown_type := 'mechanical_electrical';
    ELSIF 'electrical' = ANY(v_cats) THEN
      v_breakdown_type := 'electrical';
    ELSIF 'mechanical' = ANY(v_cats) THEN
      v_breakdown_type := 'mechanical';
    END IF;
  END IF;

  IF NOT private.are_valid_failure_categories(v_cats) THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_failure_category' USING errcode = 'P0001';
  END IF;

  IF p_type = 'breakdown'
     AND private.is_production_side()
     AND coalesce(array_length(v_cats, 1), 0) = 0 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: failure_categories_required' USING errcode = 'P0001';
  END IF;

  INSERT INTO public.work_orders (
    id, title, description, machine_id, type, status, priority,
    reported_by, created_at, version, updated_at, voice_note_url, failure_categories, breakdown_type
  ) VALUES (
    p_wo_id, p_title, p_description, p_machine_id, p_type, 'open', p_priority,
    v_caller_id, v_server_time, 1, v_server_time, p_voice_note_url, v_cats, v_breakdown_type
  );

  IF p_type = 'breakdown' AND v_breakdown_type IS NOT NULL THEN
    PERFORM private.sync_wo_specialty_tracks(p_wo_id, v_breakdown_type);
  END IF;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPORTED', v_caller_id,
    p_occurred_at, v_server_time, NULL, 'open',
    jsonb_build_object(
      'title', p_title,
      'type', p_type,
      'priority', p_priority,
      'voice_note_url', p_voice_note_url,
      'failure_categories', v_cats,
      'breakdown_type', v_breakdown_type,
      'is_cover', v_is_cover
    ),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;
  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'CREATE_WORK_ORDER', v_caller_id,
    p_occurred_at, v_server_time, v_result
  );
  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_reject_completion(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_reason text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
  v_is_cover BOOLEAN := FALSE;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_close') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Supervisors or Engineers can reject repair completion'
      USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  IF v_reason IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: reason_required' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  v_machine_dept := private.machine_department(v_current_wo.machine_id);

  IF private.is_production_side() OR upper(coalesce(v_role, '')) = 'OPERATOR' THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: department_mismatch - Production can only reject work orders in their own or delegated department'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  END IF;

  IF v_caller_id = v_current_wo.assigned_to_technician_id THEN
    RAISE EXCEPTION 'FORBIDDEN: reviewer_must_differ - Assignee cannot reject their own work order' USING errcode = '42501';
  END IF;
  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;
  IF v_current_wo.status NOT IN ('completed', 'verified') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot reject completion from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'inProgress',
      review_note = v_reason,
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'COMPLETION_REJECTED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, 'inProgress',
    jsonb_build_object('reason', v_reason, 'is_cover', v_is_cover),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'REJECT_COMPLETION', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_reopen_work_order(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_reason text, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_machine_dept TEXT;
  v_existing_cmd JSONB;
  v_current_wo RECORD;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
  v_is_cover BOOLEAN := FALSE;
  v_clean_reason TEXT := nullif(trim(coalesce(p_reason, '')), '');
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  IF v_clean_reason IS NULL THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: reopen reason is required' USING errcode = 'P0001';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_reopen') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Supervisors or Engineers can reopen work orders'
      USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  v_machine_dept := private.machine_department(v_current_wo.machine_id);

  IF private.is_production_side() OR upper(coalesce(v_role, '')) = 'OPERATOR' THEN
    IF NOT private.user_owns_department(v_caller_id, v_machine_dept) THEN
      RAISE EXCEPTION 'FORBIDDEN: department_mismatch - Production can only reopen work orders in their own or delegated department'
        USING errcode = '42501';
    END IF;
    v_is_cover := private.is_acting_as_cover(v_caller_id, v_machine_dept);
  END IF;

  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;

  IF v_current_wo.status <> 'verifiedClosed' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Only verifiedClosed work orders can be reopened (current: %)', v_current_wo.status
      USING errcode = 'P0001';
  END IF;

  -- Preserve original closed_at / closed_by on the row AND in the immutable CLOSED event
  UPDATE public.work_orders
  SET status = 'open',
      review_note = v_clean_reason,
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version,
    shift, is_cover
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REOPENED', v_caller_id,
    p_occurred_at, v_server_time, 'verifiedClosed', 'open',
    jsonb_build_object(
      'reason', v_clean_reason,
      'previous_closed_at', v_current_wo.closed_at,
      'previous_closed_by', v_current_wo.closed_by,
      'is_cover', v_is_cover
    ),
    p_device_id, p_app_version,
    private.cairo_shift_at(v_server_time), v_is_cover
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'REOPEN_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_resume_work_order(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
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
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  SELECT result INTO v_existing_cmd FROM public.work_order_commands WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN RETURN v_existing_cmd; END IF;

  SELECT * INTO v_current_wo FROM public.work_orders WHERE id = p_wo_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;
  IF v_current_wo.version <> p_expected_version THEN
    RAISE EXCEPTION 'CONFLICT: Version mismatch (current: %, expected: %)', v_current_wo.version, p_expected_version
      USING errcode = '40001';
  END IF;

  IF NOT (
    v_current_wo.assigned_to_technician_id = v_caller_id
    OR private.can('order_assign')
  ) THEN
    RAISE EXCEPTION 'FORBIDDEN: Only assignee or maintenance lead can resume work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.status <> 'pendingParts' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot resume work order from status %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'inProgress',
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'PARTS_RECEIVED', v_caller_id,
    p_occurred_at, v_server_time, 'pendingParts', 'inProgress',
    '{}'::jsonb,
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'RESUME_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;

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

CREATE OR REPLACE FUNCTION public.rpc_start_work_order(p_command_id uuid, p_wo_id uuid, p_expected_version integer, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now())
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
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := private.current_app_role();

  IF NOT private.can('order_execute') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance staff can start repair' USING errcode = '42501';
  END IF;

  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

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

  IF v_current_wo.status <> 'assigned' THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot start ticket in status % (must be assigned)', v_current_wo.status
      USING errcode = 'P0001';
  END IF;

  UPDATE public.work_orders
  SET status = 'inProgress',
      started_at = COALESCE(started_at, v_server_time),
      version = version + 1,
      updated_at = v_server_time
  WHERE id = p_wo_id;

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'REPAIR_STARTED', v_caller_id,
    p_occurred_at, v_server_time, 'assigned', 'inProgress', '{}'::jsonb,
    p_device_id, p_app_version
  );

  SELECT to_jsonb(w) INTO v_result FROM public.work_orders w WHERE w.id = p_wo_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'START_WORK_ORDER', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.rpc_add_work_order_part(p_command_id uuid, p_part_id uuid, p_wo_id uuid, p_part_code text, p_part_name text, p_quantity numeric, p_unit_cost numeric DEFAULT NULL::numeric, p_device_id text DEFAULT NULL::text, p_app_version text DEFAULT NULL::text, p_occurred_at timestamp with time zone DEFAULT now(), p_spare_part_id uuid DEFAULT NULL::uuid)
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
  v_catalog_part RECORD;
  v_final_code TEXT := p_part_code;
  v_final_name TEXT := p_part_name;
  v_final_cost NUMERIC := p_unit_cost;
  v_shortfall NUMERIC(12,2) := 0;
  v_result JSONB;
  v_server_time TIMESTAMPTZ := NOW();
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(p_command_id::text));
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;
  PERFORM private.assert_password_changed();

  v_role := private.current_app_role();

  IF NOT private.can('order_execute') THEN
    RAISE EXCEPTION 'FORBIDDEN: Only Maintenance staff can record spare parts' USING errcode = '42501';
  END IF;

  SELECT result INTO v_existing_cmd
  FROM public.work_order_commands
  WHERE command_id = p_command_id;
  IF v_existing_cmd IS NOT NULL THEN
    RETURN v_existing_cmd;
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_quantity - Quantity must be positive' USING errcode = 'P0001';
  END IF;

  SELECT * INTO v_current_wo
  FROM public.work_orders
  WHERE id = p_wo_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NOT_FOUND: Work order % not found', p_wo_id USING errcode = 'P0002';
  END IF;

  IF v_current_wo.assigned_to_technician_id IS DISTINCT FROM v_caller_id
     AND NOT EXISTS (
       SELECT 1 FROM public.work_order_specialty_tracks t
       WHERE t.work_order_id = p_wo_id AND t.assigned_to = v_caller_id
     )
     AND NOT private.is_maintenance_lead()
  THEN
    RAISE EXCEPTION 'FORBIDDEN: You are not assigned to this work order' USING errcode = '42501';
  END IF;

  IF v_current_wo.status NOT IN ('inProgress', 'pendingParts') THEN
    RAISE EXCEPTION 'ILLEGAL_STATE: Cannot add parts when ticket status is %', v_current_wo.status USING errcode = 'P0001';
  END IF;

  IF p_spare_part_id IS NOT NULL THEN
    SELECT * INTO v_catalog_part
    FROM public.spare_parts
    WHERE id = p_spare_part_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'NOT_FOUND: part_not_found (%)' , p_spare_part_id USING errcode = 'P0002';
    END IF;

    IF v_catalog_part.unit = 'piece' AND p_quantity <> TRUNC(p_quantity) THEN
      RAISE EXCEPTION 'INVALID_ARGUMENT: invalid_quantity - Fractional quantity not allowed for piece parts'
        USING errcode = 'P0001';
    END IF;

    v_final_code := v_catalog_part.part_code;
    v_final_name := v_catalog_part.name;
    v_final_cost := v_catalog_part.unit_cost;
    v_shortfall := GREATEST(0, p_quantity - v_catalog_part.quantity_on_hand);

    UPDATE public.spare_parts
    SET quantity_on_hand = GREATEST(0, quantity_on_hand - p_quantity)
    WHERE id = p_spare_part_id;
  END IF;

  INSERT INTO public.work_order_parts (
    id, work_order_id, command_id, spare_part_id, part_code, part_name,
    quantity, unit_cost, stock_shortfall, added_by, occurred_at, received_at
  ) VALUES (
    p_part_id, p_wo_id, p_command_id, p_spare_part_id, v_final_code, v_final_name,
    p_quantity, v_final_cost, v_shortfall, v_caller_id, p_occurred_at, v_server_time
  );

  INSERT INTO public.work_order_events (
    id, work_order_id, command_id, event_type, actor_id,
    occurred_at, received_at, old_status, new_status, payload, device_id, app_version
  ) VALUES (
    gen_random_uuid(), p_wo_id, p_command_id, 'SPARE_PART_ADDED', v_caller_id,
    p_occurred_at, v_server_time, v_current_wo.status, v_current_wo.status,
    jsonb_build_object(
      'spare_part_id', p_spare_part_id,
      'part_name', v_final_name,
      'part_code', v_final_code,
      'quantity', p_quantity,
      'unit_cost', v_final_cost,
      'stock_shortfall', v_shortfall
    ),
    p_device_id, p_app_version
  );

  SELECT to_jsonb(p) INTO v_result
  FROM public.work_order_parts p
  WHERE p.id = p_part_id;

  INSERT INTO public.work_order_commands (
    command_id, work_order_id, command_type, actor_id, created_at, processed_at, result
  ) VALUES (
    p_command_id, p_wo_id, 'ADD_WORK_ORDER_PART', v_caller_id, p_occurred_at, v_server_time, v_result
  );

  RETURN v_result;
END;
$function$;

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

NOTIFY pgrst, 'reload schema';
