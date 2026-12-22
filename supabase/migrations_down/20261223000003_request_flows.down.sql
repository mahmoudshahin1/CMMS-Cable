-- Undoes 20261223000003_request_flows.sql. All requests, their history, workshops and paths are lost. Uploaded photos stay in the
-- request-files bucket: remove them from Storage if they are not wanted.

DROP POLICY IF EXISTS "Request files: admin delete" ON storage.objects;
DROP POLICY IF EXISTS "Request files: read" ON storage.objects;
DROP POLICY IF EXISTS "Request files: upload" ON storage.objects;
DROP TABLE IF EXISTS public.department_engineers CASCADE;
DROP TABLE IF EXISTS public.request_events CASCADE;
DROP TABLE IF EXISTS public.request_files CASCADE;
DROP TABLE IF EXISTS public.request_flow_steps CASCADE;
DROP TABLE IF EXISTS public.request_flows CASCADE;
DROP TABLE IF EXISTS public.request_units CASCADE;
DROP TABLE IF EXISTS public.requests CASCADE;
DROP TABLE IF EXISTS public.workshop_departments CASCADE;
DROP TABLE IF EXISTS public.workshop_members CASCADE;
DROP TABLE IF EXISTS public.workshops CASCADE;

DROP FUNCTION IF EXISTS private.can_see_request(requests);
DROP FUNCTION IF EXISTS private.can_see_request_file(text);
DROP FUNCTION IF EXISTS private.may_do_step(uuid,request_flow_steps,text,uuid,uuid);
DROP FUNCTION IF EXISTS private.may_send_request(uuid,request_flows);
DROP FUNCTION IF EXISTS private.request_answers(jsonb,text,jsonb);
DROP FUNCTION IF EXISTS public.rpc_admin_delete_request(uuid,text);
DROP FUNCTION IF EXISTS public.rpc_admin_save_flow(jsonb);
DROP FUNCTION IF EXISTS public.rpc_my_request_rights();
DROP FUNCTION IF EXISTS public.rpc_request_act(uuid,text,text,uuid,text,uuid,jsonb);
DROP FUNCTION IF EXISTS public.rpc_request_add_file(uuid,text,text);
DROP FUNCTION IF EXISTS public.rpc_request_create(uuid,uuid,text,text,text,text,uuid,uuid,boolean,jsonb);
DROP FUNCTION IF EXISTS public.rpc_requests_waiting_for_me();
