-- The eight bunchers stand in the Telecom plant (T-BN01 .. T-BN08). The same machines were also
-- listed under Stranding in the Power plant as BN01 .. BN08: that second entry goes away.
-- Whatever was recorded on it (reports, stops, requests, parts used) moves to the same machine in Telecom,
-- so nothing is lost. A machine without its Telecom twin is left alone.

DO $$
DECLARE
  v_ids text[] := ARRAY(SELECT m.id FROM public.machines m JOIN public.machines t ON t.id = 'T-' || m.id
                        WHERE m.id ~ '^BN0[1-8]$' AND m.department = 'stranding' AND t.department = 'tel_bunching');
  v_table text;
BEGIN
  IF cardinality(v_ids) = 0 THEN RETURN; END IF;

  -- These are records of the past: only the machine they point at changes, so their guards stay out of it.
  SET LOCAL session_replication_role = replica;
  FOREACH v_table IN ARRAY ARRAY['work_orders', 'downtime_logs', 'machine_process_logs', 'machine_internal_stops', 'requests', 'stock_movements', 'work_order_past_stops'] LOOP
    EXECUTE format('UPDATE public.%I SET machine_id = ''T-'' || machine_id WHERE machine_id = ANY ($1)', v_table) USING v_ids;
  END LOOP;
  -- The parts of the machine, unless Telecom has them on its list already.
  UPDATE public.machine_bom b SET machine_id = 'T-' || b.machine_id
  WHERE b.machine_id = ANY (v_ids)
    AND NOT EXISTS (SELECT 1 FROM public.machine_bom x WHERE x.machine_id = 'T-' || b.machine_id AND x.spare_part_id = b.spare_part_id);
  -- A stop that is still open stays visible.
  UPDATE public.machines t SET status = m.status, updated_at = now()
  FROM public.machines m
  WHERE m.id = ANY (v_ids) AND t.id = 'T-' || m.id AND t.status = 'running' AND m.status IN ('downtimeMaintenance', 'underRepair', 'downtimeProcess');
  -- A preventive plan of Stranding does not follow the machine to another department.
  UPDATE public.pm_templates SET machine_ids = ARRAY(SELECT x FROM unnest(machine_ids) x WHERE x <> ALL (v_ids)), is_active = is_active AND NOT machine_ids <@ v_ids
  WHERE machine_ids && v_ids;
  UPDATE public.report_recipients SET machine_ids = ARRAY(SELECT x FROM unnest(machine_ids) x WHERE x <> ALL (v_ids)) WHERE machine_ids && v_ids;
  SET LOCAL session_replication_role = origin;

  -- What is left (dates of plans, who supervises it) goes with the entry.
  DELETE FROM public.machines WHERE id = ANY (v_ids);
END $$;
