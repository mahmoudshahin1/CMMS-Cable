import { computed, ref } from 'vue'
import { defineStore } from 'pinia'
import type { User } from '@supabase/supabase-js'
import { useConfigStore } from './config'
import { useLocaleStore } from './locale'
import { supabase } from '../api/supabase'
import { markActivity } from '../lib/idle'
import { loginErrorText, readLock, type LoginLock } from '../lib/loginError'
import { minutesLeft, wrongPassword } from '../lib/deviceGuard'
import { signInWithCode } from '../api/codeLogin'
import { latinDigits } from '../lib/loginId'
import { WEB_ACCESS_ROLES, WEB_ROLE_LABELS, WEB_ROLE_LABELS_EN } from '../lib/roles'

export const useAuthStore = defineStore('auth', () => {
  const user = ref<User | null>(null)
  const fullName = ref('')
  // What the role works like: a role the admin added copies the reach of a built-in one.
  const role = ref('')
  const roleCode = ref('')
  const webAccess = ref(false)
  const roleNameAr = ref('')
  const roleNameEn = ref('')
  // Role names come from factory_roles (name_ar / name_en) and follow the UI language.
  const roleLabel = computed(() => (useLocaleStore().locale === 'ar' ? roleNameAr.value : roleNameEn.value))
  const pick = (en: string, ar: string) => (useLocaleStore().locale === 'ar' ? ar : en)
  const department = ref<string | null>(null)
  const specialty = ref<string | null>(null)
  /** The shift the admin gave this person: 1, 2, 3, or null for none. */
  const shift = ref<number | null>(null)
  const extraDepartments = ref<string[]>([])
  const delegatedDepartments = ref<string[]>([])
  const mustChangePassword = ref(false)
  const allDepartments = computed(() =>
    Array.from(
      new Set([
        ...(department.value ? [department.value] : []),
        ...extraDepartments.value,
        ...delegatedDepartments.value,
      ]),
    ),
  )
  const loading = ref(false)
  const error = ref('')
  /** Set when the last sign-in was refused because the account is locked. */
  const lock = ref<LoginLock | null>(null)
  const isAuthenticated = computed(() => Boolean(user.value))
  const isAdmin = computed(() => role.value.toUpperCase() === 'ADMIN')
  let initPromise: Promise<void> | null = null
  let authSubscription: { unsubscribe: () => void } | null = null
  let profileRequest = 0

  function clearProfile() {
    fullName.value = ''
    role.value = ''
    roleCode.value = ''
    useConfigStore().clear()
    webAccess.value = false
    roleNameAr.value = ''
    roleNameEn.value = ''
    department.value = null
    specialty.value = null
    shift.value = null
    extraDepartments.value = []
    delegatedDepartments.value = []
    mustChangePassword.value = false
  }

  // Auth events (INITIAL_SESSION, TOKEN_REFRESHED, ...) re-run this for the
  // SAME user. Keep the current profile while re-fetching so the router guard
  // never sees a transient webAccess=false (which bounced admins opening
  // /admin/users directly to /no-access). Values are only cleared when the
  // user actually changes or signs out, and are assigned together at the end.
  async function loadProfile(nextUser: User | null) {
    const request = ++profileRequest
    const sameUser = Boolean(nextUser && user.value?.id === nextUser.id && role.value)
    user.value = nextUser
    if (!sameUser) clearProfile()
    if (!nextUser || !supabase) return

    const { data, error: profileError } = await supabase
      .from('user_profiles')
      .select('full_name, role, department, specialty, extra_departments, must_change_password, shift')
      .eq('id', nextUser.id)
      .maybeSingle()
    if (request !== profileRequest) return

    const nextRole = data?.role ?? ''
    if (profileError && sameUser) return // a dropped connection is not a lost account
    if (profileError || !nextRole) {
      clearProfile()
      fullName.value = data?.full_name ?? nextUser.email ?? ''
      return
    }

    const nowIso = new Date().toISOString()
    const [{ data: factoryRole, error: factoryRoleError }, { data: delRows }] = await Promise.all([
      supabase
        .from('factory_roles')
        .select('web_access, name_ar, name_en, acts_as')
        .eq('code', nextRole.toUpperCase())
        .maybeSingle(),
      supabase
        .from('department_delegations')
        .select('department')
        .eq('delegate_user_id', nextUser.id)
        .is('revoked_at', null)
        .lte('starts_at', nowIso)
        .gt('ends_at', nowIso),
      useConfigStore().load(nextUser.id),
    ])
    if (request !== profileRequest) return

    const normalizedRole = nextRole.toUpperCase()
    const explicitlyAllowed = (WEB_ACCESS_ROLES as readonly string[]).includes(normalizedRole)
    fullName.value = data?.full_name ?? nextUser.email ?? ''
    roleCode.value = normalizedRole
    role.value = factoryRole?.acts_as ?? nextRole
    department.value = data?.department ?? null
    specialty.value = data?.specialty ?? null
    shift.value = data?.shift ?? null
    extraDepartments.value = Array.isArray(data?.extra_departments) ? data.extra_departments : []
    delegatedDepartments.value = (delRows ?? []).map((r: { department: string }) => r.department)
    mustChangePassword.value = Boolean(data?.must_change_password)
    roleNameAr.value = factoryRole?.name_ar || WEB_ROLE_LABELS[normalizedRole] || nextRole
    roleNameEn.value = factoryRole?.name_en || WEB_ROLE_LABELS_EN[normalizedRole] || nextRole
    // The admin's switch decides; the built-in list is only for a role table that cannot be read.
    webAccess.value = factoryRole ? factoryRole.web_access === true : explicitlyAllowed && Boolean(factoryRoleError)
  }

  function isCoverDept(dept: string | null | undefined): boolean {
    if (!dept) return false
    const native = new Set([...(department.value ? [department.value] : []), ...extraDepartments.value])
    return !native.has(dept) && delegatedDepartments.value.includes(dept)
  }

  async function initialize() {
    if (initPromise) return initPromise

    initPromise = (async () => {
      if (!supabase) {
        await loadProfile(null)
        return
      }

      const { data, error: sessionError } = await supabase.auth.getSession()
      if (sessionError) throw sessionError
      await loadProfile(data.session?.user ?? null)

      if (!authSubscription) {
        const { data: authState } = supabase.auth.onAuthStateChange((_event, session) => {
          void loadProfile(session?.user ?? null)
        })
        authSubscription = authState.subscription
      }
    })().catch((cause: unknown) => {
      initPromise = null
      error.value = cause instanceof Error ? cause.message : pick('Could not verify your session.', 'تعذر التحقق من جلسة الدخول.')
      void loadProfile(null)
    })

    return initPromise
  }

  async function signIn(email: string, password: string) {
    if (!supabase) throw new Error(pick('Supabase is not configured.', 'إعداد Supabase غير مكتمل.'))
    loading.value = true
    error.value = ''
    lock.value = null
    try {
      const wait = minutesLeft()
      if (wait) throw new Error(`DEVICE_WAIT:${wait}`)
      const id = latinDigits(email).trim()
      const { data, error: authError } = id.includes('@')
        ? await supabase.auth.signInWithPassword({ email: id, password })
        : await signInWithCode(id, password)
      if (authError) throw authError
      markActivity() // a fresh sign-in starts the inactivity clock from now
      await loadProfile(data.user)
    } catch (cause) {
      const said = cause instanceof Error ? cause.message : ''
      if (/invalid login credentials/i.test(said)) wrongPassword()
      lock.value = readLock(said)
      error.value = loginErrorText(cause, useLocaleStore().locale === 'ar')
      throw cause
    } finally {
      loading.value = false
    }
  }

  /** This device only: signing out here must not end the shift on the phone. */
  async function signOut() {
    if (!supabase) return
    await supabase.auth.signOut({ scope: 'local' })
    await loadProfile(null)
  }

  async function completePasswordChange(newPassword: string) {
    if (!supabase) throw new Error(pick('Supabase is not configured.', 'إعداد Supabase غير مكتمل.'))
    const { error: updateErr } = await supabase.auth.updateUser({ password: newPassword })
    if (updateErr) throw updateErr
    const { error: rpcErr } = await supabase.rpc('rpc_clear_must_change_password')
    if (rpcErr) throw rpcErr
    mustChangePassword.value = false
    await loadProfile(user.value)
  }

  return {
    user,
    fullName,
    role,
    roleCode,
    isAdmin,
    webAccess,
    roleLabel,
    department,
    specialty,
    shift,
    extraDepartments,
    delegatedDepartments,
    allDepartments,
    isCoverDept,
    mustChangePassword,
    loading,
    error,
    lock,
    isAuthenticated,
    initialize,
    signIn,
    signOut,
    completePasswordChange,
  }
})
