// admin-users Edge Function — admin-only user & account management.
//
// Deliberately has NO npm/jsr imports so it runs on an air-gapped factory LAN
// (the self-hosted edge runtime cannot download modules without internet).
// It talks to GoTrue (auth admin API) and PostgREST through the internal
// gateway using the service-role key, which never leaves the server.
//
// Contract (POST JSON, caller must be an active ADMIN):
//   {action:'list'}                                      -> {users: AdminUser[]}
//   {action:'create', email?, password, full_name, role, department?, specialty?, employee_code?, shift?, phone?, contact_email?} -> {user}
//   {action:'update', user_id, full_name?, role?, department?, specialty?, employee_code?, shift?, phone?, contact_email?}       -> {user}
// A new code is 4 digits; left blank, the next free one is taken. Arabic digits are read as English ones.
//   {action:'set_active', user_id, is_active}            -> {user}
//   {action:'reset_password', user_id, password}         -> {ok:true}
// Errors: {error, code} with code in FORBIDDEN | VALIDATION | EMAIL_EXISTS |
//         SELF_LOCKOUT | NOT_FOUND | INTERNAL.

const SUPABASE_URL = (Deno.env.get('SUPABASE_URL') ?? '').replace(/\/$/, '')
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') ?? ''
// Comma-separated list of browser origins allowed to call this function.
const ALLOWED_ORIGINS = (Deno.env.get('ADMIN_ALLOWED_ORIGIN') ?? '*').split(',').map((o) => o.trim())
const BAN_FOREVER = '876000h' // ~100 years

const CORS_BASE = {
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  Vary: 'Origin',
}
let cors: Record<string, string> = { ...CORS_BASE }

function corsFor(req: Request): Record<string, string> {
  const origin = req.headers.get('Origin') ?? ''
  const allow = ALLOWED_ORIGINS.includes('*') ? '*' : ALLOWED_ORIGINS.includes(origin) ? origin : ALLOWED_ORIGINS[0]
  return { ...CORS_BASE, 'Access-Control-Allow-Origin': allow }
}

type Code = 'FORBIDDEN' | 'VALIDATION' | 'EMAIL_EXISTS' | 'CODE_EXISTS' | 'SELF_LOCKOUT' | 'NOT_FOUND' | 'INTERNAL'

class ApiError extends Error {
  constructor(public code: Code, message: string, public status = 400) {
    super(message)
  }
}

interface Profile {
  id: string
  email: string | null
  full_name: string
  role: string
  department: string | null
  extra_departments?: string[]
  specialty: string | null
  employee_code: string | null
  is_active: boolean
  created_at: string
  shift?: number | null
}

interface Contact {
  user_id: string
  phone: string | null
  contact_email: string | null
}

interface AuthUser {
  id: string
  email?: string
  last_sign_in_at?: string | null
  created_at?: string
}

// People without a mailbox sign in with their code; their account has this address.
const EMPLOYEE_DOMAIN = 'energya.local'
const CODE_RE = /^[0-9]{4}$/
const PHONE_RE = /^\+?[0-9]{8,15}$/
const codeEmail = (code: string) => `${code.toLowerCase()}@${EMPLOYEE_DOMAIN}`
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  })
}

function serviceHeaders(extra: Record<string, string> = {}): Record<string, string> {
  return {
    apikey: SERVICE_KEY,
    Authorization: `Bearer ${SERVICE_KEY}`,
    'Content-Type': 'application/json',
    ...extra,
  }
}

async function call<T>(path: string, init: RequestInit): Promise<{ status: number; data: T }> {
  const res = await fetch(`${SUPABASE_URL}${path}`, init)
  const text = await res.text()
  let data: unknown = null
  try {
    data = text ? JSON.parse(text) : null
  } catch {
    data = { message: text }
  }
  return { status: res.status, data: data as T }
}

/** Maps a PostgREST/Postgres error raised by private.admin_apply_profile. */
function mapDbError(data: { message?: string; code?: string } | null): ApiError {
  const msg = data?.message ?? 'Database error'
  if (msg.startsWith('SELF_LOCKOUT')) return new ApiError('SELF_LOCKOUT', msg, 409)
  if (msg.startsWith('FORBIDDEN')) return new ApiError('FORBIDDEN', msg, 403)
  if (msg.includes('employee_code_taken')) return new ApiError('CODE_EXISTS', msg, 409)
  if (msg.startsWith('VALIDATION')) return new ApiError('VALIDATION', msg, 422)
  return new ApiError('INTERNAL', msg, 500)
}

async function requireAdmin(req: Request): Promise<string> {
  const auth = req.headers.get('Authorization') ?? ''
  if (!auth.startsWith('Bearer ')) throw new ApiError('FORBIDDEN', 'Missing token', 401)
  const me = await call<{ id?: string }>('/auth/v1/user', {
    headers: { apikey: ANON_KEY, Authorization: auth },
  })
  if (me.status !== 200 || !me.data?.id) throw new ApiError('FORBIDDEN', 'Invalid session', 401)
  const prof = await call<Profile[]>(
    `/rest/v1/user_profiles?id=eq.${me.data.id}&select=role,is_active`,
    { headers: serviceHeaders() },
  )
  const row = prof.data?.[0]
  if (!row || !row.is_active || String(row.role).toUpperCase() !== 'ADMIN') {
    throw new ApiError('FORBIDDEN', 'Admin only', 403)
  }
  return me.data.id
}

async function applyProfile(params: Record<string, unknown>): Promise<Profile> {
  const r = await call<Profile & { message?: string }>('/rest/v1/rpc/admin_apply_profile', {
    method: 'POST',
    headers: serviceHeaders(),
    body: JSON.stringify(params),
  })
  if (r.status >= 300) throw mapDbError(r.data)
  return r.data
}

async function getAuthUser(id: string): Promise<AuthUser> {
  const r = await call<AuthUser>(`/auth/v1/admin/users/${id}`, { headers: serviceHeaders() })
  if (r.status === 404) throw new ApiError('NOT_FOUND', 'User not found', 404)
  if (r.status >= 300) throw new ApiError('INTERNAL', 'Auth lookup failed', 500)
  return r.data
}

function toAdminUser(p: Profile, a?: AuthUser, c?: Contact) {
  return {
    id: p.id,
    email: p.email ?? a?.email ?? null,
    full_name: p.full_name,
    role: p.role,
    department: p.department,
    extra_departments: p.extra_departments ?? [],
    specialty: p.specialty,
    employee_code: p.employee_code,
    is_active: p.is_active,
    last_sign_in_at: a?.last_sign_in_at ?? null,
    created_at: p.created_at ?? a?.created_at ?? null,
    shift: p.shift ?? null,
    phone: c?.phone ?? null,
    contact_email: c?.contact_email ?? null,
  }
}

async function adminUser(p: Profile, a?: AuthUser) {
  const r = await call<Contact[]>(`/rest/v1/user_contacts?user_id=eq.${p.id}&select=*`, { headers: serviceHeaders() })
  return toAdminUser(p, a, r.data?.[0])
}

/** Arabic and Persian digits as the English ones the codes and phones are kept in. */
const latinDigits = (value: string) => value.replace(/[\u0660-\u0669\u06f0-\u06f9]/g, (d) => String(d.charCodeAt(0) & 0xf))

/** The shift as the database takes it: null keeps, 0 takes it away. */
function shiftOf(body: Record<string, unknown>): number | null {
  if (!('shift' in body)) return null
  const value = body.shift
  if (value === null || value === '') return 0
  const shift = Number(value)
  if (![1, 2, 3].includes(shift)) throw new ApiError('VALIDATION', 'shift is 1, 2 or 3')
  return shift
}

/** A phone as the database takes it: null keeps, '' takes it away. */
function phoneOf(body: Record<string, unknown>): string | null {
  const value = clearable(body, 'phone')
  if (!value) return value
  const phone = latinDigits(value).replace(/[\s()-]/g, '')
  if (!PHONE_RE.test(phone)) throw new ApiError('VALIDATION', 'phone is 8 to 15 digits')
  return phone
}

/** The report e-mail as the database takes it. */
function contactEmailOf(body: Record<string, unknown>): string | null {
  const value = clearable(body, 'contact_email')
  if (!value) return value
  const email = value.trim().toLowerCase()
  if (!EMAIL_RE.test(email)) throw new ApiError('VALIDATION', 'contact_email is not an e-mail address')
  return email
}

async function nextCode(): Promise<string> {
  const r = await call<string>('/rest/v1/rpc/next_employee_code', { method: 'POST', headers: serviceHeaders(), body: '{}' })
  if (r.status >= 300 || !r.data) throw new ApiError('INTERNAL', 'There is no free employee code', 500)
  return r.data
}

function strArray(v: unknown): string[] | null {
  if (!Array.isArray(v)) return null
  return v.filter((x): x is string => typeof x === 'string')
}

function str(v: unknown): string | null {
  return typeof v === 'string' ? v : null
}

/** Optional field for update: absent -> keep (null), explicit null -> clear (''). */
function clearable(body: Record<string, unknown>, key: string): string | null {
  if (!(key in body)) return null
  if (body[key] === null) return ''
  return str(body[key])
}

function requireUserId(body: Record<string, unknown>): string {
  const id = str(body.user_id)
  if (!id || !UUID_RE.test(id)) throw new ApiError('VALIDATION', 'user_id is required')
  return id
}

function validatePassword(pw: unknown): string {
  if (typeof pw !== 'string' || pw.length < 8 || pw.length > 72) {
    throw new ApiError('VALIDATION', 'Password must be 8-72 characters')
  }
  return pw
}

async function setBan(userId: string, active: boolean) {
  const r = await call(`/auth/v1/admin/users/${userId}`, {
    method: 'PUT',
    headers: serviceHeaders(),
    body: JSON.stringify({ ban_duration: active ? 'none' : BAN_FOREVER }),
  })
  if (r.status >= 300) throw new ApiError('INTERNAL', 'Could not update sign-in status', 500)
}

async function setEmail(userId: string, email: string) {
  const r = await call(`/auth/v1/admin/users/${userId}`, {
    method: 'PUT',
    headers: serviceHeaders(),
    body: JSON.stringify({ email, email_confirm: true }),
  })
  if (r.status >= 300) throw new ApiError('CODE_EXISTS', 'Code already registered', 409)
}

async function currentCode(userId: string): Promise<string> {
  const r = await call<Profile[]>(`/rest/v1/user_profiles?id=eq.${userId}&select=employee_code`, { headers: serviceHeaders() })
  return r.data?.[0]?.employee_code?.trim() ?? ''
}

async function handle(actor: string, body: Record<string, unknown>): Promise<Response> {
  switch (body.action) {
    case 'list': {
      const [profiles, users, contacts] = await Promise.all([
        call<Profile[]>('/rest/v1/user_profiles?select=*&order=full_name', { headers: serviceHeaders() }),
        call<{ users: AuthUser[] }>('/auth/v1/admin/users?page=1&per_page=1000', { headers: serviceHeaders() }),
        call<Contact[]>('/rest/v1/user_contacts?select=*', { headers: serviceHeaders() }),
      ])
      if (profiles.status >= 300 || users.status >= 300 || contacts.status >= 300) throw new ApiError('INTERNAL', 'List failed', 500)
      const byId = new Map((users.data?.users ?? []).map((u) => [u.id, u]))
      const contactOf = new Map((contacts.data ?? []).map((c) => [c.user_id, c]))
      return json({ users: (profiles.data ?? []).map((p) => toAdminUser(p, byId.get(p.id), contactOf.get(p.id))) })
    }

    case 'create': {
      let code = latinDigits(str(body.employee_code)?.trim() ?? '')
      if (code && !CODE_RE.test(code)) throw new ApiError('VALIDATION', 'employee_code is 4 digits')
      const typedEmail = str(body.email)?.trim().toLowerCase() ?? ''
      if (typedEmail && !EMAIL_RE.test(typedEmail)) throw new ApiError('VALIDATION', 'email is not an e-mail address')
      const password = validatePassword(body.password)
      const fullName = str(body.full_name)?.trim() ?? ''
      if (!fullName) throw new ApiError('VALIDATION', 'full_name is required')
      if (!str(body.role)) throw new ApiError('VALIDATION', 'role is required')
      const shift = shiftOf(body)
      const phone = phoneOf(body)
      const contactEmail = contactEmailOf(body)
      if (!code) code = await nextCode()
      const email = typedEmail || codeEmail(code)

      const created = await call<AuthUser & { msg?: string; message?: string; error_code?: string }>(
        '/auth/v1/admin/users',
        {
          method: 'POST',
          headers: serviceHeaders(),
          body: JSON.stringify({
            email,
            password,
            email_confirm: true,
            user_metadata: { full_name: fullName },
          }),
        },
      )
      if (created.status === 422 || created.data?.error_code === 'email_exists') {
        if (email === codeEmail(code)) throw new ApiError('CODE_EXISTS', 'Code already registered', 409)
        throw new ApiError('EMAIL_EXISTS', 'Email already registered', 409)
      }
      if (created.status >= 300 || !created.data?.id) {
        throw new ApiError('INTERNAL', created.data?.msg ?? created.data?.message ?? 'Create failed', 500)
      }
      try {
        const profile = await applyProfile({
          p_actor_id: actor,
          p_user_id: created.data.id,
          p_email: email,
          p_full_name: fullName,
          p_role: body.role,
          p_department: str(body.department),
          p_extra_departments: strArray(body.extra_departments),
          p_specialty: str(body.specialty),
          p_employee_code: code,
          p_is_active: true,
          p_action: 'user.create',
          p_shift: shift,
          p_phone: phone,
          p_contact_email: contactEmail,
        })
        return json({ user: await adminUser(profile, created.data) }, 201)
      } catch (e) {
        // Roll back the auth account so we never leave a user without a profile.
        await call(`/auth/v1/admin/users/${created.data.id}`, { method: 'DELETE', headers: serviceHeaders() })
        throw e
      }
    }

    case 'update': {
      const userId = requireUserId(body)
      const authUser = await getAuthUser(userId)
      const code = latinDigits(str(body.employee_code)?.trim() ?? '')
      const before = await currentCode(userId)
      // An old short code may stay as it is; a new one is 4 digits.
      if (code && code !== before && !CODE_RE.test(code)) throw new ApiError('VALIDATION', 'employee_code is 4 digits')
      // An account that was made from its code follows the code when it changes.
      const oldEmail = authUser.email ?? null
      const follows = Boolean(code) && Boolean(before) && oldEmail === codeEmail(before) && oldEmail !== codeEmail(code)
      if (follows) await setEmail(userId, codeEmail(code))
      const profile = await applyProfile({
        p_actor_id: actor,
        p_user_id: userId,
        p_email: follows ? codeEmail(code) : oldEmail,
        p_full_name: str(body.full_name),
        p_role: str(body.role),
        p_department: clearable(body, 'department'),
        p_extra_departments: 'extra_departments' in body ? (strArray(body.extra_departments) ?? []) : null,
        p_specialty: clearable(body, 'specialty'),
        p_employee_code: 'employee_code' in body ? code : null,
        p_is_active: null,
        p_action: 'user.update',
        p_shift: shiftOf(body),
        p_phone: phoneOf(body),
        p_contact_email: contactEmailOf(body),
      }).catch(async (e) => {
        if (follows) await setEmail(userId, oldEmail!)
        throw e
      })
      return json({ user: await adminUser(profile, authUser) })
    }

    case 'set_active': {
      const userId = requireUserId(body)
      if (typeof body.is_active !== 'boolean') throw new ApiError('VALIDATION', 'is_active must be boolean')
      const authUser = await getAuthUser(userId)
      // Profile first: it enforces the self-lockout / last-admin rules.
      const profile = await applyProfile({
        p_actor_id: actor,
        p_user_id: userId,
        p_email: authUser.email ?? null,
        p_full_name: null,
        p_role: null,
        p_department: null,
        p_specialty: null,
        p_employee_code: null,
        p_is_active: body.is_active,
        p_action: body.is_active ? 'user.activate' : 'user.deactivate',
      })
      await setBan(userId, body.is_active)
      return json({ user: await adminUser(profile, authUser) })
    }

    case 'reset_password': {
      const userId = requireUserId(body)
      const password = validatePassword(body.password)
      await getAuthUser(userId)
      const r = await call(`/auth/v1/admin/users/${userId}`, {
        method: 'PUT',
        headers: serviceHeaders(),
        body: JSON.stringify({ password }),
      })
      if (r.status >= 300) throw new ApiError('INTERNAL', 'Password reset failed', 500)
      await call('/rest/v1/rpc/admin_log', {
        method: 'POST',
        headers: serviceHeaders(),
        body: JSON.stringify({ p_actor_id: actor, p_action: 'user.reset_password', p_target: userId, p_details: {} }),
      })
      return json({ ok: true })
    }

    default:
      throw new ApiError('VALIDATION', 'Unknown action')
  }
}

Deno.serve(async (req) => {
  cors = corsFor(req)
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return json({ error: 'Method not allowed', code: 'VALIDATION' }, 405)
  if (!SUPABASE_URL || !SERVICE_KEY) {
    return json({ error: 'Function is not configured', code: 'INTERNAL' }, 500)
  }
  try {
    const actor = await requireAdmin(req)
    const body = (await req.json().catch(() => ({}))) as Record<string, unknown>
    return await handle(actor, body)
  } catch (e) {
    if (e instanceof ApiError) return json({ error: e.message, code: e.code }, e.status)
    console.error('admin-users failure', e instanceof Error ? e.message : e)
    return json({ error: 'Internal error', code: 'INTERNAL' }, 500)
  }
})
