// How many people can use the system at once, and how fast it answers.
// LOCAL test stack only: it adds thousands of closed sample orders and removes them at the end.
//
//   CMMS_ADMIN_EMAIL=... CMMS_ADMIN_PASSWORD=... node factory/tests/load_test.mjs [users,users,...]
//
// A "user" repeats what the real web and phone apps ask for, then waits 3-7 seconds
// like a person reading the page.
import { execFileSync } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { readFileSync } from 'node:fs'

const env = Object.fromEntries(readFileSync(new URL('../../.env', import.meta.url), 'utf8').split(/\r?\n/)
  .filter((l) => l.includes('=') && !l.startsWith('#')).map((l) => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1).replace(/^"|"$/g, '')]))
const API = 'http://127.0.0.1:8000'
const ORDERS = 5000
const SECONDS = 12
const LEVELS = (process.argv[2] ?? '50,150,300').split(',').map(Number)

const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const sql = (q) => execFileSync('docker', ['exec', '-i', 'supabase-db', 'psql', '-U', 'postgres', '-d', 'postgres', '-qAt', '-v', 'ON_ERROR_STOP=1'], { input: q }).toString().trim()
async function call(method, path, token, body) {
  const res = await fetch(API + path, {
    method, signal: AbortSignal.timeout(20000),
    headers: { apikey: env.ANON_KEY, 'Content-Type': 'application/json', ...(token && { Authorization: `Bearer ${token}` }) },
    body: body && JSON.stringify(body),
  })
  const text = await res.text()
  return { ok: res.ok, status: res.status, size: text.length, json: () => JSON.parse(text) }
}
const login = async (email, password) => (await call('POST', '/auth/v1/token?grant_type=password', null, { email, password })).json().access_token
const at = (list, p) => Math.round(list.toSorted((a, b) => a - b)[Math.min(list.length - 1, Math.floor(list.length * p))] ?? 0)

const ORDER = 'id,code,title,description,machine_id,type,breakdown_type,status,priority,reported_by,assigned_to_technician_id,started_at,acknowledged_at,due_at,version,created_at,updated_at,machine:machines!work_orders_machine_id_fkey(code,name,department)'
const ago = (days) => new Date(Date.now() - days * 864e5).toISOString()
const get = (path) => (u) => call('GET', `/rest/v1/${path}`, u.token)
const pages = {
  'web: dashboard': (u) => Promise.all([get('v_machine_status_live?select=*&order=code'), get(`work_orders?select=${ORDER}&type=eq.breakdown&status=in.(open,assigned,inProgress,pendingParts,completed,verified)&order=created_at.desc&limit=500`), get('v_repeat_failures?select=*')].map((f) => f(u))),
  'web: orders list': get(`work_orders?select=${ORDER}&order=created_at.desc&limit=500`),
  'report (30 days)': (u) => call('POST', '/rest/v1/rpc/rpc_stop_events', u.token, { p_from: ago(30), p_to: ago(0) }),
  'phone: update': (u) => Promise.all([get(`work_orders?select=*,work_order_parts(*),work_order_events(*)&updated_at=gt.${ago(0.01)}&order=updated_at&limit=500`), get(`machines?select=*&updated_at=gt.${ago(0.01)}`), get('user_machine_assignments?select=machine_id')].map((f) => f(u))),
  'new report': (u) => call('POST', '/rest/v1/rpc/rpc_create_work_order', u.token, { p_command_id: randomUUID(), p_wo_id: randomUUID(), p_title: 'LOADTEST', p_description: '', p_machine_id: u.machine, p_type: 'breakdown', p_priority: 'medium', p_failure_categories: ['mechanical'], p_breakdown_type: 'mechanical' }),
}
// Out of 100 actions: mostly phones refreshing, some web pages, a few new reports.
const mix = [['phone: update', 50], ['web: orders list', 17], ['web: dashboard', 17], ['report (30 days)', 12], ['new report', 4]]
const pick = () => { let r = Math.random() * 100; for (const [name, share] of mix) if ((r -= share) < 0) return name; return mix[0][0] }

async function level(users, people) {
  const took = {}; let failed = 0; const errors = {}
  const end = Date.now() + SECONDS * 1000
  await Promise.all(Array.from({ length: users }, async (_, i) => {
    const u = people[i % people.length]
    await sleep(Math.random() * 5000)
    while (Date.now() < end) {
      const name = pick(); const t = performance.now()
      try {
        const bad = [await pages[name](u)].flat().find((r) => !r.ok)
        if (bad) { failed++; errors[bad.status] = (errors[bad.status] ?? 0) + 1 }
      } catch (e) { failed++; errors[e.name] = (errors[e.name] ?? 0) + 1 }
      ;(took[name] ??= []).push(performance.now() - t)
      await sleep(3000 + Math.random() * 4000)
    }
  }))
  const all = Object.values(took).flat()
  console.log(`\n${users} users: ${all.length} actions, half within ${at(all, 0.5)} ms, 95% within ${at(all, 0.95)} ms, slowest ${at(all, 1)} ms, failed ${failed} ${failed ? JSON.stringify(errors) : ''}`)
  for (const [name] of mix) if (took[name]) console.log(`   ${name.padEnd(18)} half ${String(at(took[name], 0.5)).padStart(5)} ms   95% ${String(at(took[name], 0.95)).padStart(5)} ms   (${took[name].length})`)
}

async function live(count, people) {
  const sockets = []; let joined = 0; let refused = 0; const seen = []; let sentAt = 0
  for (let i = 0; i < count; i++) {
    const u = people[i % people.length]
    const ws = new WebSocket(`ws://127.0.0.1:8000/realtime/v1/websocket?apikey=${env.ANON_KEY}&vsn=1.0.0`)
    ws.onopen = () => ws.send(JSON.stringify({ topic: `realtime:load-${i}`, event: 'phx_join', ref: '1', join_ref: '1', payload: { access_token: u.token, config: { broadcast: {}, presence: {}, postgres_changes: [{ event: '*', schema: 'public', table: 'work_orders' }, { event: '*', schema: 'public', table: 'user_machine_assignments' }] } } }))
    ws.onmessage = (m) => {
      const d = JSON.parse(m.data)
      if (d.event === 'system') d.payload.status === 'ok' ? joined++ : refused++
      if (d.event === 'phx_reply' && d.payload.status === 'error') refused++
      if (d.event === 'postgres_changes' && sentAt) seen.push(performance.now() - sentAt)
    }
    ws.onerror = () => refused++
    sockets.push(ws)
    await sleep(15)
  }
  await sleep(6000)
  sentAt = performance.now()
  await pages['new report'](people[0])
  await sleep(4000)
  console.log(`\nlive updates: ${count} devices asked, ${joined} connected, ${refused} refused; a new report reached ${seen.length} devices, half within ${at(seen, 0.5)} ms, 95% within ${at(seen, 0.95)} ms`)
  sockets.forEach((s) => s.close())
}

const cleanup = () => sql(`BEGIN; SET LOCAL session_replication_role = replica;
  CREATE TEMP TABLE w ON COMMIT DROP AS SELECT id FROM public.work_orders WHERE title = 'LOADTEST';
  CREATE TEMP TABLE u ON COMMIT DROP AS SELECT id FROM auth.users WHERE email LIKE 'load-%@test.local';
  ${['work_order_commands', 'work_order_events', 'work_order_specialty_tracks'].map((t) => `DELETE FROM public.${t} WHERE work_order_id IN (SELECT id FROM w);`).join(' ')}
  DELETE FROM public.work_orders WHERE id IN (SELECT id FROM w);
  DELETE FROM public.admin_audit_log WHERE target_user_id IN (SELECT id FROM u);
  DELETE FROM public.user_factory_access WHERE user_id IN (SELECT id FROM u);
  DELETE FROM public.user_profiles WHERE id IN (SELECT id FROM u);
  UPDATE public.machines m SET status = b.status FROM jsonb_each_text('${machinesBefore}'::jsonb) AS b(id, status) WHERE m.id = b.id AND m.status <> b.status;
  COMMIT; DELETE FROM auth.users WHERE email LIKE 'load-%@test.local'; ANALYZE public.work_orders;`)

const admin = await login(process.env.CMMS_ADMIN_EMAIL, process.env.CMMS_ADMIN_PASSWORD)
if (!admin) throw new Error('admin login failed')
const machinesBefore = sql('SELECT jsonb_object_agg(id, status) FROM public.machines')
try {
  const roles = [['PRODUCTION_SUPERVISOR', 'drawing'], ['PRODUCTION_SUPERVISOR', 'stranding'], ['OPERATOR', 'drawing'], ['PRODUCTION_ENGINEER', 'drawing'], ['MAINTENANCE_SUPERVISOR'], ['MAINTENANCE_ENGINEER']]
  const people = []
  for (let i = 0; i < 24; i++) {
    const [role, department] = roles[i % roles.length]
    const p = { email: `load-${randomUUID().slice(0, 8)}@test.local`, password: `Load#${randomUUID().slice(0, 12)}`, machine: sql(`SELECT id FROM public.machines WHERE department = '${department ?? 'drawing'}' ORDER BY code OFFSET ${i % 5} LIMIT 1`) }
    const r = await call('POST', '/functions/v1/admin-users', admin, { action: 'create', email: p.email, password: p.password, full_name: 'Load test', role, department })
    if (r.status !== 201) throw new Error(`user not created: ${r.status}`)
    people.push(p)
  }
  sql(`UPDATE public.user_profiles SET must_change_password = false WHERE email LIKE 'load-%@test.local'`)
  const t0 = performance.now()
  const tokens = await Promise.all(people.map((p) => login(p.email, p.password)))
  console.log(`sign-in: 24 people pressing the button together, all in after ${Math.round(performance.now() - t0)} ms`)
  people.forEach((p, i) => { p.token = tokens[i] })

  sql(`BEGIN; SET LOCAL session_replication_role = replica;
    INSERT INTO public.work_orders (id, code, title, machine_id, type, breakdown_type, status, priority, reported_by, created_at, started_at, completed_at, closed_at, updated_at, downtime_minutes, failure_categories)
    SELECT gen_random_uuid(), 'LOAD-' || n, 'LOADTEST', m.ids[1 + n % array_length(m.ids, 1)], 'breakdown', 'mechanical', 'verifiedClosed', 'medium', u.id, t, t + interval '20 min', t + interval '2 h', t + interval '3 h', t + interval '3 h', 120, '{mechanical}'
    FROM generate_series(1, ${ORDERS}) n, (SELECT array_agg(id) ids FROM public.machines) m, (SELECT id FROM auth.users WHERE email = '${people[0].email}') u, LATERAL (SELECT now() - n * interval '1.7 h' - interval '4 h' AS t) x;
    COMMIT; ANALYZE public.work_orders;`)
  console.log(`${ORDERS} old orders added, about one year of work`)

  for (const users of LEVELS) await level(users, people)
  for (const n of [150, 300]) await live(n, people)
} finally {
  cleanup()
  console.log('\nload-test data removed')
}
