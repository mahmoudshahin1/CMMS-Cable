-- ==============================================================================
-- Fix: v_machine_status_live has no sub_category
--
-- CreateWorkOrderView selects id,code,name,department,status,sub_category from
-- v_machine_status_live; the view never exposed sub_category, so PostgREST
-- answered 400 and the "Open New Fault Report" screen showed
-- "Could not load work orders" for every user.
-- Same view as 20260927000010, with machines.sub_category appended at the end
-- (CREATE OR REPLACE VIEW only allows new columns at the end).
-- ==============================================================================

CREATE OR REPLACE VIEW public.v_machine_status_live
WITH (security_invoker = true) AS
SELECT m.id,
    m.code,
    m.name,
    m.department,
    m.status,
    m.current_speed_mpm,
    m.total_meters_produced,
    active.id AS active_downtime_id,
    active.category AS active_downtime_category,
    active.reason AS active_downtime_reason,
    active.started_at AS active_downtime_started_at,
    EXTRACT(epoch FROM now() - active.started_at) / 60::numeric AS active_downtime_minutes,
    m.sub_category
FROM public.machines m
LEFT JOIN LATERAL (
    SELECT d.id, d.category, d.reason, d.started_at
    FROM public.downtime_logs d
    WHERE d.machine_id = m.id AND d.ended_at IS NULL
    ORDER BY d.started_at DESC, d.id DESC
    LIMIT 1
) active ON true;

NOTIFY pgrst, 'reload schema';
