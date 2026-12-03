-- ==============================================================================
-- 20261203000003_fix_attachment_storage_policies.sql
--
-- BUG FIX: the storage.objects policies for bucket `work-order-attachments`
-- (20260921000008 / 20261107101442) call split_part(name, '/', 1) inside a
-- sub-query that joins public.machines m. `machines` has its own `name`
-- column, so `name` resolved to m.name (the MACHINE name), not the object path.
-- The work-order match therefore never succeeded and every voice-note / photo
-- upload was rejected with "new row violates row-level security policy" —
-- even for admins (since 20261107101442 moved the role check inside EXISTS).
--
-- Fix: move the rules into SECURITY DEFINER helpers that take the object path
-- explicitly, so no column can be captured by a join again.
--   read  : anyone who can view the work order (private.can_view_work_order)
--   write : admin / plant manager / maintenance supervisors, the machine's
--           department, the assigned technician, or the reporter
--   delete: admin / plant manager / maintenance supervisors (unchanged)
-- ==============================================================================

CREATE OR REPLACE FUNCTION private.attachment_work_order_id(p_object_name TEXT)
RETURNS UUID
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_first TEXT := split_part(p_object_name, '/', 1);
BEGIN
  IF v_first ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN v_first::uuid;
  END IF;
  RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION private.can_read_wo_attachment(p_object_name TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce(
    private.can_view_work_order(private.attachment_work_order_id(p_object_name)),
    false);
$$;

CREATE OR REPLACE FUNCTION private.can_write_wo_attachment(p_object_name TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.work_orders wo
    JOIN public.machines m ON m.id = wo.machine_id
    WHERE wo.id = private.attachment_work_order_id(p_object_name)
      AND (
        upper(coalesce(private.current_app_role(), '')) IN
          ('ADMIN', 'PLANT_MANAGER', 'SUPERVISOR', 'MAINTENANCE_SUPERVISOR')
        OR m.department = private.current_app_department()
        OR wo.assigned_to_technician_id = auth.uid()
        OR wo.reported_by = auth.uid()
      )
  );
$$;

REVOKE EXECUTE ON FUNCTION private.attachment_work_order_id(TEXT) FROM public, anon;
REVOKE EXECUTE ON FUNCTION private.can_read_wo_attachment(TEXT) FROM public, anon;
REVOKE EXECUTE ON FUNCTION private.can_write_wo_attachment(TEXT) FROM public, anon;
GRANT EXECUTE ON FUNCTION private.attachment_work_order_id(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_read_wo_attachment(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_write_wo_attachment(TEXT) TO authenticated;

DROP POLICY IF EXISTS "Authenticated users view work order attachments" ON storage.objects;
CREATE POLICY "Authenticated users view work order attachments"
ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'work-order-attachments' AND private.can_read_wo_attachment(objects.name));

DROP POLICY IF EXISTS "Authorized staff upload work order attachments" ON storage.objects;
CREATE POLICY "Authorized staff upload work order attachments"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'work-order-attachments' AND private.can_write_wo_attachment(objects.name));

DROP POLICY IF EXISTS "Authorized staff update work order attachments" ON storage.objects;
CREATE POLICY "Authorized staff update work order attachments"
ON storage.objects FOR UPDATE TO authenticated
USING (bucket_id = 'work-order-attachments' AND private.can_write_wo_attachment(objects.name))
WITH CHECK (bucket_id = 'work-order-attachments' AND private.can_write_wo_attachment(objects.name));

DROP POLICY IF EXISTS "Supervisors and admins delete work order attachments" ON storage.objects;
CREATE POLICY "Supervisors and admins delete work order attachments"
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'work-order-attachments'
  AND upper(coalesce(public.current_user_role(), '')) IN
      ('ADMIN', 'PLANT_MANAGER', 'SUPERVISOR', 'MAINTENANCE_SUPERVISOR')
);
