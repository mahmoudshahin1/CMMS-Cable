// Sends the waiting notifications to phones.
// Called by the database (private.wake_push) with a key only the two know.
import { accessToken, type Item, sendAll, type ServiceAccount } from './fcm.ts'

const URL_ = (Deno.env.get('SUPABASE_URL') ?? '').replace(/\/$/, '')
const KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''

async function rpc(name: string, body: unknown) {
  const res = await fetch(`${URL_}/rest/v1/rpc/${name}`, { method: 'POST', headers: { apikey: KEY, Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' }, body: JSON.stringify(body) })
  if (!res.ok) throw Object.assign(new Error(`${name} ${res.status}`), { status: res.status })
  const text = await res.text()
  return text ? JSON.parse(text) : null
}

Deno.serve(async (req) => {
  const key = req.headers.get('x-worker-key') ?? ''
  if (req.method !== 'POST' || !key) return new Response('Forbidden', { status: 403 })
  try {
    const test = ((await req.json().catch(() => ({}))) as { test?: boolean }).test === true
    const { items, account } = (await rpc('push_take', { p_key: key, p_test: test })) as { items: Item[]; account: string | null }
    if (!account || (!test && !items.length)) return Response.json({ sent: 0 })
    let done = { sent: [] as string[], dead: [] as string[], error: '' }
    try {
      const parsed = JSON.parse(account) as ServiceAccount
      if (test) await accessToken(parsed)
      else done = await sendAll(parsed, items)
    } catch (e) {
      done.error = e instanceof Error ? e.message : String(e)
    }
    await rpc('push_done', { p_key: key, p_sent: done.sent, p_dead: done.dead, p_error: done.error })
    return Response.json({ sent: done.sent.length })
  } catch (e) {
    const status = (e as { status?: number }).status
    console.error('push', e instanceof Error ? e.message : e)
    return new Response('Failed', { status: status === 401 || status === 403 ? 403 : 500 })
  }
})
