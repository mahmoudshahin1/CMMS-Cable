-- Rolling this fix back would re-introduce the bug where every attachment
-- upload is denied (split_part(name) resolved to machines.name). The down
-- migration therefore only removes the helper functions after restoring the
-- previous policy text, for completeness. Prefer NOT to run it.
DROP POLICY IF EXISTS "Authenticated users view work order attachments" ON storage.objects;
DROP POLICY IF EXISTS "Authorized staff upload work order attachments" ON storage.objects;
DROP POLICY IF EXISTS "Authorized staff update work order attachments" ON storage.objects;
DROP POLICY IF EXISTS "Supervisors and admins delete work order attachments" ON storage.objects;

CREATE POLICY "Authenticated users view work order attachments"
ON storage.objects FOR SELECT TO authenticated USING (
  bucket_id = 'work-order-attachments'
  AND (
    private.current_app_role() IN ('ADMIN', 'admin', 'PLANT_MANAGER', 'plant_manager', 'SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor')
    OR EXISTS (
      SELECT 1 FROM public.work_orders wo JOIN public.machines m ON m.id = wo.machine_id
      WHERE wo.id::text = split_part(objects.name, '/', 1)
        AND (m.department = private.current_app_department()
             OR wo.assigned_to_technician_id = auth.uid()
             OR wo.reported_by = auth.uid()))));

CREATE POLICY "Supervisors and admins delete work order attachments"
ON storage.objects FOR DELETE TO authenticated USING (
  bucket_id = 'work-order-attachments'
  AND private.current_app_role() IN ('ADMIN', 'admin', 'PLANT_MANAGER', 'plant_manager', 'SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor'));

DROP FUNCTION IF EXISTS private.can_write_wo_attachment(TEXT);
DROP FUNCTION IF EXISTS private.can_read_wo_attachment(TEXT);
DROP FUNCTION IF EXISTS private.attachment_work_order_id(TEXT);
