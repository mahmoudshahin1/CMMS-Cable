import { supabase } from './supabase'

// Client for the `admin-users` Edge Function. The caller must be ADMIN; the
// function enforces that server-side. Errors come back as non-2xx responses
// with a JSON body of { error, code }.

export type AdminUser = {
  id: string
  email: string
  full_name: string
  role: string
  department: string | null
  extra_departments?: string[]
  specialty: string | null
  employee_code: string | null
  is_active: boolean
  last_sign_in_at: string | null
  created_at: string
  shift?: number | null
  /** Seen by the person and the admin only. */
  phone?: string | null
  contact_email?: string | null
}

export type AdminErrorCode = 'FORBIDDEN' | 'VALIDATION' | 'EMAIL_EXISTS' | 'CODE_EXISTS' | 'SELF_LOCKOUT' | 'NOT_FOUND' | 'INTERNAL' | 'NETWORK'

export class AdminUsersError extends Error {
  constructor(message: string, public code: AdminErrorCode) {
    super(message)
    this.name = 'AdminUsersError'
  }
}

export type CreateUserInput = {
  /** Left out when the person signs in with the code. */
  email?: string
  password: string
  full_name: string
  role: string
  department?: string | null
  extra_departments?: string[]
  specialty?: string | null
  employee_code?: string | null
  shift?: number | null
  phone?: string | null
  contact_email?: string | null
}

export type UpdateUserInput = {
  user_id: string
  full_name?: string
  role?: string
  department?: string | null
  extra_departments?: string[]
  specialty?: string | null
  employee_code?: string | null
  shift?: number | null
  phone?: string | null
  contact_email?: string | null
}

const KNOWN_CODES: AdminErrorCode[] = ['FORBIDDEN', 'VALIDATION', 'EMAIL_EXISTS', 'CODE_EXISTS', 'SELF_LOCKOUT', 'NOT_FOUND', 'INTERNAL']

async function call<T>(body: Record<string, unknown>): Promise<T> {
  if (!supabase) throw new AdminUsersError('Supabase is not configured.', 'INTERNAL')
  const { data, error } = await supabase.functions.invoke('admin-users', { body })
  if (error) {
    // FunctionsHttpError carries the raw Response in `context`.
    const response = (error as { context?: unknown }).context
    if (response instanceof Response) {
      // Not a missing right: this sign-in was ended, usually by signing in on the phone with the same account.
      if (response.status === 401) {
        await supabase.auth.signOut({ scope: 'local' }).catch(() => undefined)
        const back = encodeURIComponent(window.location.pathname)
        window.location.assign(`${import.meta.env.BASE_URL}login?reason=session&redirect=${back}`)
        return new Promise<T>(() => undefined) // the page is leaving
      }
      let payload: { error?: string; code?: string } | null = null
      try { payload = await response.clone().json() } catch { payload = null }
      const code = KNOWN_CODES.includes(payload?.code as AdminErrorCode) ? payload!.code as AdminErrorCode
        : response.status === 401 || response.status === 403 ? 'FORBIDDEN'
        : response.status === 404 ? 'NOT_FOUND'
        : 'INTERNAL'
      throw new AdminUsersError(payload?.error || error.message, code)
    }
    throw new AdminUsersError(error.message, 'NETWORK')
  }
  if (data && typeof data === 'object' && 'code' in data && 'error' in data) {
    const payload = data as { error: string; code: string }
    throw new AdminUsersError(payload.error, KNOWN_CODES.includes(payload.code as AdminErrorCode) ? payload.code as AdminErrorCode : 'INTERNAL')
  }
  return data as T
}

export async function listUsers(): Promise<AdminUser[]> {
  const result = await call<{ users: AdminUser[] }>({ action: 'list' })
  return result?.users ?? []
}

export async function createUser(input: CreateUserInput): Promise<AdminUser> {
  return (await call<{ user: AdminUser }>({ action: 'create', ...input })).user
}

export async function updateUser(input: UpdateUserInput): Promise<AdminUser> {
  return (await call<{ user: AdminUser }>({ action: 'update', ...input })).user
}

export async function setUserActive(userId: string, isActive: boolean): Promise<AdminUser> {
  return (await call<{ user: AdminUser }>({ action: 'set_active', user_id: userId, is_active: isActive })).user
}

export async function resetUserPassword(userId: string, password: string): Promise<void> {
  await call<{ ok: true }>({ action: 'reset_password', user_id: userId, password })
}

export type FactoryRole = { code: string; name_en: string; name_ar: string; web_access: boolean; acts_as?: string | null }
export type FactoryDepartment = { code: string; name_en: string; name_ar: string; factory_code?: string }

export async function fetchRoles(): Promise<FactoryRole[]> {
  if (!supabase) throw new Error('Supabase is not configured.')
  const { data, error } = await supabase.from('factory_roles').select('code, name_en, name_ar, web_access, acts_as').order('code')
  if (error) throw error
  return (data ?? []) as FactoryRole[]
}

export async function fetchDepartments(): Promise<FactoryDepartment[]> {
  if (!supabase) throw new Error('Supabase is not configured.')
  const { data, error } = await supabase.from('factory_departments').select('code, name_en, name_ar, factory_code').order('factory_code').order('code')
  if (error) throw error
  return (data ?? []) as FactoryDepartment[]
}

export async function insertRole(role: FactoryRole): Promise<void> {
  if (!supabase) throw new Error('Supabase is not configured.')
  const { error } = await supabase.from('factory_roles').insert(role)
  if (error) throw error
}

export async function updateRole(code: string, patch: Omit<FactoryRole, 'code' | 'acts_as'>): Promise<void> {
  if (!supabase) throw new Error('Supabase is not configured.')
  // `select` makes an RLS-filtered no-op update visible as zero rows instead of silent success.
  const { data, error } = await supabase.from('factory_roles').update(patch).eq('code', code).select('code')
  if (error) throw error
  if (!data?.length) throw new Error('FORBIDDEN')
}

/** Accounts locked after wrong passwords: user id -> when the lock opens by itself. */
export async function fetchLoginLocks(): Promise<Record<string, string>> {
  const { data, error } = await supabase!.rpc('rpc_admin_login_locks')
  if (error) throw error
  return Object.fromEntries((data as { user_id: string; locked_until: string }[]).map((r) => [r.user_id, r.locked_until]))
}

export async function unlockLogin(userId: string): Promise<void> {
  const { error } = await supabase!.rpc('rpc_admin_unlock_login', { p_user_id: userId })
  if (error) throw error
}
