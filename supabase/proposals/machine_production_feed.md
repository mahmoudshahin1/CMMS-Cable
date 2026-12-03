# Proposal: machine speed / production feed

Status: PROPOSAL ONLY. Nothing in this file has been applied and no migration was added.

## Why

OEE Performance and production output need real machine speed (m/min) and
produced meters. Today:

* `public.machines.current_speed_mpm` and `total_meters_produced` exist, are read
  by the app (`MachineRemoteMapper`) and shown in `v_machine_status_live`, but
  **nothing ever writes them** (authenticated users have no INSERT/UPDATE on
  `machines`, see `20260921000003_security_and_rls.sql`; there is no RPC that
  touches them).
* There is no process-log table. The app's `ProcessLogModel` is stored only in
  the local Hive `process_logs` box; `SupabaseMachineRemoteDataSource.syncProcessLog`
  is a `debugPrint` stub.
* Design (rated) speed does not exist in the DB at all; the app guesses it from
  `sub_category` (`OeeCalculator.designSpeedFor`).

## What the client already does (no DB needed)

The scanned-machine sheet has an "update speed & output" form (operators and
production supervisors) that stores a `ProcessLogModel` locally through
`MachineCubit.logRunningParameters` -> `MachineRepository.saveProcessLog`
(local log + local machine cache). `OeeCalculator` prefers those logs (fresh
reading <= 24h, else the machine row's own speed) and only falls back to design
speed, and exposes `performanceBasis` (design / mixed / actual) so the UI can
say which one it used.

Limitations until the objects below exist:

* readings live on one device only (not shared, not on the web dashboards);
* a server refresh of `machines` overwrites the locally bumped
  `current_speed_mpm` / `total_meters_produced` (the OEE calculator is immune
  because it reads the separate local log box, the machine card is not).

## Proposed SQL (new migration, e.g. `2026xxxx_machine_production_feed.sql`)

```sql
-- 1. Optional rated speed so OEE stops guessing from sub_category.
ALTER TABLE public.machines
  ADD COLUMN IF NOT EXISTS design_speed_mpm NUMERIC;

-- 2. Immutable-ish reading log (one row per operator entry).
CREATE TABLE IF NOT EXISTS public.machine_process_logs (
  id UUID PRIMARY KEY,                       -- client generated, idempotency key
  machine_id TEXT NOT NULL REFERENCES public.machines(id),
  operator_id UUID NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id),
  recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),   -- server clock authority
  speed_mpm NUMERIC NOT NULL CHECK (speed_mpm >= 0 AND speed_mpm <= 5000),
  meter_count NUMERIC NOT NULL DEFAULT 0 CHECK (meter_count >= 0), -- meters since previous reading
  temperature_celsius NUMERIC,
  notes TEXT,
  production_date DATE NOT NULL DEFAULT CURRENT_DATE
);

CREATE INDEX IF NOT EXISTS idx_machine_process_logs_machine_time
  ON public.machine_process_logs (machine_id, recorded_at DESC);

ALTER TABLE public.machine_process_logs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.machine_process_logs FROM anon, authenticated;
GRANT SELECT ON public.machine_process_logs TO authenticated;   -- writes only via RPC

-- Same visibility as public.machines (machines_select).
DROP POLICY IF EXISTS mpl_select ON public.machine_process_logs;
CREATE POLICY mpl_select ON public.machine_process_logs FOR SELECT TO authenticated USING (
  private.current_app_role() IN ('ADMIN', 'admin', 'PLANT_MANAGER', 'plant_manager',
                                 'SUPERVISOR', 'supervisor', 'MAINTENANCE_SUPERVISOR', 'maintenance_supervisor',
                                 'PRODUCTION_SUPERVISOR', 'production_supervisor')
  OR (private.current_app_role() = 'OPERATOR'
      AND private.machine_department(machine_id) = private.current_app_department())
);

-- 3. Write RPC: records the reading and refreshes the machine row.
CREATE OR REPLACE FUNCTION public.rpc_record_machine_process_log(
  p_id UUID,
  p_machine_id TEXT,
  p_speed_mpm NUMERIC,
  p_meter_count NUMERIC DEFAULT 0,
  p_temperature_celsius NUMERIC DEFAULT NULL,
  p_notes TEXT DEFAULT NULL
) RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id UUID := auth.uid();
  v_role TEXT;
  v_result JSONB;
BEGIN
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'UNAUTHORIZED: Authentication required' USING errcode = '42501';
  END IF;

  v_role := lower(coalesce(private.current_app_role(), ''));

  -- Mirrors the app: operators (own department only) and production supervisors.
  IF v_role = 'operator' THEN
    IF private.machine_department(p_machine_id) IS DISTINCT FROM private.current_app_department() THEN
      RAISE EXCEPTION 'FORBIDDEN: machine belongs to another department' USING errcode = '42501';
    END IF;
  ELSIF v_role NOT IN ('production_supervisor', 'admin', 'plant_manager') THEN
    RAISE EXCEPTION 'FORBIDDEN: role % may not record process logs', v_role USING errcode = '42501';
  END IF;

  -- Idempotent: a replayed outbox command is a no-op that returns the stored row.
  INSERT INTO public.machine_process_logs
    (id, machine_id, operator_id, speed_mpm, meter_count, temperature_celsius, notes)
  VALUES
    (p_id, p_machine_id, v_caller_id, p_speed_mpm, p_meter_count, p_temperature_celsius, p_notes)
  ON CONFLICT (id) DO NOTHING;

  IF FOUND THEN
    UPDATE public.machines
       SET current_speed_mpm = p_speed_mpm,
           total_meters_produced = total_meters_produced + p_meter_count,
           updated_at = NOW()          -- also fires machines_touch / delta sync
     WHERE id = p_machine_id;
  END IF;

  SELECT to_jsonb(l) INTO v_result FROM public.machine_process_logs l WHERE l.id = p_id;
  RETURN v_result;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_record_machine_process_log FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.rpc_record_machine_process_log TO authenticated;

-- 4. Realtime so other devices see new readings.
ALTER TABLE public.machine_process_logs REPLICA IDENTITY FULL;
-- ALTER PUBLICATION supabase_realtime ADD TABLE public.machine_process_logs;  (guard like 20260921000006)
```

Notes:

* The `FOUND` guard makes the RPC idempotent without double counting meters.
* If `machines` has audit triggers from `20260921000005_audit_and_machine_rules.sql`
  that reject direct status changes, this RPC only touches speed / meters, so it
  is not affected; re-check that file when applying.
* Add `rpc_record_machine_process_log` to the grant re-assertion list used in
  `20261108000001_harden_write_rpc_grants_and_auth_order.sql` style migrations.

## Client work after the migration (not done yet, outside the redesign scope)

1. `core/sync/outbox/outbox_sync_engine.dart` `_dispatchCommand` routes only
   `*_work_order` / `*_part` / `test_run` / `downtime` command types; add a
   branch for `record_machine_process_log` (otherwise it throws
   `Unknown commandType` and dead-letters). That is why the client does **not**
   enqueue this command today.
2. New `MachineOutboxFactory.recordProcessLog(ProcessLogModel)` ->
   `OutboxCommand(commandType: 'record_machine_process_log', aggregateId: machineId, payload: {...})`
   and call it from `HiveMachineRepository.saveProcessLog`
   (`_syncEngine?.enqueueAndTrigger(...)`, same as `HiveDowntimeRepository`).
3. `SupabaseMachineRemoteDataSource`: implement the RPC call (replace the
   `syncProcessLog` stub) and a `fetchProcessLogs(since)` for delta sync.
4. `MachineRemoteMapper`: map `design_speed_mpm` and let `OeeCalculator` use it
   instead of the sub-category heuristic.
5. The form in `production_update_sheet.dart` needs no change (its TODO marks
   the spot).
