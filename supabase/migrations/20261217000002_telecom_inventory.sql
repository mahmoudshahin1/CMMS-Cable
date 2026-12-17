-- =============================================================================
-- Telecom Factory inventory, from Tablet_Handover_v2.xlsx (sheet «بيانات استلام التابلت»,
-- SHA-256 7EE4FF8224BC5C4A5D6F810D0604DFE1C06A4E576CB915EA0C1735D4A2310AAE).
--
-- Approved decisions (Telecom-Questions.xlsx, 2026-12-17):
--   * six departments as proposed; codes carry a tel_ prefix (department codes are global).
--   * machine codes carry a T- prefix (EX11 already exists in Power); names are kept
--     exactly as written in the workbook.
-- Insert-only and re-runnable: ON CONFLICT DO NOTHING; no Power row is touched.
-- Supervisor accounts and their machine assignments are created separately by
-- deploy/telecom/provision-telecom-users.ps1 (passwords never live in a migration).
-- =============================================================================

INSERT INTO public.factory_departments (code, name_en, name_ar, factory_code) VALUES
  ('tel_bunching',  'Bunching',             'البنشر',             'telecom'),
  ('tel_extrusion', 'Extrusion',            'البثق',              'telecom'),
  ('tel_twisting',  'Twisting & Stranding', 'الجدل والتضفير',     'telecom'),
  ('tel_mica',      'Mica Taping',          'شريط الميكا',        'telecom'),
  ('tel_rewinding', 'Rewinding',            'إعادة اللف',         'telecom'),
  ('tel_coiling',   'Coiling & Packing',    'اللف والتعبئة',      'telecom')
ON CONFLICT (code) DO NOTHING;

-- id = code, as for every existing machine. factory_code is derived by trigger.
INSERT INTO public.machines (id, code, name, department, status) VALUES
  -- General Supervisor 797 (workbook rows 3-13)
  ('T-BN01',   'T-BN01',   'Buncher 1',       'tel_bunching',  'running'),
  ('T-BN02',   'T-BN02',   'Buncher 2',       'tel_bunching',  'running'),
  ('T-BN03',   'T-BN03',   'Buncher 3',       'tel_bunching',  'running'),
  ('T-BN04',   'T-BN04',   'Buncher 4',       'tel_bunching',  'running'),
  ('T-BN05',   'T-BN05',   'Buncher 5',       'tel_bunching',  'running'),
  ('T-BN06',   'T-BN06',   'Buncher 6',       'tel_bunching',  'running'),
  ('T-BN07',   'T-BN07',   'Buncher 7',       'tel_bunching',  'running'),
  ('T-BN08',   'T-BN08',   'Buncher 8',       'tel_bunching',  'running'),
  ('T-TD01',   'T-TD01',   'Tandem 1',        'tel_bunching',  'running'),
  ('T-TD02',   'T-TD02',   'Tandem 2',        'tel_bunching',  'running'),
  -- General Supervisor 791 (rows 14-20)
  ('T-EX11',   'T-EX11',   'EX11',            'tel_extrusion', 'running'),
  ('T-EX12',   'T-EX12',   'EX12',            'tel_extrusion', 'running'),
  ('T-EX13',   'T-EX13',   'EX13',            'tel_extrusion', 'running'),
  ('T-EX14',   'T-EX14',   'EX14',            'tel_extrusion', 'running'),
  -- General Supervisor 795 (rows 21-32)
  ('T-DT1600', 'T-DT1600', 'DT-1600',         'tel_twisting',  'running'),
  ('T-DT2000', 'T-DT2000', 'DT-2000',         'tel_twisting',  'running'),
  ('T-DT2001', 'T-DT2001', 'DT-2001',         'tel_twisting',  'running'),
  ('T-DT2500', 'T-DT2500', 'DT-2500',         'tel_twisting',  'running'),
  ('T-STR01',  'T-STR01',  'Strander',        'tel_twisting',  'running'),
  ('T-PAIR01', 'T-PAIR01', 'Pairing',         'tel_twisting',  'running'),
  ('T-ST01',   'T-ST01',   'Single Twist',    'tel_twisting',  'running'),
  ('T-MICA1',  'T-MICA1',  'MiCA - tape 1',   'tel_mica',      'running'),
  ('T-MICA2',  'T-MICA2',  'MiCA - tape 2',   'tel_mica',      'running'),
  ('T-MICA3',  'T-MICA3',  'MiCA - tape 3',   'tel_mica',      'running'),
  ('T-MICA4',  'T-MICA4',  'MiCA - tape 4',   'tel_mica',      'running'),
  ('T-RWA01',  'T-RWA01',  'Rewind Assembly', 'tel_rewinding', 'running'),
  -- General Supervisor 711 (rows 33-39)
  ('T-SZ01',   'T-SZ01',   'SZ (Stranding)',  'tel_twisting',  'running'),
  ('T-SKT01',  'T-SKT01',  'Skaltek',         'tel_rewinding', 'running'),
  ('T-WDK01',  'T-WDK01',  'Windak 1',        'tel_coiling',   'running'),
  ('T-WDK02',  'T-WDK02',  'Windak 2',        'tel_coiling',   'running'),
  ('T-KBM01',  'T-KBM01',  'Kabmak',          'tel_coiling',   'running'),
  ('T-YSH01',  'T-YSH01',  'Yasih',           'tel_coiling',   'running'),
  ('T-RWC01',  'T-RWC01',  'Rewind Coiling',  'tel_rewinding', 'running')
ON CONFLICT (id) DO NOTHING;

DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM public.machines WHERE factory_code = 'telecom';
  IF n < 33 THEN RAISE EXCEPTION 'expected at least 33 Telecom machines, found %', n; END IF;
  IF EXISTS (SELECT 1 FROM public.machines WHERE id LIKE 'T-%' AND factory_code <> 'telecom') THEN
    RAISE EXCEPTION 'a T- machine is not linked to the Telecom factory';
  END IF;
END $$;
