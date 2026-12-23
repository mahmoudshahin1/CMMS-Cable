-- Undoes 20261224000007_bunchers_are_telecom.sql: the eight entries come back under Stranding, empty.
-- What was recorded on them stays with the Telecom machines.
-- Run it in one transaction: psql -1 -f <this file>
INSERT INTO public.machines (id, code, name, department, sub_category)
SELECT 'BN0' || n, 'BN0' || n, CASE WHEN n <= 5 THEN 'Buncher 630 - Line 0' ELSE 'Buncher 800 - Line 0' END || n, 'stranding', CASE WHEN n <= 5 THEN 'Buncher (630)' ELSE 'Buncher (800)' END
FROM generate_series(1, 8) n ON CONFLICT DO NOTHING;
