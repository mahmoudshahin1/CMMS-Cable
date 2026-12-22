DROP FUNCTION IF EXISTS public.rpc_set_facility_request_status(uuid, text, text);
DROP FUNCTION IF EXISTS public.rpc_create_facility_request(uuid, text, uuid, text, text, boolean);
DROP TABLE IF EXISTS public.facility_requests;
DROP TABLE IF EXISTS public.facility_units;
