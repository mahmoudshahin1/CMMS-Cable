// Realtime smoke test (Node 22+, no deps): subscribes to postgres_changes on
// public.machines as a signed-in user, triggers a write through the
// production-feed RPC and expects the UPDATE event within 15 s.
// Usage: node factory/tests/realtime_test.mjs <api-base> <anon-key> <email> <password>
const [api, anon, email, password] = process.argv.slice(2)
const j = (r) => r.json()
const login = await fetch(`${api}/auth/v1/token?grant_type=password`, {
  method: 'POST', headers: { apikey: anon, 'Content-Type': 'application/json' },
  body: JSON.stringify({ email, password }),
}).then(j)
const token = login.access_token
if (!token) { console.error('login failed'); process.exit(1) }
const h = { apikey: anon, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }
const [machine] = await fetch(`${api}/rest/v1/machines?select=id&limit=1`, { headers: h }).then(j)

const ws = new WebSocket(`${api.replace(/^http/, 'ws')}/realtime/v1/websocket?apikey=${anon}&vsn=1.0.0`)
const timer = setTimeout(() => { console.error('FAIL no realtime event within 15s'); process.exit(1) }, 15000)
let ref = 1
const send = (topic, event, payload) => ws.send(JSON.stringify({ topic, event, payload, ref: String(ref++) }))

ws.onopen = () => {
  send('realtime:e2e', 'phx_join', {
    config: { postgres_changes: [{ event: 'UPDATE', schema: 'public', table: 'machines', filter: `id=eq.${machine.id}` }] },
    access_token: token,
  })
  setInterval(() => send('phoenix', 'heartbeat', {}), 10000).unref()
}
ws.onmessage = async (m) => {
  const msg = JSON.parse(m.data)
  if (msg.event === 'system' && msg.payload?.status === 'ok' && msg.payload?.extension === 'postgres_changes') {
    const r = await fetch(`${api}/rest/v1/rpc/rpc_record_machine_process_log`, {
      method: 'POST', headers: h,
      body: JSON.stringify({ p_id: crypto.randomUUID(), p_machine_id: machine.id, p_speed_mpm: 77, p_meter_count: 1 }),
    })
    if (!r.ok) { console.error('FAIL write', r.status, await r.text()); process.exit(1) }
  }
  if (msg.event === 'postgres_changes') {
    const rec = msg.payload?.data?.record
    console.log(`PASS realtime UPDATE received for ${rec?.id} (speed ${rec?.current_speed_mpm})`)
    clearTimeout(timer); ws.close(); process.exit(0)
  }
}
ws.onerror = (e) => { console.error('FAIL websocket', e.message); process.exit(1) }
