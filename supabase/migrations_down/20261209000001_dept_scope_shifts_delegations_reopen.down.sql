-- Down migration for 20261209000001_dept_scope_shifts_delegations_reopen.sql

DROP FUNCTION IF EXISTS public.rpc_reopen_work_order(UUID, UUID, INT, TEXT, TEXT, TEXT, TIMESTAMPTZ);
DROP FUNCTION IF EXISTS public.rpc_grant_department_delegation(UUID, TEXT, TIMESTAMPTZ, TIMESTAMPTZ, TEXT);
DROP FUNCTION IF EXISTS public.rpc_revoke_department_delegation(UUID);

DROP TRIGGER IF EXISTS trg_wo_events_shift ON public.work_order_events;
DROP FUNCTION IF EXISTS public.set_wo_event_shift();
DROP FUNCTION IF EXISTS private.cairo_shift_at(TIMESTAMPTZ);
DROP FUNCTION IF EXISTS private.is_acting_as_cover(UUID, TEXT);
DROP FUNCTION IF EXISTS private.user_owns_department(UUID, TEXT);

ALTER TABLE public.work_order_events
  DROP COLUMN IF EXISTS is_cover,
  DROP COLUMN IF EXISTS shift;

DROP TABLE IF EXISTS public.department_delegations;

ALTER TABLE public.machines
  DROP CONSTRAINT IF EXISTS fk_machines_department;

ALTER TABLE public.user_profiles
  DROP COLUMN IF EXISTS extra_departments;

NOTIFY pgrst, 'reload schema';
