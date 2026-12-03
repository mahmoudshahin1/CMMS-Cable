-- ==============================================================================
-- 20261204000008_dashboard_reliability_views.down.sql
-- Reverts 20261204000008_dashboard_reliability_views.sql
-- ==============================================================================

DROP VIEW IF EXISTS public.v_repeat_failures;
DROP VIEW IF EXISTS public.v_reliability_department_90d;
DROP VIEW IF EXISTS public.v_reliability_machine_90d;
DROP VIEW IF EXISTS public.v_dashboard_kpis;
