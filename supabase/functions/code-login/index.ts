// Signs a person in with the employee code and the password.
//
//   POST {code, password} -> 200 {access_token, refresh_token}
//                         -> 400/401 the sign-in service's own answer (wrong password, locked account ...)
//
// A stranger learns nothing here: an unknown code and a wrong password get the same answer,
// and the e-mail behind a code is never sent back. The lock after wrong passwords works as usual,
// because the password is checked by the sign-in service itself.

const SUPABASE_URL = (Deno.env.get('SUPABASE_URL') ?? '').replace(/\/$/, '')
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') ?? ''
const EMPLOYEE_DOMAIN = 'energya.local' // the same in web/src/lib/loginId.ts, admin-users and the phone app
const CODE = /^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/

const cors = {
  // Holding a password is what this asks for; the page it comes from adds nothing.
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } })
const WRONG = { code: 400, error_code: 'invalid_credentials', msg: 'Invalid login credentials' }

/** Arabic and Persian digits as the English ones the codes are kept in. */
const latinDigits = (value: string) => value.replace(/[\u0660-\u0669\u06f0-\u06f9]/g, (d) => String(d.charCodeAt(0) & 0xf))

async function withCode(code: string): Promise<{ email: string | null }[]> {
  const pattern = code.replace(/[\\%_]/g, (c) => `\\${c}`)
  const r = await fetch(
    `${SUPABASE_URL}/rest/v1/user_profiles?employee_code=ilike.${encodeURIComponent(pattern)}&is_active=eq.true&select=email&limit=2`,
    { headers: { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}` } },
  )
  return r.ok ? ((await r.json()) as { email: string | null }[]) : []
}

/** The address of the one person with this code. Two people with one code (old data) get none. */
async function emailOf(code: string): Promise<string> {
  let rows = await withCode(code)
  // The zeros in front of a code may be left out: "57" is "0057".
  if (rows.length === 0 && /^[0-9]{1,3}$/.test(code)) rows = await withCode(code.padStart(4, '0'))
  if (rows.length === 1 && rows[0].email) return rows[0].email
  return `${code.toLowerCase()}@${EMPLOYEE_DOMAIN}`
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return json({ msg: 'Method not allowed' }, 405)
  try {
    const body = (await req.json().catch(() => ({}))) as { code?: unknown; password?: unknown }
    const code = latinDigits(typeof body.code === 'string' ? body.code.trim() : '')
    if (!CODE.test(code) || typeof body.password !== 'string' || !body.password) return json(WRONG, 400)
    const r = await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
      method: 'POST',
      headers: { apikey: ANON_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: await emailOf(code), password: body.password }),
    })
    const answer = await r.json().catch(() => ({}))
    if (!r.ok) return json(answer, r.status)
    return json({ access_token: answer.access_token, refresh_token: answer.refresh_token })
  } catch (e) {
    console.error('code-login', e)
    return json({ msg: 'Sign-in failed' }, 500)
  }
})
