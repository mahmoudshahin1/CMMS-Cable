// Sending through Google's FCM (HTTP v1). No npm/jsr imports: the server builds nothing.

export type ServiceAccount = { project_id: string; client_email: string; private_key: string; token_uri?: string }
export type Item = { id: string; kind: string; work_order_id: string; title: string; body: string; tokens: string[] }
export type Outcome = { sent: string[]; dead: string[]; error: string }

const GOOGLE_TOKEN = 'https://oauth2.googleapis.com/token'
const SCOPE = 'https://www.googleapis.com/auth/firebase.messaging'
const HEADINGS: Record<string, string> = {
  new_order: 'بلاغ جديد', transferred: 'بلاغ اتحوّل ليكم', done: 'العطل خلص', came_back: 'العطل رجع',
}

const utf8 = new TextEncoder()
const b64url = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
const part = (value: unknown) => b64url(utf8.encode(JSON.stringify(value)))
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms))

export async function signedJwt(account: ServiceAccount, now = Math.floor(Date.now() / 1000)): Promise<string> {
  const pem = account.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0))
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign'])
  const unsigned = `${part({ alg: 'RS256', typ: 'JWT' })}.${part({ iss: account.client_email, scope: SCOPE, aud: GOOGLE_TOKEN, iat: now, exp: now + 3600 })}`
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, utf8.encode(unsigned))
  return `${unsigned}.${b64url(new Uint8Array(signature))}`
}

export type Urls = { token: string; send: (projectId: string) => string }
export const google: Urls = { token: GOOGLE_TOKEN, send: (id) => `https://fcm.googleapis.com/v1/projects/${id}/messages:send` }

export async function accessToken(account: ServiceAccount, urls: Urls = google): Promise<string> {
  const res = await fetch(urls.token, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: await signedJwt(account) }),
  })
  const data = await res.json().catch(() => ({}))
  if (!res.ok || !data.access_token) throw new Error(`Google refused the key (${res.status}): ${data.error_description ?? data.error ?? ''}`)
  return data.access_token
}

export function message(item: Item, token: string) {
  const heading = HEADINGS[item.kind] ?? 'الصيانة'
  return {
    message: {
      token,
      notification: { title: `${heading} · ${item.title}`, body: item.body },
      data: { type: 'work_order_opened', work_order_id: item.work_order_id, kind: item.kind, notification_id: item.id },
      android: { priority: 'HIGH', notification: { channel_id: 'work_order_alerts', sound: 'default' } },
    },
  }
}

// One phone, three tries. 'dead' means Google no longer knows the address.
async function sendOne(url: string, bearer: string, body: unknown, pause: number): Promise<'sent' | 'dead' | string> {
  let why = ''
  for (let attempt = 0; attempt < 3; attempt++) {
    if (attempt) await wait(pause * attempt)
    try {
      const res = await fetch(url, { method: 'POST', headers: { Authorization: `Bearer ${bearer}`, 'Content-Type': 'application/json' }, body: JSON.stringify(body) })
      if (res.ok) { await res.body?.cancel(); return 'sent' }
      const text = await res.text()
      if (res.status === 404 || text.includes('UNREGISTERED') || (res.status === 400 && text.includes('registration token'))) return 'dead'
      why = `${res.status} ${text.slice(0, 300)}`
      if (res.status !== 429 && res.status < 500) break
    } catch (e) {
      why = e instanceof Error ? e.message : String(e)
    }
  }
  return why
}

export async function sendAll(account: ServiceAccount, items: Item[], urls: Urls = google, pause = 700): Promise<Outcome> {
  const out: Outcome = { sent: [], dead: [], error: '' }
  // Nobody signed in to tell: there is nothing to try again.
  const waiting = items.filter((i) => i.tokens.length || !out.sent.push(i.id))
  if (!waiting.length) return out
  const bearer = await accessToken(account, urls)
  const url = urls.send(account.project_id)
  await Promise.all(waiting.map(async (item) => {
    const results = await Promise.all(item.tokens.map((t) => sendOne(url, bearer, message(item, t), pause)))
    results.forEach((r, i) => {
      if (r === 'dead') out.dead.push(item.tokens[i])
      else if (r !== 'sent') out.error = r
    })
    // Done when one phone got it, or none of the addresses is alive.
    if (results.includes('sent') || results.every((r) => r === 'dead')) out.sent.push(item.id)
  }))
  return out
}
