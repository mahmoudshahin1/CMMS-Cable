-- Forklift and air-conditioning (facility) requests: independent of production machines.

CREATE TABLE IF NOT EXISTS public.facility_units (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind       text NOT NULL CHECK (kind IN ('forklift','ac')),
  code       text NOT NULL,
  name       text NOT NULL DEFAULT '',
  location   text NOT NULL DEFAULT '',
  is_active  boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (kind, code)
);

CREATE TABLE IF NOT EXISTS public.facility_requests (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  command_id   uuid UNIQUE,
  kind         text NOT NULL CHECK (kind IN ('forklift','ac')),
  unit_id      uuid REFERENCES public.facility_units(id) ON DELETE SET NULL,
  location_text text NOT NULL DEFAULT '',
  description  text NOT NULL DEFAULT '',
  urgent       boolean NOT NULL DEFAULT false,
  status       text NOT NULL DEFAULT 'open' CHECK (status IN ('open','in_progress','done')),
  requested_by uuid REFERENCES auth.users(id) ON DELETE SET NULL DEFAULT auth.uid(),
  handled_by   uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  note         text NOT NULL DEFAULT '',
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  closed_at    timestamptz
);
CREATE INDEX IF NOT EXISTS idx_facility_requests_status ON public.facility_requests (status, created_at DESC);

ALTER TABLE public.facility_units ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.facility_requests ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS block_until_password_changed ON public.facility_units;
CREATE POLICY block_until_password_changed ON public.facility_units AS RESTRICTIVE TO authenticated
  USING (NOT private.must_change_password()) WITH CHECK (NOT private.must_change_password());
DROP POLICY IF EXISTS block_until_password_changed ON public.facility_requests;
CREATE POLICY block_until_password_changed ON public.facility_requests AS RESTRICTIVE TO authenticated
  USING (NOT private.must_change_password()) WITH CHECK (NOT private.must_change_password());

DROP POLICY IF EXISTS facility_units_select ON public.facility_units;
CREATE POLICY facility_units_select ON public.facility_units FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS facility_units_admin_write ON public.facility_units;
CREATE POLICY facility_units_admin_write ON public.facility_units FOR ALL TO authenticated
  USING (private.is_admin()) WITH CHECK (private.is_admin());

-- Everyone sees their own requests; admins, plant managers and maintenance staff see all.
DROP POLICY IF EXISTS facility_requests_select ON public.facility_requests;
CREATE POLICY facility_requests_select ON public.facility_requests FOR SELECT TO authenticated
  USING (
    requested_by = auth.uid()
    OR upper(coalesce(private.current_app_role(), '')) IN
       ('ADMIN','PLANT_MANAGER','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','MAINTENANCE_TECH','TECHNICIAN','SUPERVISOR')
  );

REVOKE ALL ON public.facility_units, public.facility_requests FROM anon, authenticated;
GRANT SELECT ON public.facility_units, public.facility_requests TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.facility_units TO authenticated;  -- gated by RLS: admin only

CREATE OR REPLACE FUNCTION public.rpc_create_facility_request(
  p_command_id uuid, p_kind text, p_unit_id uuid, p_location_text text, p_description text, p_urgent boolean DEFAULT false
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_uid uuid := auth.uid(); v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED' USING errcode = '42501'; END IF;
  IF private.must_change_password() THEN RAISE EXCEPTION 'PASSWORD_CHANGE_REQUIRED' USING errcode = '42501'; END IF;
  IF p_kind NOT IN ('forklift','ac') THEN RAISE EXCEPTION 'VALIDATION: bad kind' USING errcode = '22023'; END IF;
  IF p_unit_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.facility_units WHERE id = p_unit_id AND kind = p_kind) THEN
    RAISE EXCEPTION 'VALIDATION: unit does not match kind' USING errcode = '22023';
  END IF;
  IF p_command_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(p_command_id::text, 0));
    SELECT id INTO v_id FROM public.facility_requests WHERE command_id = p_command_id;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;
  INSERT INTO public.facility_requests (command_id, kind, unit_id, location_text, description, urgent, requested_by)
  VALUES (p_command_id, p_kind, p_unit_id, left(coalesce(p_location_text,''), 200), left(coalesce(p_description,''), 1000), coalesce(p_urgent,false), v_uid)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_set_facility_request_status(p_id uuid, p_status text, p_note text DEFAULT '')
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_uid uuid := auth.uid(); v_role text := upper(coalesce(private.current_app_role(), ''));
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHORIZED' USING errcode = '42501'; END IF;
  IF private.must_change_password() THEN RAISE EXCEPTION 'PASSWORD_CHANGE_REQUIRED' USING errcode = '42501'; END IF;
  IF v_role NOT IN ('ADMIN','PLANT_MANAGER','MAINTENANCE_SUPERVISOR','MAINTENANCE_ENGINEER','MAINTENANCE_TECH','TECHNICIAN','SUPERVISOR') THEN
    RAISE EXCEPTION 'FORBIDDEN' USING errcode = '42501';
  END IF;
  IF p_status NOT IN ('open','in_progress','done') THEN RAISE EXCEPTION 'VALIDATION: bad status' USING errcode = '22023'; END IF;
  UPDATE public.facility_requests
     SET status = p_status, handled_by = v_uid, note = left(coalesce(p_note,''), 1000), updated_at = now(),
         closed_at = CASE WHEN p_status = 'done' THEN now() ELSE NULL END
   WHERE id = p_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND' USING errcode = 'P0002'; END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_create_facility_request(uuid, text, uuid, text, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_set_facility_request_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_create_facility_request(uuid, text, uuid, text, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_set_facility_request_status(uuid, text, text) TO authenticated;
