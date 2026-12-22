-- =============================================================================
-- Requests that are not machine breakdowns, each on a path the admin draws:
-- workshop repair/making requests, forklifts, air conditioning, anything later.
--
--   workshops             a department's own workshop (die shop...) or a making workshop
--   department_engineers  who approves for a department
--   request_flows/_steps  the kinds of request, and the steps each one goes through
--   requests/_events      the requests themselves and what happened to them
--
-- A step says who does it: roles, the department's engineer, the department's
-- workshop, the making workshop, named people, or whoever sent the request.
-- One step may ask "inside or outside?"; later steps can belong to one answer only.
-- status 'trial' = only the admin sees it.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. Workshops and department engineers
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.workshops (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  kind TEXT NOT NULL CHECK (kind IN ('section', 'making')),
  name_ar TEXT NOT NULL CHECK (char_length(btrim(name_ar)) BETWEEN 2 AND 80),
  name_en TEXT NOT NULL DEFAULT '',
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- One workshop may serve several departments; a department has one workshop.
CREATE TABLE IF NOT EXISTS public.workshop_departments (
  department TEXT PRIMARY KEY REFERENCES public.factory_departments(code) ON UPDATE CASCADE ON DELETE CASCADE,
  workshop_id UUID NOT NULL REFERENCES public.workshops(id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS public.workshop_members (
  workshop_id UUID NOT NULL REFERENCES public.workshops(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  PRIMARY KEY (workshop_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_workshop_members_user ON public.workshop_members (user_id);
CREATE TABLE IF NOT EXISTS public.department_engineers (
  department TEXT NOT NULL REFERENCES public.factory_departments(code) ON UPDATE CASCADE ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  PRIMARY KEY (department, user_id)
);
CREATE INDEX IF NOT EXISTS idx_department_engineers_user ON public.department_engineers (user_id);

-- ---------------------------------------------------------------------------
-- 2. Kinds of request and their steps
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.request_flows (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE CHECK (code ~ '^[A-Z][A-Z0-9]{0,7}$'),
  name_ar TEXT NOT NULL CHECK (char_length(btrim(name_ar)) BETWEEN 2 AND 80),
  name_en TEXT NOT NULL DEFAULT '',
  icon TEXT NOT NULL DEFAULT 'clipboard',
  status TEXT NOT NULL DEFAULT 'trial' CHECK (status IN ('active', 'trial', 'soon', 'hidden')),
  target TEXT NOT NULL DEFAULT 'none' CHECK (target IN ('machine', 'unit', 'none')),
  creator_roles TEXT[] NOT NULL DEFAULT '{}',        -- roles that may send one; with nobody below, empty = everyone
  creator_workshop BOOLEAN NOT NULL DEFAULT false,   -- members of a department workshop may send one
  -- Questions: [{key, ar, en, type: text|long|number|date|choice, options: [], required, step}]
  -- step = '' asks when the request is sent, otherwise when that step is finished.
  fields JSONB NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(fields) = 'array'),
  last_number INT NOT NULL DEFAULT 0,
  sort INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.request_flow_steps (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  flow_id UUID NOT NULL REFERENCES public.request_flows(id) ON DELETE CASCADE,
  position INT NOT NULL,
  code TEXT NOT NULL,
  name_ar TEXT NOT NULL CHECK (char_length(btrim(name_ar)) BETWEEN 2 AND 80),
  name_en TEXT NOT NULL DEFAULT '',
  actor TEXT NOT NULL DEFAULT 'roles' CHECK (actor IN ('roles', 'requester', 'department_engineer', 'section_workshop', 'making_workshop', 'people')),
  roles TEXT[] NOT NULL DEFAULT '{}',
  people UUID[] NOT NULL DEFAULT '{}',
  route TEXT CHECK (route IN ('inside', 'outside')),   -- null = both
  asks_route BOOLEAN NOT NULL DEFAULT false,
  note_required BOOLEAN NOT NULL DEFAULT false,
  hours NUMERIC CHECK (hours > 0),
  UNIQUE (flow_id, code)
);
CREATE INDEX IF NOT EXISTS idx_flow_steps_flow ON public.request_flow_steps (flow_id, position);
CREATE TABLE IF NOT EXISTS public.request_units (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  flow_id UUID NOT NULL REFERENCES public.request_flows(id) ON DELETE CASCADE,
  code TEXT NOT NULL,
  name TEXT NOT NULL DEFAULT '',
  location TEXT NOT NULL DEFAULT '',
  is_active BOOLEAN NOT NULL DEFAULT true,
  UNIQUE (flow_id, code)
);

-- ---------------------------------------------------------------------------
-- 3. The requests
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.requests (
  id UUID PRIMARY KEY,
  code TEXT NOT NULL UNIQUE,
  flow_id UUID NOT NULL REFERENCES public.request_flows(id),
  department TEXT REFERENCES public.factory_departments(code) ON UPDATE CASCADE,
  machine_id TEXT REFERENCES public.machines(id),
  unit_id UUID REFERENCES public.request_units(id),
  workshop_id UUID REFERENCES public.workshops(id),    -- the making workshop
  title TEXT NOT NULL CHECK (char_length(btrim(title)) BETWEEN 2 AND 160),
  description TEXT NOT NULL DEFAULT '',
  data JSONB NOT NULL DEFAULT '{}',
  urgent BOOLEAN NOT NULL DEFAULT false,
  route TEXT CHECK (route IN ('inside', 'outside')),
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'done', 'rejected', 'cancelled')),
  step_id UUID REFERENCES public.request_flow_steps(id),
  step_since TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_by UUID NOT NULL REFERENCES auth.users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  closed_at TIMESTAMPTZ,
  CHECK ((status = 'open') = (step_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_requests_flow ON public.requests (flow_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_requests_step ON public.requests (step_id) WHERE step_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_requests_creator ON public.requests (created_by);
CREATE TABLE IF NOT EXISTS public.request_events (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  request_id UUID NOT NULL REFERENCES public.requests(id) ON DELETE CASCADE,
  action TEXT NOT NULL CHECK (action IN ('created', 'next', 'back', 'reject', 'cancel', 'comment', 'file')),
  step_name TEXT NOT NULL DEFAULT '',     -- the step this was done on, as it was called then
  note TEXT NOT NULL DEFAULT '',
  data JSONB NOT NULL DEFAULT '{}',
  actor_id UUID NOT NULL REFERENCES auth.users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_request_events ON public.request_events (request_id, id);
CREATE TABLE IF NOT EXISTS public.request_files (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id UUID NOT NULL REFERENCES public.requests(id) ON DELETE CASCADE,
  storage_path TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL DEFAULT '',
  uploaded_by UUID NOT NULL REFERENCES auth.users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_request_files ON public.request_files (request_id);

-- ---------------------------------------------------------------------------
-- 4. Who is who
-- ---------------------------------------------------------------------------
-- May this person finish this step of this request?
CREATE OR REPLACE FUNCTION private.may_do_step(p_user uuid, p_step public.request_flow_steps, p_department text, p_workshop uuid, p_creator uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT coalesce((
    SELECT upper(u.role) = 'ADMIN' OR CASE p_step.actor
      WHEN 'requester' THEN u.id = p_creator
      WHEN 'department_engineer' THEN EXISTS (SELECT 1 FROM public.department_engineers e WHERE e.user_id = u.id AND e.department = p_department)
      WHEN 'section_workshop' THEN EXISTS (SELECT 1 FROM public.workshop_members m JOIN public.workshop_departments d ON d.workshop_id = m.workshop_id
                                           WHERE m.user_id = u.id AND d.department = p_department)
      WHEN 'making_workshop' THEN EXISTS (SELECT 1 FROM public.workshop_members m JOIN public.workshops w ON w.id = m.workshop_id AND w.kind = 'making'
                                          WHERE m.user_id = u.id AND (p_workshop IS NULL OR w.id = p_workshop))
      WHEN 'people' THEN u.id = ANY (p_step.people)
      ELSE upper(u.role) = ANY (p_step.roles)
           AND (p_department IS NULL OR upper(private.effective_role(u.role)) NOT IN ('OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER')
                OR private.user_owns_department(u.id, p_department))
    END
    FROM public.user_profiles u WHERE u.id = p_user AND u.is_active), false)
$$;

CREATE OR REPLACE FUNCTION private.may_send_request(p_user uuid, p_flow public.request_flows)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT coalesce((
    SELECT upper(u.role) = 'ADMIN' AND p_flow.status IN ('active', 'trial')
        OR p_flow.status = 'active' AND private.role_has(u.role, 'page_requests') AND (
             upper(u.role) = ANY (p_flow.creator_roles)
             OR (p_flow.creator_workshop AND EXISTS (SELECT 1 FROM public.workshop_members m JOIN public.workshops w ON w.id = m.workshop_id AND w.kind = 'section' WHERE m.user_id = u.id))
             OR (p_flow.creator_roles = '{}' AND NOT p_flow.creator_workshop))
    FROM public.user_profiles u WHERE u.id = p_user AND u.is_active), false)
$$;

-- A request is seen by who sent it, by everyone with a step on it, and by the managers.
CREATE OR REPLACE FUNCTION private.can_see_request(p_request public.requests)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT private.is_admin() OR (
    EXISTS (SELECT 1 FROM public.request_flows f WHERE f.id = p_request.flow_id AND f.status IN ('active', 'hidden'))
    AND (
      (p_request.created_by = auth.uid() AND EXISTS (SELECT 1 FROM public.user_profiles u WHERE u.id = auth.uid() AND u.is_active))
      OR upper(coalesce(private.current_app_role(), '')) = 'PLANT_MANAGER'
      OR EXISTS (SELECT 1 FROM public.request_flow_steps s
                 WHERE s.flow_id = p_request.flow_id AND s.actor <> 'requester'
                   AND private.may_do_step(auth.uid(), s, p_request.department, p_request.workshop_id, p_request.created_by))))
$$;

-- ---------------------------------------------------------------------------
-- 5. Access
-- ---------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['workshops', 'workshop_departments', 'workshop_members', 'department_engineers', 'request_flows', 'request_flow_steps', 'request_units'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO authenticated', t);
    EXECUTE format('GRANT ALL ON public.%I TO service_role', t);
    EXECUTE format('DROP POLICY IF EXISTS setup_read ON public.%I', t);
    EXECUTE format('CREATE POLICY setup_read ON public.%I FOR SELECT TO authenticated USING (true)', t);
    EXECUTE format('DROP POLICY IF EXISTS setup_admin ON public.%I', t);
    EXECUTE format('CREATE POLICY setup_admin ON public.%I FOR ALL TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()))', t);
    EXECUTE format('DROP TRIGGER IF EXISTS trg_log_setup_change ON public.%I', t);
    EXECUTE format('CREATE TRIGGER trg_log_setup_change AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.log_setup_change()', t);
  END LOOP;
  FOREACH t IN ARRAY ARRAY['requests', 'request_events', 'request_files'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
    EXECUTE format('GRANT SELECT ON public.%I TO authenticated', t);
    EXECUTE format('GRANT ALL ON public.%I TO service_role', t);
    EXECUTE format('DROP POLICY IF EXISTS block_until_password_changed ON public.%I', t);
    EXECUTE format('CREATE POLICY block_until_password_changed ON public.%I AS RESTRICTIVE FOR ALL TO authenticated USING (NOT (SELECT private.must_change_password()))', t);
  END LOOP;
END $$;
DROP POLICY IF EXISTS requests_read ON public.requests;
CREATE POLICY requests_read ON public.requests FOR SELECT TO authenticated USING (private.can_see_request(requests));
DROP POLICY IF EXISTS request_events_read ON public.request_events;
CREATE POLICY request_events_read ON public.request_events FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.requests r WHERE r.id = request_id));
DROP POLICY IF EXISTS request_files_read ON public.request_files;
CREATE POLICY request_files_read ON public.request_files FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.requests r WHERE r.id = request_id));

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('request-files', 'request-files', false, 10485760, ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
ON CONFLICT (id) DO NOTHING;
CREATE OR REPLACE FUNCTION private.can_see_request_file(p_name text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT NOT private.must_change_password() AND EXISTS (SELECT 1 FROM public.requests r WHERE r.id = private.attachment_work_order_id(p_name) AND private.can_see_request(r)) $$;
DROP POLICY IF EXISTS "Request files: read" ON storage.objects;
CREATE POLICY "Request files: read" ON storage.objects FOR SELECT TO authenticated USING (bucket_id = 'request-files' AND private.can_see_request_file(name));
DROP POLICY IF EXISTS "Request files: upload" ON storage.objects;
CREATE POLICY "Request files: upload" ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = 'request-files' AND private.can_see_request_file(name));
DROP POLICY IF EXISTS "Request files: admin delete" ON storage.objects;
CREATE POLICY "Request files: admin delete" ON storage.objects FOR DELETE TO authenticated USING (bucket_id = 'request-files' AND (SELECT private.is_admin()));

-- ---------------------------------------------------------------------------
-- 6. Sending and moving a request
-- ---------------------------------------------------------------------------
-- Keeps only the answers this moment asks for, and insists on the required ones.
CREATE OR REPLACE FUNCTION private.request_answers(p_fields jsonb, p_step text, p_data jsonb)
 RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path TO ''
AS $$
DECLARE
  f jsonb;
  v text;
  out jsonb := '{}';
BEGIN
  FOR f IN SELECT * FROM jsonb_array_elements(p_fields) LOOP
    CONTINUE WHEN coalesce(f ->> 'step', '') <> p_step;
    v := left(btrim(coalesce(p_data ->> (f ->> 'key'), '')), 1000);
    IF v = '' THEN
      IF coalesce((f ->> 'required')::boolean, false) THEN
        RAISE EXCEPTION 'FIELD_REQUIRED: %', f ->> 'ar' USING ERRCODE = 'P0001';
      END IF;
      CONTINUE;
    END IF;
    IF f ->> 'type' = 'number' AND v !~ '^-?[0-9]+(\.[0-9]+)?$'
       OR f ->> 'type' = 'date' AND v !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
       OR f ->> 'type' = 'choice' AND NOT coalesce(f -> 'options', '[]') ? v THEN
      RAISE EXCEPTION 'FIELD_INVALID: %', f ->> 'ar' USING ERRCODE = 'P0001';
    END IF;
    out := out || jsonb_build_object(f ->> 'key', v);
  END LOOP;
  RETURN out;
END $$;

CREATE OR REPLACE FUNCTION public.rpc_request_create(p_id uuid, p_flow_id uuid, p_title text, p_description text DEFAULT '', p_department text DEFAULT NULL,
  p_machine_id text DEFAULT NULL, p_unit_id uuid DEFAULT NULL, p_workshop_id uuid DEFAULT NULL, p_urgent boolean DEFAULT false, p_data jsonb DEFAULT '{}')
 RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_flow public.request_flows;
  v_step uuid;
  v_dept text := p_department;
  v_code text;
  v_data jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  -- The same request sent twice by a weak connection is one request.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_id::text, 0));
  SELECT code INTO v_code FROM public.requests WHERE id = p_id AND created_by = v_uid;
  IF FOUND THEN RETURN v_code; END IF;

  SELECT * INTO v_flow FROM public.request_flows WHERE id = p_flow_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: flow' USING ERRCODE = 'P0002'; END IF;
  IF NOT private.may_send_request(v_uid, v_flow) THEN RAISE EXCEPTION 'FORBIDDEN: Your role cannot send this request' USING ERRCODE = '42501'; END IF;
  IF p_machine_id IS NOT NULL THEN
    v_dept := private.machine_department(p_machine_id);
    IF v_dept IS NULL THEN RAISE EXCEPTION 'NOT_FOUND: machine' USING ERRCODE = 'P0002'; END IF;
  ELSIF v_dept IS NULL THEN
    v_dept := private.current_app_department();
  END IF;
  IF v_flow.target = 'machine' AND p_machine_id IS NULL AND v_dept IS NULL THEN
    RAISE EXCEPTION 'VALIDATION: department_required' USING ERRCODE = '22023';
  END IF;
  IF p_unit_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.request_units WHERE id = p_unit_id AND flow_id = p_flow_id) THEN
    RAISE EXCEPTION 'VALIDATION: unit' USING ERRCODE = '22023';
  END IF;
  -- A workshop technician sends for the departments their workshop serves.
  IF v_flow.creator_workshop AND NOT private.is_admin() AND NOT EXISTS (
       SELECT 1 FROM public.workshop_members m JOIN public.workshop_departments d ON d.workshop_id = m.workshop_id
       WHERE m.user_id = v_uid AND d.department = v_dept)
     AND NOT upper((SELECT role FROM public.user_profiles WHERE id = v_uid)) = ANY (v_flow.creator_roles) THEN
    RAISE EXCEPTION 'FORBIDDEN: this department is not served by your workshop' USING ERRCODE = '42501';
  END IF;
  v_data := private.request_answers(v_flow.fields, '', coalesce(p_data, '{}'));
  SELECT s.id INTO v_step FROM public.request_flow_steps s WHERE s.flow_id = p_flow_id AND s.route IS NULL ORDER BY s.position LIMIT 1;
  IF v_step IS NULL THEN RAISE EXCEPTION 'VALIDATION: flow_has_no_steps' USING ERRCODE = '22023'; END IF;

  UPDATE public.request_flows SET last_number = last_number + 1 WHERE id = p_flow_id RETURNING last_number INTO v_flow.last_number;
  v_code := v_flow.code || '-' || lpad(v_flow.last_number::text, greatest(3, length(v_flow.last_number::text)), '0');
  INSERT INTO public.requests (id, code, flow_id, department, machine_id, unit_id, workshop_id, title, description, data, urgent, step_id, created_by)
  VALUES (p_id, v_code, p_flow_id, v_dept, p_machine_id, p_unit_id, p_workshop_id, btrim(p_title), left(btrim(coalesce(p_description, '')), 2000), v_data, coalesce(p_urgent, false), v_step, v_uid);
  INSERT INTO public.request_events (request_id, action, actor_id) VALUES (p_id, 'created', v_uid);
  RETURN v_code;
END $$;

CREATE OR REPLACE FUNCTION public.rpc_request_act(p_id uuid, p_action text, p_note text DEFAULT '', p_step_id uuid DEFAULT NULL, p_route text DEFAULT NULL,
  p_workshop_id uuid DEFAULT NULL, p_data jsonb DEFAULT '{}')
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  r public.requests;
  s public.request_flow_steps;
  v_next public.request_flow_steps;
  v_note text := left(btrim(coalesce(p_note, '')), 2000);
  v_data jsonb := '{}';
  v_route text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  SELECT * INTO r FROM public.requests WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT private.can_see_request(r) THEN RAISE EXCEPTION 'NOT_FOUND: request' USING ERRCODE = 'P0002'; END IF;

  IF p_action = 'comment' THEN
    IF v_note = '' THEN RAISE EXCEPTION 'VALIDATION: note_required' USING ERRCODE = '22023'; END IF;
    INSERT INTO public.request_events (request_id, action, note, actor_id) VALUES (p_id, 'comment', v_note, v_uid);
    UPDATE public.requests SET updated_at = now() WHERE id = p_id;
    RETURN;
  END IF;

  IF r.status <> 'open' THEN RAISE EXCEPTION 'ILLEGAL_STATE: request is closed' USING ERRCODE = 'P0001'; END IF;
  SELECT * INTO s FROM public.request_flow_steps WHERE id = r.step_id;
  IF p_action = 'cancel' THEN
    IF r.created_by <> v_uid AND NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501'; END IF;
    UPDATE public.requests SET status = 'cancelled', step_id = NULL, closed_at = now(), updated_at = now() WHERE id = p_id;
    INSERT INTO public.request_events (request_id, action, step_name, note, actor_id) VALUES (p_id, 'cancel', s.name_ar, v_note, v_uid);
    RETURN;
  END IF;

  IF p_step_id IS NOT NULL AND p_step_id <> r.step_id THEN RAISE EXCEPTION 'CONFLICT: the request has moved on' USING ERRCODE = '40001'; END IF;
  IF NOT private.may_do_step(v_uid, s, r.department, r.workshop_id, r.created_by) THEN
    RAISE EXCEPTION 'FORBIDDEN: this step is not yours' USING ERRCODE = '42501';
  END IF;

  IF p_action = 'reject' THEN
    IF v_note = '' THEN RAISE EXCEPTION 'VALIDATION: note_required' USING ERRCODE = '22023'; END IF;
    UPDATE public.requests SET status = 'rejected', step_id = NULL, closed_at = now(), updated_at = now() WHERE id = p_id;
  ELSIF p_action = 'back' THEN
    IF v_note = '' THEN RAISE EXCEPTION 'VALIDATION: note_required' USING ERRCODE = '22023'; END IF;
    SELECT * INTO v_next FROM public.request_flow_steps x
    WHERE x.flow_id = r.flow_id AND x.position < s.position AND (x.route IS NULL OR x.route = r.route) ORDER BY x.position DESC LIMIT 1;
    IF NOT FOUND THEN RAISE EXCEPTION 'VALIDATION: first_step' USING ERRCODE = '22023'; END IF;
    UPDATE public.requests SET step_id = v_next.id, step_since = now(), updated_at = now(),
      route = CASE WHEN v_next.asks_route THEN NULL ELSE route END WHERE id = p_id;
  ELSIF p_action = 'next' THEN
    IF s.note_required AND v_note = '' THEN RAISE EXCEPTION 'VALIDATION: note_required' USING ERRCODE = '22023'; END IF;
    v_route := r.route;
    IF s.asks_route THEN
      IF p_route IS NULL OR p_route NOT IN ('inside', 'outside') THEN RAISE EXCEPTION 'VALIDATION: route_required' USING ERRCODE = '22023'; END IF;
      v_route := p_route;
    END IF;
    v_data := private.request_answers((SELECT fields FROM public.request_flows WHERE id = r.flow_id), s.code, coalesce(p_data, '{}'));
    IF s.asks_route THEN v_data := v_data || jsonb_build_object('route', v_route); END IF;
    SELECT * INTO v_next FROM public.request_flow_steps x
    WHERE x.flow_id = r.flow_id AND x.position > s.position AND (x.route IS NULL OR x.route = v_route) ORDER BY x.position LIMIT 1;
    UPDATE public.requests SET
      route = v_route, workshop_id = coalesce(p_workshop_id, workshop_id), data = data || (v_data - 'route'),
      step_id = v_next.id, step_since = now(), updated_at = now(),
      status = CASE WHEN v_next.id IS NULL THEN 'done' ELSE 'open' END,
      closed_at = CASE WHEN v_next.id IS NULL THEN now() END
    WHERE id = p_id;
  ELSE
    RAISE EXCEPTION 'VALIDATION: action' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.request_events (request_id, action, step_name, note, data, actor_id) VALUES (p_id, p_action, s.name_ar, v_note, v_data, v_uid);
END $$;

CREATE OR REPLACE FUNCTION public.rpc_request_add_file(p_id uuid, p_path text, p_name text DEFAULT '')
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE r public.requests;
BEGIN
  PERFORM private.assert_password_changed();
  SELECT * INTO r FROM public.requests WHERE id = p_id;
  IF NOT FOUND OR NOT private.can_see_request(r) THEN RAISE EXCEPTION 'NOT_FOUND: request' USING ERRCODE = 'P0002'; END IF;
  IF split_part(p_path, '/', 1) <> p_id::text OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'request-files' AND o.name = p_path) THEN
    RAISE EXCEPTION 'VALIDATION: file' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.request_files (request_id, storage_path, name, uploaded_by) VALUES (p_id, p_path, left(coalesce(p_name, ''), 200), auth.uid()) ON CONFLICT DO NOTHING;
  UPDATE public.requests SET updated_at = now() WHERE id = p_id;
END $$;

-- What the signed-in person may do with each request they can see.
CREATE OR REPLACE FUNCTION public.rpc_my_request_rights()
 RETURNS TABLE (flow_id uuid, can_send boolean) LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$ SELECT f.id, private.may_send_request(auth.uid(), f) FROM public.request_flows f $$;
CREATE OR REPLACE FUNCTION public.rpc_requests_waiting_for_me()
 RETURNS SETOF uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT r.id FROM public.requests r JOIN public.request_flow_steps s ON s.id = r.step_id
  WHERE r.status = 'open' AND private.can_see_request(r) AND private.may_do_step(auth.uid(), s, r.department, r.workshop_id, r.created_by)
$$;

-- ---------------------------------------------------------------------------
-- 7. The admin draws a path: the kind of request, its steps and its units together
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_admin_save_flow(p_flow jsonb)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_id uuid := (p_flow ->> 'id')::uuid;
  v_keep uuid[] := '{}';
  v_step jsonb;
  v_step_id uuid;
  v_pos int := 0;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  IF jsonb_array_length(coalesce(p_flow -> 'steps', '[]')) = 0 THEN RAISE EXCEPTION 'VALIDATION: flow_has_no_steps' USING ERRCODE = '22023'; END IF;
  IF v_id IS NULL THEN
    INSERT INTO public.request_flows (code, name_ar) VALUES (upper(btrim(p_flow ->> 'code')), btrim(p_flow ->> 'name_ar')) RETURNING id INTO v_id;
  END IF;
  UPDATE public.request_flows SET
    name_ar = btrim(p_flow ->> 'name_ar'), name_en = btrim(coalesce(p_flow ->> 'name_en', '')), icon = coalesce(p_flow ->> 'icon', icon),
    status = coalesce(p_flow ->> 'status', status), target = coalesce(p_flow ->> 'target', target),
    creator_roles = ARRAY(SELECT jsonb_array_elements_text(coalesce(p_flow -> 'creator_roles', '[]'))),
    creator_workshop = coalesce((p_flow ->> 'creator_workshop')::boolean, false),
    fields = coalesce(p_flow -> 'fields', '[]')
  WHERE id = v_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: flow' USING ERRCODE = 'P0002'; END IF;

  FOR v_step IN SELECT * FROM jsonb_array_elements(p_flow -> 'steps') LOOP
    v_pos := v_pos + 1;
    v_step_id := coalesce((v_step ->> 'id')::uuid, gen_random_uuid());
    INSERT INTO public.request_flow_steps AS t (id, flow_id, position, code, name_ar, name_en, actor, roles, people, route, asks_route, note_required, hours)
    VALUES (v_step_id, v_id, v_pos, coalesce(nullif(v_step ->> 'code', ''), 's' || left(replace(v_step_id::text, '-', ''), 8)), btrim(v_step ->> 'name_ar'), btrim(coalesce(v_step ->> 'name_en', '')),
      coalesce(v_step ->> 'actor', 'roles'), ARRAY(SELECT jsonb_array_elements_text(coalesce(v_step -> 'roles', '[]'))),
      ARRAY(SELECT jsonb_array_elements_text(coalesce(v_step -> 'people', '[]'))::uuid), nullif(v_step ->> 'route', ''),
      coalesce((v_step ->> 'asks_route')::boolean, false), coalesce((v_step ->> 'note_required')::boolean, false), nullif(v_step ->> 'hours', '')::numeric)
    ON CONFLICT (id) DO UPDATE SET position = EXCLUDED.position, name_ar = EXCLUDED.name_ar, name_en = EXCLUDED.name_en, actor = EXCLUDED.actor, roles = EXCLUDED.roles,
      people = EXCLUDED.people, route = EXCLUDED.route, asks_route = EXCLUDED.asks_route, note_required = EXCLUDED.note_required, hours = EXCLUDED.hours
      WHERE t.flow_id = v_id;
    v_keep := v_keep || v_step_id;
  END LOOP;
  -- A step that still has requests on it cannot disappear under them.
  IF EXISTS (SELECT 1 FROM public.requests r JOIN public.request_flow_steps s ON s.id = r.step_id WHERE s.flow_id = v_id AND s.id <> ALL (v_keep)) THEN
    RAISE EXCEPTION 'VALIDATION: step_in_use' USING ERRCODE = '22023';
  END IF;
  DELETE FROM public.request_flow_steps WHERE flow_id = v_id AND id <> ALL (v_keep);
  IF NOT EXISTS (SELECT 1 FROM public.request_flow_steps WHERE flow_id = v_id AND route IS NULL) THEN
    RAISE EXCEPTION 'VALIDATION: flow_has_no_steps' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.request_flow_steps s WHERE s.flow_id = v_id AND s.route IS NOT NULL
             AND NOT EXISTS (SELECT 1 FROM public.request_flow_steps a WHERE a.flow_id = v_id AND a.asks_route AND a.position < s.position)) THEN
    RAISE EXCEPTION 'VALIDATION: route_step_missing' USING ERRCODE = '22023';
  END IF;
  RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION public.rpc_admin_delete_request(p_id uuid, p_reason text)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE r public.requests;
BEGIN
  IF NOT private.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN: Admin access required' USING ERRCODE = '42501'; END IF;
  PERFORM private.assert_password_changed();
  DELETE FROM public.requests WHERE id = p_id RETURNING * INTO r;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND: request' USING ERRCODE = 'P0002'; END IF;
  PERFORM private.admin_log(auth.uid(), 'request.delete', NULL, jsonb_build_object('what', r.code, 'reason', left(coalesce(p_reason, ''), 500), 'before', to_jsonb(r)));
END $$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['rpc_request_create(uuid,uuid,text,text,text,text,uuid,uuid,boolean,jsonb)', 'rpc_request_act(uuid,text,text,uuid,text,uuid,jsonb)',
    'rpc_request_add_file(uuid,text,text)', 'rpc_my_request_rights()', 'rpc_requests_waiting_for_me()', 'rpc_admin_save_flow(jsonb)', 'rpc_admin_delete_request(uuid,text)'] LOOP
    EXECUTE 'REVOKE EXECUTE ON FUNCTION public.' || f || ' FROM PUBLIC, anon';
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.' || f || ' TO authenticated';
  END LOOP;
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
     AND NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'requests') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.requests;
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 8. First paths
-- ---------------------------------------------------------------------------
INSERT INTO public.workshops (kind, name_ar, name_en)
SELECT * FROM (VALUES ('making', 'ورشة التصنيع', 'Making workshop'), ('section', 'ورشة الدايات (Die Shop)', 'Die shop')) v(kind, name_ar, name_en)
WHERE NOT EXISTS (SELECT 1 FROM public.workshops);
INSERT INTO public.workshop_departments (department, workshop_id)
SELECT d.code, w.id FROM public.factory_departments d, public.workshops w
WHERE d.code IN ('drawing', 'stranding') AND w.name_en = 'Die shop' ON CONFLICT DO NOTHING;

DO $$
DECLARE
  v uuid;
  k record;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.request_flows WHERE code = 'WR') THEN
    INSERT INTO public.request_flows (code, name_ar, name_en, icon, status, target, creator_workshop, sort, fields) VALUES
      ('WR', 'طلب إصلاح / تصنيع', 'Workshop repair / making request', 'hammer', 'trial', 'machine', true, 10, '[
        {"key":"job","ar":"نوع الشغل","en":"Job","type":"choice","options":["تصنيع جديد","إصلاح","تجليخ وتلميع","تعديل مقاس"],"required":true,"step":""},
        {"key":"quantity","ar":"الكمية","en":"Quantity","type":"number","required":true,"step":""},
        {"key":"material","ar":"الخامة","en":"Material","type":"text","step":""},
        {"key":"size","ar":"المقاس أو رقم الرسمة","en":"Size or drawing no.","type":"text","step":""},
        {"key":"needed_by","ar":"مطلوب يوم","en":"Needed by","type":"date","step":""},
        {"key":"made_by","ar":"اللي نفّذ","en":"Made by","type":"text","step":"make"},
        {"key":"work_hours","ar":"ساعات الشغل","en":"Work hours","type":"number","step":"make"},
        {"key":"supplier","ar":"المورد","en":"Supplier","type":"text","required":true,"step":"order"},
        {"key":"order_no","ar":"رقم أمر الشراء","en":"Purchase order no.","type":"text","step":"order"},
        {"key":"cost","ar":"التكلفة (جنيه)","en":"Cost (EGP)","type":"number","step":"order"},
        {"key":"arrives","ar":"ميعاد التوريد","en":"Delivery date","type":"date","step":"order"}
      ]') RETURNING id INTO v;
    INSERT INTO public.request_flow_steps (flow_id, position, code, name_ar, name_en, actor, route, asks_route, hours) VALUES
      (v, 1, 'approve', 'موافقة مهندس القسم', 'Department engineer approves', 'department_engineer', NULL, false, 24),
      (v, 2, 'decide', 'ورشة التصنيع تحدد: جوه ولا بره', 'Workshop decides: inside or outside', 'making_workshop', NULL, true, 24),
      (v, 3, 'make', 'التصنيع في الورشة', 'Made in the workshop', 'making_workshop', 'inside', false, 72),
      (v, 4, 'order', 'طلب خارجي من المورد', 'Ordered from a supplier', 'making_workshop', 'outside', false, 48),
      (v, 5, 'arrive', 'وصول القطعة وفحصها', 'Received and inspected', 'making_workshop', 'outside', false, 240),
      (v, 6, 'receive', 'فني الورشة استلم وجرّب', 'Requester received and tried it', 'requester', NULL, false, 24);
  END IF;

  FOR k IN SELECT * FROM (VALUES ('FL', 'فورك ليفت', 'Forklift', 'truck', 'forklift', 20), ('AC', 'تكييف', 'Air conditioning', 'snowflake', 'ac', 30)) x(code, ar, en, icon, kind, sort) LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM public.request_flows WHERE code = k.code);
    INSERT INTO public.request_flows (code, name_ar, name_en, icon, status, target, sort, fields)
    VALUES (k.code, k.ar, k.en, k.icon, 'soon', 'unit', k.sort, '[{"key":"place","ar":"المكان","en":"Place","type":"text","step":""}]') RETURNING id INTO v;
    INSERT INTO public.request_flow_steps (flow_id, position, code, name_ar, name_en, actor, roles) VALUES
      (v, 1, 'accept', 'الصيانة استلمت الطلب', 'Maintenance accepted', 'roles', '{MAINTENANCE_SUPERVISOR,MAINTENANCE_ENGINEER}'),
      (v, 2, 'fix', 'اتصلح', 'Fixed', 'roles', '{MAINTENANCE_SUPERVISOR,MAINTENANCE_ENGINEER,MAINTENANCE_TECH}'),
      (v, 3, 'confirm', 'صاحب الطلب أكد', 'Requester confirmed', 'requester', '{}');
    INSERT INTO public.request_units (id, flow_id, code, name, location, is_active)
    SELECT u.id, v, u.code, u.name, u.location, u.is_active FROM public.facility_units u WHERE u.kind = k.kind ON CONFLICT DO NOTHING;
  END LOOP;
END $$;

NOTIFY pgrst, 'reload schema';
