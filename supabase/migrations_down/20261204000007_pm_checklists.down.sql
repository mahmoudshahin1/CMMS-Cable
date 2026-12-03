-- ==============================================================================
-- 20261204000007_pm_checklists.down.sql
-- Reverts 20261204000007_pm_checklists.sql
-- ==============================================================================

DROP FUNCTION IF EXISTS public.rpc_generate_due_pm();
DROP FUNCTION IF EXISTS public.rpc_record_pm_reading(UUID, UUID, UUID, NUMERIC, BOOLEAN, TEXT);

DO $$ BEGIN ALTER PUBLICATION supabase_realtime DROP TABLE public.pm_readings; EXCEPTION WHEN undefined_object OR undefined_table THEN NULL; END $$;
DO $$ BEGIN ALTER PUBLICATION supabase_realtime DROP TABLE public.pm_template_items; EXCEPTION WHEN undefined_object OR undefined_table THEN NULL; END $$;
DO $$ BEGIN ALTER PUBLICATION supabase_realtime DROP TABLE public.pm_templates; EXCEPTION WHEN undefined_object OR undefined_table THEN NULL; END $$;

DROP TABLE IF EXISTS public.pm_readings;
DROP INDEX IF EXISTS public.idx_work_orders_pm_template;
ALTER TABLE public.work_orders DROP COLUMN IF EXISTS pm_template_id;
DROP TABLE IF EXISTS public.pm_template_items;
DROP TABLE IF EXISTS public.pm_templates;
