-- Rollback of 20261217000002_telecom_inventory.sql. Refuses if Telecom machines already have history.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.work_orders WHERE machine_id LIKE 'T-%')
     OR EXISTS (SELECT 1 FROM public.downtime_logs WHERE machine_id LIKE 'T-%')
     OR EXISTS (SELECT 1 FROM public.machine_process_logs WHERE machine_id LIKE 'T-%') THEN
    RAISE EXCEPTION 'Telecom machines already have operational records; refusing to delete them';
  END IF;
END $$;
DELETE FROM public.user_machine_assignments WHERE machine_id LIKE 'T-%';
DELETE FROM public.machines WHERE factory_code = 'telecom';
DELETE FROM public.factory_departments WHERE factory_code = 'telecom';