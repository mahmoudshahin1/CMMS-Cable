#!/usr/bin/env node
/**
 * Seeds the 23 Telecom Factory supervisor accounts from Tablet_Handover_v2.xlsx
 * into Supabase Auth + public.user_profiles + public.user_machine_assignments.
 *
 * Usage:
 *   SUPABASE_URL=http://192.168.5.50:3400 SUPABASE_SERVICE_ROLE_KEY=... node deploy/factory/seed-telecom-users.mjs
 */

const SUPABASE_URL = (process.env.SUPABASE_URL || '').replace(/\/$/, '');
const SERVICE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY || '';

if (!SUPABASE_URL || !SERVICE_KEY) {
  console.error('Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY');
  process.exit(1);
}

const TELECOM_USERS = [
  // 4 General Supervisors (department/area scope: primary dept + extra_departments + all area machines)
  {
    code: '797',
    fullName: 'ابراهيم على حسانين',
    passwordName: 'Ibrahim',
    role: 'PRODUCTION_SUPERVISOR',
    department: 'telecom_bunching',
    extraDepartments: [],
    scopeLevel: 'department',
    machines: ['T-BN01','T-BN02','T-BN03','T-BN04','T-BN05','T-BN06','T-BN07','T-BN08','T-TD01','T-TD02'],
  },
  {
    code: '791',
    fullName: 'محمد احمد ابراهيم ابوالسعود',
    passwordName: 'Mohamed',
    role: 'PRODUCTION_SUPERVISOR',
    department: 'telecom_extrusion',
    extraDepartments: [],
    scopeLevel: 'department',
    machines: ['T-EX11','T-EX12','T-EX13','T-EX14'],
  },
  {
    code: '795',
    fullName: 'عبدالرحمن مسلم محمد',
    passwordName: 'Abdelrahman',
    role: 'PRODUCTION_SUPERVISOR',
    department: 'telecom_twisting',
    extraDepartments: ['telecom_mica', 'telecom_rewinding'],
    scopeLevel: 'department',
    machines: ['T-DT1600','T-DT2000','T-DT2001','T-DT2500','T-STR01','T-PAIR01','T-ST01','T-MICA1','T-MICA2','T-MICA3','T-MICA4','T-RWA01'],
  },
  {
    code: '711',
    fullName: 'احمد عبدالغفور عبدالبارئ',
    passwordName: 'Ahmed',
    role: 'PRODUCTION_SUPERVISOR',
    department: 'telecom_coiling',
    extraDepartments: ['telecom_twisting', 'telecom_rewinding'],
    scopeLevel: 'department',
    machines: ['T-SZ01','T-SKT01','T-WDK01','T-WDK02','T-KBM01','T-YSH01','T-RWC01'],
  },
  // 19 Shift Supervisors (machine-level scope: ONLY their assigned machine)
  { code: '830',  fullName: 'احمد مرسي توفيق',          passwordName: 'Ahmed',    role: 'PRODUCTION_SUPERVISOR', department: 'telecom_bunching',  extraDepartments: [], scopeLevel: 'machine', machines: ['T-BN01'] },
  { code: '93',   fullName: 'ثروت حماده عشماوي',        passwordName: 'Tharwat',  role: 'PRODUCTION_SUPERVISOR', department: 'telecom_bunching',  extraDepartments: [], scopeLevel: 'machine', machines: ['T-BN02'] },
  { code: '687',  fullName: 'محمد اسماعيل محمد',        passwordName: 'Mohamed',  role: 'PRODUCTION_SUPERVISOR', department: 'telecom_bunching',  extraDepartments: [], scopeLevel: 'machine', machines: ['T-BN03'] },
  { code: '851',  fullName: 'امجد محمد محمد السيد',     passwordName: 'Amgad',    role: 'PRODUCTION_SUPERVISOR', department: 'telecom_bunching',  extraDepartments: [], scopeLevel: 'machine', machines: ['T-TD01'] },
  { code: '858',  fullName: 'احمد رأفت البسطويسى',      passwordName: 'Ahmed',    role: 'PRODUCTION_SUPERVISOR', department: 'telecom_bunching',  extraDepartments: [], scopeLevel: 'machine', machines: ['T-TD02'] },
  { code: '1373', fullName: 'محمود محمد محمود جاد',     passwordName: 'Mahmoud',  role: 'PRODUCTION_SUPERVISOR', department: 'telecom_bunching',  extraDepartments: [], scopeLevel: 'machine', machines: ['T-TD02'] },
  { code: '862',  fullName: 'صابر جمال عبدالعزيز',      passwordName: 'Saber',    role: 'PRODUCTION_SUPERVISOR', department: 'telecom_extrusion', extraDepartments: [], scopeLevel: 'machine', machines: ['T-EX11'] },
  { code: '1098', fullName: 'محمد لطفي احمد',           passwordName: 'Mohamed',  role: 'PRODUCTION_SUPERVISOR', department: 'telecom_extrusion', extraDepartments: [], scopeLevel: 'machine', machines: ['T-EX12'] },
  { code: '1323', fullName: 'محمد عبدالظاهر عبدالعزيز', passwordName: 'Mohamed',  role: 'PRODUCTION_SUPERVISOR', department: 'telecom_extrusion', extraDepartments: [], scopeLevel: 'machine', machines: ['T-EX12'] },
  { code: '864',  fullName: 'اشرف عبدالحليم شاهين',     passwordName: 'Ashraf',   role: 'PRODUCTION_SUPERVISOR', department: 'telecom_extrusion', extraDepartments: [], scopeLevel: 'machine', machines: ['T-EX13'] },
  { code: '855',  fullName: 'اسلام احمد شحاته',         passwordName: 'Islam',    role: 'PRODUCTION_SUPERVISOR', department: 'telecom_extrusion', extraDepartments: [], scopeLevel: 'machine', machines: ['T-EX13'] },
  { code: '853',  fullName: 'سامح حسن محمد',            passwordName: 'Sameh',    role: 'PRODUCTION_SUPERVISOR', department: 'telecom_extrusion', extraDepartments: [], scopeLevel: 'machine', machines: ['T-EX14'] },
  { code: '1085', fullName: 'اشرف محمود النادي',        passwordName: 'Ashraf',   role: 'PRODUCTION_SUPERVISOR', department: 'telecom_extrusion', extraDepartments: [], scopeLevel: 'machine', machines: ['T-EX14'] },
  { code: '9388', fullName: 'اسلام زكريا عيد عبدالله',  passwordName: 'Islam',    role: 'PRODUCTION_SUPERVISOR', department: 'telecom_twisting',  extraDepartments: [], scopeLevel: 'machine', machines: ['T-DT1600'] },
  { code: '1365', fullName: 'حسين يوسف محمد جمعه',      passwordName: 'Hussein',  role: 'PRODUCTION_SUPERVISOR', department: 'telecom_twisting',  extraDepartments: [], scopeLevel: 'machine', machines: ['T-DT2000'] },
  { code: '1382', fullName: 'السيد صلاح محمد عبدالله',  passwordName: 'Elsayed',  role: 'PRODUCTION_SUPERVISOR', department: 'telecom_twisting',  extraDepartments: [], scopeLevel: 'machine', machines: ['T-DT2001'] },
  { code: '903',  fullName: 'محمود محمد الغريب',        passwordName: 'Mahmoud',  role: 'PRODUCTION_SUPERVISOR', department: 'telecom_twisting',  extraDepartments: [], scopeLevel: 'machine', machines: ['T-SZ01'] },
  { code: '9370', fullName: 'احمد السيد حامد',          passwordName: 'Ahmed',    role: 'PRODUCTION_SUPERVISOR', department: 'telecom_rewinding', extraDepartments: [], scopeLevel: 'machine', machines: ['T-SKT01'] },
  { code: '9041', fullName: 'ابراهيم هشام فوزي',        passwordName: 'Ibrahim',  role: 'PRODUCTION_SUPERVISOR', department: 'telecom_coiling',   extraDepartments: [], scopeLevel: 'machine', machines: ['T-WDK01'] },
];

async function api(path, opts = {}) {
  const res = await fetch(`${SUPABASE_URL}${path}`, {
    ...opts,
    headers: {
      apikey: SERVICE_KEY,
      Authorization: `Bearer ${SERVICE_KEY}`,
      'Content-Type': 'application/json',
      ...(opts.headers || {}),
    },
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${path} -> ${res.status}: ${text}`);
  return text ? JSON.parse(text) : null;
}

for (const u of TELECOM_USERS) {
  const email = `${u.code}@energya.local`;
  const password = `${u.passwordName}${u.code}`;
  let userId;
  try {
    const created = await api('/auth/v1/admin/users', {
      method: 'POST',
      body: JSON.stringify({
        email,
        password,
        email_confirm: true,
        user_metadata: { full_name: u.fullName, employee_code: u.code },
      }),
    });
    userId = created.id;
  } catch {
    const list = await api(`/auth/v1/admin/users?page=1&per_page=1000`);
    const found = (list.users || []).find((x) => x.email === email);
    if (!found) throw new Error(`Failed to create or locate ${email}`);
    userId = found.id;
  }

  await api('/rest/v1/user_profiles?on_conflict=id', {
    method: 'POST',
    headers: { Prefer: 'resolution=merge-duplicates' },
    body: JSON.stringify({
      id: userId,
      email,
      full_name: u.fullName,
      role: u.role,
      department: u.department,
      extra_departments: u.extraDepartments,
      employee_code: u.code,
      factory_code: 'telecom',
      factory_access: ['telecom'],
      scope_level: u.scopeLevel,
      is_active: true,
      must_change_password: true,
    }),
  });

  await api(`/rest/v1/user_machine_assignments?user_id=eq.${userId}`, { method: 'DELETE' });
  await api('/rest/v1/user_machine_assignments', {
    method: 'POST',
    body: JSON.stringify(
      u.machines.map((mId) => ({ user_id: userId, machine_id: mId, factory_code: 'telecom' })),
    ),
  });
  console.log(`Seeded ${email} (${u.scopeLevel}) -> ${u.machines.join(', ')}`);
}
