<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import { CircleCheck, CircleSlash, Eye, EyeOff, Info, KeyRound, LockKeyhole, LockKeyholeOpen, Pencil, Plus, RefreshCw, Search, ShieldCheck, TriangleAlert, UserPlus, UsersRound, X } from 'lucide-vue-next'
import { supabase } from '../api/supabase'
import {
  AdminUsersError, createUser, fetchDepartments, fetchLoginLocks, fetchRoles, insertRole, listUsers, resetUserPassword, setUserActive, unlockLogin, updateRole, updateUser,
  type AdminUser, type FactoryDepartment, type FactoryRole,
} from '../api/adminUsers'
import { isDepartmentRequiredRole } from '../lib/roles'
import { specialtyLabel } from '../lib/field'
import { latinDigits } from '../lib/loginId'
import { departmentBoth, fetchDelegations, formatDateTime, grantDepartmentDelegation, revokeDepartmentDelegation, type DepartmentDelegation } from '../lib/workOrders'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'
import { useFactoryStore } from '../stores/factory'
import PeopleImport from '../components/admin/PeopleImport.vue'

const ROLE_CODE = /^[A-Z_]{3,40}$/
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/
const MIN_PASSWORD = 8
const EMPLOYEE_CODE = /^\d{4}$/
// An operator's shift is the one their internal stops start from.
const SHIFT_ROLES = ['PRODUCTION_SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'OPERATOR']

const auth = useAuthStore()
const locale = useLocaleStore()
const factory = useFactoryStore()
const t = (key: string) => locale.t(`admin.${key}`)
const fill = (text: string, values: Record<string, string | number>) => Object.entries(values).reduce((out, [key, value]) => out.replaceAll(`{${key}}`, String(value)), text)

const tab = ref<'users' | 'roles'>('users')
const users = ref<AdminUser[]>([])
const roles = ref<FactoryRole[]>([])
const departments = ref<FactoryDepartment[]>([])
const delegations = ref<DepartmentDelegation[]>([])
const delegationBusy = ref(false)
const delegationError = ref('')
const delUserId = ref('')
const delDepartment = ref('')
const delStartsAt = ref('')
const delEndsAt = ref('')
const locks = ref<Record<string, string>>({})
const loading = ref(true)
const refreshing = ref(false)
const error = ref('')
const notice = ref('')

// ---------- shared helpers ----------
function errorMessage(cause: unknown): string {
  if (cause instanceof AdminUsersError) {
    const friendly = t(`errors.${cause.code}`)
    return cause.code === 'VALIDATION' && cause.message ? `${friendly} (${cause.message})` : friendly
  }
  const err = cause as { code?: string; message?: string } | null
  if (err?.code === '42501' || err?.message === 'FORBIDDEN') return t('errors.FORBIDDEN')
  if (err?.code === '23505') return t('roles.codeExists')
  return err?.message || t('errors.INTERNAL')
}
function flash(message: string) {
  notice.value = message
  window.setTimeout(() => { if (notice.value === message) notice.value = '' }, 4000)
}
const roleName = (code: string | null | undefined) => {
  if (!code) return '—'
  const role = roles.value.find((item) => item.code === code.toUpperCase())
  return role ? (locale.locale === 'ar' ? role.name_ar : role.name_en) || role.code : code
}
const departmentName = (code: string | null | undefined) => {
  if (!code) return '—'
  const department = departments.value.find((item) => item.code === code)
  if (!department) return departmentBoth(code)
  const name = department.name_ar && department.name_ar !== department.name_en ? `${department.name_ar} · ${department.name_en}` : department.name_en || department.code
  // With more than one factory, say which one (a user's department decides their factory).
  const multiFactory = new Set(departments.value.map((d) => d.factory_code ?? 'power')).size > 1
  return multiFactory ? `${name} · ${factory.factoryName(department.factory_code ?? 'power', locale.locale === 'ar' ? 'ar' : 'en')}` : name
}
const worksLike = (code: string) => roles.value.find((r) => r.code === code.toUpperCase())?.acts_as ?? code
const isSelf = (user: AdminUser) => user.id === auth.user?.id

async function loadAll() {
  if (!supabase) { error.value = t('supabaseError'); loading.value = false; return }
  refreshing.value = !loading.value
  const [usersResult, rolesResult, departmentsResult, delegationsResult, locksResult] = await Promise.allSettled([listUsers(), fetchRoles(), fetchDepartments(), fetchDelegations(), fetchLoginLocks()])
  const problems: string[] = []
  if (usersResult.status === 'fulfilled') users.value = usersResult.value; else problems.push(errorMessage(usersResult.reason))
  if (rolesResult.status === 'fulfilled') { roles.value = rolesResult.value; resetDrafts() } else problems.push(errorMessage(rolesResult.reason))
  if (departmentsResult.status === 'fulfilled') departments.value = departmentsResult.value; else problems.push(errorMessage(departmentsResult.reason))
  if (delegationsResult.status === 'fulfilled') delegations.value = delegationsResult.value
  if (locksResult.status === 'fulfilled') locks.value = locksResult.value
  error.value = [...new Set(problems)].join(' · ')
  loading.value = false
  refreshing.value = false
}

// ---------- users table ----------
const search = ref(String(useRoute().query.q ?? ''))
const roleFilter = ref('')
const statusFilter = ref<'' | 'active' | 'inactive' | 'locked'>('')
const departmentFilter = ref('')
const filtering = computed(() => Boolean(search.value.trim() || roleFilter.value || statusFilter.value || departmentFilter.value))
const filteredUsers = computed(() => {
  const query = search.value.trim().toLowerCase()
  return users.value
    .filter((user) => !roleFilter.value || user.role?.toUpperCase() === roleFilter.value)
    .filter((user) => !statusFilter.value || (statusFilter.value === 'locked' ? user.id in locks.value : (statusFilter.value === 'active') === user.is_active))
    .filter((user) => !departmentFilter.value || user.department === departmentFilter.value || (user.extra_departments ?? []).includes(departmentFilter.value))
    .filter((user) => !query || `${user.full_name} ${user.email} ${user.employee_code ?? ''}`.toLowerCase().includes(query))
    .sort((a, b) => Number(b.id in locks.value) - Number(a.id in locks.value) || Number(b.is_active) - Number(a.is_active) || (a.full_name || a.email).localeCompare(b.full_name || b.email))
})
const roleUsage = computed(() => users.value.reduce<Record<string, number>>((acc, user) => {
  const code = user.role?.toUpperCase() ?? ''
  acc[code] = (acc[code] ?? 0) + 1
  return acc
}, {}))
function clearFilters() { search.value = ''; roleFilter.value = ''; statusFilter.value = ''; departmentFilter.value = '' }
function replaceUser(user: AdminUser) {
  const index = users.value.findIndex((item) => item.id === user.id)
  if (index >= 0) users.value.splice(index, 1, user); else users.value.push(user)
}

// ---------- create / edit dialog ----------
type UserForm = { email: string; password: string; confirm: string; full_name: string; role: string; department: string; extra_departments: string[]; specialty: string; employee_code: string; factories: string[]; shift: string; phone: string; contact_email: string }
const blankForm = (): UserForm => ({ email: '', password: '', confirm: '', full_name: '', role: '', department: '', extra_departments: [], specialty: '', employee_code: '', factories: [], shift: '', phone: '', contact_email: '' })
const ar = computed(() => locale.locale === 'ar')
const factories = computed(() => useFactoryStore().factories)
const MAINTENANCE = ['MAINTENANCE_TECH', 'TECHNICIAN', 'MAINTENANCE_SUPERVISOR', 'SUPERVISOR', 'MAINTENANCE_ENGINEER']
const SPECIALTIES = [['mechanical', 'ميكانيكا', 'Mechanical'], ['electrical', 'كهرباء', 'Electrical'], ['both', 'ميكانيكا وكهرباء', 'Mechanical and electrical'], ['welding', 'لحام', 'Welding'], ['machining', 'خراطة وتصنيع', 'Turning and making']] as const
const isAdminRole = computed(() => worksLike(form.value.role) === 'ADMIN')
const userDialog = ref<{ mode: 'create' | 'edit'; user: AdminUser | null } | null>(null)
const form = ref<UserForm>(blankForm())
const dialogError = ref('')
const busy = ref(false)

let granted: string[] = []
function openCreate() { granted = [];  form.value = blankForm(); showPassword.value = false; dialogError.value = ''; userDialog.value = { mode: 'create', user: null } }
function openEdit(user: AdminUser) {
  form.value = { ...blankForm(), email: user.email, full_name: user.full_name ?? '', role: user.role?.toUpperCase() ?? '', department: user.department ?? '', extra_departments: [...(user.extra_departments ?? [])], specialty: user.specialty ?? '', employee_code: user.employee_code ?? '', shift: String(user.shift ?? ''), phone: user.phone ?? '', contact_email: user.contact_email ?? '' }
  dialogError.value = ''
  userDialog.value = { mode: 'edit', user }
  void supabase!.from('user_factory_access').select('factory_code').eq('user_id', user.id).then(({ data }) => { if (userDialog.value?.user?.id === user.id) { granted = (data ?? []).map((r) => r.factory_code as string); form.value.factories = [...granted] } })
}
// One list of departments; the first one is the main one, and all of them count for actions.
const chosenDepts = computed(() => [form.value.department, ...form.value.extra_departments].filter(Boolean))
function setDepts(codes: string[]) { form.value.department = codes[0] ?? ''; form.value.extra_departments = codes.slice(1) }
function toggleDept(code: string) { setDepts(chosenDepts.value.includes(code) ? chosenDepts.value.filter((c) => c !== code) : [...chosenDepts.value, code]) }
const deptGroups = computed(() => {
  const groups = new Map<string, FactoryDepartment[]>()
  for (const d of departments.value) groups.set(d.factory_code ?? 'power', [...(groups.get(d.factory_code ?? 'power') ?? []), d])
  return [...groups].map(([code, list]) => ({ code, name: factory.factoryName(code, ar.value ? 'ar' : 'en'), list }))
})
const shortName = (d: FactoryDepartment) => (d.name_ar && d.name_ar !== d.name_en ? `${d.name_ar} · ${d.name_en}` : d.name_en || d.code)
const repairs = computed(() => MAINTENANCE.includes(worksLike(form.value.role)))
const showPassword = ref(false)
function passwordProblem(password: string, confirm: string) {
  if (password.length < MIN_PASSWORD) return t('passwordMin')
  if (password !== confirm) return t('passwordMismatch')
  return ''
}
const optional = (value: string) => value.trim() || null

const deptRequired = computed(() => isDepartmentRequiredRole(worksLike(form.value.role)))

async function submitUser() {
  if (!userDialog.value || busy.value) return
  const value = form.value
  const creating = userDialog.value.mode === 'create'
  if (!value.full_name.trim() || !value.role) { dialogError.value = t('requiredFields'); return }
  if (isDepartmentRequiredRole(worksLike(value.role)) && !value.department.trim()) { dialogError.value = t('departmentRequired'); return }
  const code = latinDigits(value.employee_code).trim()
  // An old short code may stay; a new one is 4 digits. Left blank, the server picks one.
  if (code && code !== (userDialog.value.user?.employee_code ?? '') && !EMPLOYEE_CODE.test(code)) { dialogError.value = ar.value ? 'الكود 4 أرقام.' : 'The code is 4 digits.'; return }
  if (value.contact_email.trim() && !EMAIL.test(value.contact_email.trim())) { dialogError.value = t('invalidEmail'); return }
  if (creating && value.email.trim() && !EMAIL.test(value.email.trim())) { dialogError.value = t('invalidEmail'); return }
  if (creating) { const problem = passwordProblem(value.password, value.password); if (problem) { dialogError.value = problem; return } }
  busy.value = true; dialogError.value = ''
  try {
    const extras = value.extra_departments.filter((d) => d !== value.department)
    // A user who covers several departments but has no main one: the first becomes the main department.
    const mainDept = value.department.trim() ? value.department : (extras.shift() ?? '')
    const fields = { full_name: value.full_name.trim(), role: value.role, department: optional(mainDept), extra_departments: extras, specialty: optional(value.specialty), employee_code: optional(code), shift: SHIFT_ROLES.includes(value.role) && value.shift ? Number(value.shift) : null, phone: optional(value.phone), contact_email: optional(value.contact_email) }
    const saved = creating
      ? await createUser({ ...(value.email.trim() ? { email: value.email.trim() } : {}), password: value.password, ...fields })
      : await updateUser({ user_id: userDialog.value.user!.id, ...fields })
    replaceUser(saved)
    if (value.factories.slice().sort().join() !== granted.slice().sort().join()) {
      const { error: e } = await supabase!.rpc('rpc_admin_set_factories', { p_user_id: saved.id, p_factories: value.factories })
      if (e) throw e
    }
    userDialog.value = null
    flash(creating ? t('created') : t('updated'))
  } catch (cause) {
    dialogError.value = errorMessage(cause)
  } finally {
    busy.value = false
  }
}

// ---------- activate / deactivate ----------
const activeTarget = ref<AdminUser | null>(null)
const activeError = ref('')
function openActive(user: AdminUser) { activeTarget.value = user; activeError.value = '' }
async function submitActive() {
  const user = activeTarget.value
  if (!user || busy.value) return
  busy.value = true; activeError.value = ''
  try {
    replaceUser(await setUserActive(user.id, !user.is_active))
    activeTarget.value = null
    flash(user.is_active ? t('deactivated') : t('activated'))
  } catch (cause) {
    activeError.value = errorMessage(cause)
  } finally {
    busy.value = false
  }
}

// ---------- locked after wrong passwords ----------
async function unlock(user: AdminUser) {
  if (busy.value) return
  busy.value = true; error.value = ''
  try {
    await unlockLogin(user.id)
    delete locks.value[user.id]
    flash(fill(t('unlocked'), { name: user.full_name || user.email }))
  } catch (cause) {
    error.value = errorMessage(cause)
  } finally {
    busy.value = false
  }
}

// ---------- reset password ----------
const passwordTarget = ref<AdminUser | null>(null)
const newPassword = ref('')
const confirmPassword = ref('')
const passwordError = ref('')
function openPassword(user: AdminUser) { passwordTarget.value = user; newPassword.value = ''; confirmPassword.value = ''; passwordError.value = '' }
async function submitPassword() {
  const user = passwordTarget.value
  if (!user || busy.value) return
  const problem = passwordProblem(newPassword.value, confirmPassword.value)
  if (problem) { passwordError.value = problem; return }
  busy.value = true; passwordError.value = ''
  try {
    await resetUserPassword(user.id, newPassword.value)
    delete locks.value[user.id] // the server opens the account with the new password
    passwordTarget.value = null
    newPassword.value = ''; confirmPassword.value = ''
    flash(t('passwordReset'))
  } catch (cause) {
    passwordError.value = errorMessage(cause)
  } finally {
    busy.value = false
  }
}

async function submitDelegation() {
  if (!delUserId.value || !delDepartment.value || !delStartsAt.value || !delEndsAt.value) return
  delegationBusy.value = true; delegationError.value = ''
  try {
    const row = await grantDepartmentDelegation({
      delegateUserId: delUserId.value,
      department: delDepartment.value,
      startsAt: new Date(delStartsAt.value).toISOString(),
      endsAt: new Date(delEndsAt.value).toISOString(),
      reason: '',
    })
    delegations.value.unshift(row)
    flash(t('delegationGranted'))
  } catch (cause) {
    delegationError.value = errorMessage(cause)
  } finally {
    delegationBusy.value = false
  }
}

async function handleRevokeDelegation(id: string) {
  delegationBusy.value = true; delegationError.value = ''
  try {
    await revokeDepartmentDelegation(id)
    const target = delegations.value.find((d) => d.id === id)
    if (target) target.revoked_at = new Date().toISOString()
    flash(t('delegationRevoked'))
  } catch (cause) {
    delegationError.value = errorMessage(cause)
  } finally {
    delegationBusy.value = false
  }
}

const userNameById = (id: string) => users.value.find((u) => u.id === id)?.full_name ?? id

// ---------- roles tab ----------
type RoleDraft = { name_en: string; name_ar: string; web_access: boolean }
const drafts = ref<Record<string, RoleDraft>>({})
const roleBusy = ref('')
const roleError = ref('')
function resetDrafts() { drafts.value = Object.fromEntries(roles.value.map((role) => [role.code, { name_en: role.name_en, name_ar: role.name_ar, web_access: role.web_access }])) }
function resetDraft(role: FactoryRole) { drafts.value[role.code] = { name_en: role.name_en, name_ar: role.name_ar, web_access: role.web_access } }
function isDirty(role: FactoryRole) {
  const draft = drafts.value[role.code]
  return Boolean(draft) && (draft.name_en !== role.name_en || draft.name_ar !== role.name_ar || draft.web_access !== role.web_access)
}
async function saveRole(role: FactoryRole) {
  const draft = drafts.value[role.code]
  if (!draft || roleBusy.value) return
  if (!draft.name_en.trim() || !draft.name_ar.trim()) { roleError.value = t('roles.namesRequired'); return }
  roleBusy.value = role.code; roleError.value = ''
  try {
    const patch = { name_en: draft.name_en.trim(), name_ar: draft.name_ar.trim(), web_access: draft.web_access }
    await updateRole(role.code, patch)
    Object.assign(role, patch)
    resetDraft(role)
    flash(t('roles.saved'))
  } catch (cause) {
    roleError.value = errorMessage(cause)
  } finally {
    roleBusy.value = ''
  }
}

const ACTS_AS = ['MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER', 'MAINTENANCE_TECH', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'OPERATOR', 'PLANT_MANAGER']
const blankRole = (): FactoryRole => ({ code: '', name_en: '', name_ar: '', web_access: true, acts_as: 'PRODUCTION_SUPERVISOR' })
const newRole = ref<FactoryRole>(blankRole())
const newRoleError = ref('')
const newRoleOpen = ref(false)
async function addRole() {
  if (roleBusy.value) return
  const role = { ...newRole.value, code: newRole.value.code.trim().toUpperCase(), name_en: newRole.value.name_en.trim(), name_ar: newRole.value.name_ar.trim() }
  if (!ROLE_CODE.test(role.code)) { newRoleError.value = t('roles.codeInvalid'); return }
  if (roles.value.some((item) => item.code === role.code)) { newRoleError.value = t('roles.codeExists'); return }
  if (!role.name_en || !role.name_ar) { newRoleError.value = t('roles.namesRequired'); return }
  roleBusy.value = '__new__'; newRoleError.value = ''
  try {
    await insertRole(role)
    roles.value = [...roles.value, role].sort((a, b) => a.code.localeCompare(b.code))
    resetDraft(role)
    newRole.value = blankRole()
    newRoleOpen.value = false
    flash(t('roles.added'))
  } catch (cause) {
    newRoleError.value = errorMessage(cause)
  } finally {
    roleBusy.value = ''
  }
}

onMounted(() => { void loadAll() })
</script>

<template>
  <section class="space-y-6" :dir="locale.direction">
    <header class="page-head !mb-0 !block">
      <div class="flex flex-wrap items-end justify-between gap-5">
        <div>
          <h1>{{ t('title') }}</h1>
          <p class="sub">{{ t('subtitle') }}</p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <button class="btn-outline" :disabled="refreshing || loading" @click="loadAll"><RefreshCw :size="14" :class="refreshing ? 'animate-spin' : ''" />{{ t('refresh') }}</button>
          <PeopleImport v-show="tab === 'users'" :users="users" @created="replaceUser" />
          <button v-if="tab === 'users'" class="btn-primary" :disabled="loading || !roles.length" @click="openCreate"><UserPlus :size="14" />{{ t('createUser') }}</button>
          <button v-else class="btn-primary" @click="newRoleOpen = !newRoleOpen; newRoleError = ''"><Plus :size="14" />{{ t('roles.addRole') }}</button>
        </div>
      </div>
      <div class="mt-4 inline-flex rounded-lg border border-slate-200 bg-slate-50 p-1" role="tablist">
        <button v-for="item in (['users', 'roles'] as const)" :key="item" type="button" role="tab" :aria-selected="tab === item" class="inline-flex items-center gap-2 rounded-md px-4 py-1.5 text-xs font-bold transition-colors" :class="tab === item ? 'bg-white text-brand-navy ring-1 ring-slate-200' : 'text-slate-500 hover:text-brand-navy'" @click="tab = item">
          <UsersRound v-if="item === 'users'" :size="14" /><ShieldCheck v-else :size="14" />{{ item === 'users' ? t('tabUsers') : t('tabRoles') }}
          <span class="rounded-full px-1.5 text-[10px] tabular-nums" :class="tab === item ? 'bg-brand-50' : 'bg-slate-200'">{{ item === 'users' ? users.length : roles.length }}</span>
        </button>
      </div>
    </header>

    <div class="flex items-start gap-3 rounded-2xl border border-sky-200 bg-sky-50 p-4 text-xs leading-5 text-sky-900"><Info :size="17" class="mt-0.5 shrink-0" /><p>{{ t('permissionsNote') }}</p></div>
    <div v-if="error" class="flex items-start gap-3 rounded-2xl border border-red-200 bg-red-50 p-4 text-sm text-red-800" role="alert"><TriangleAlert :size="18" class="mt-0.5 shrink-0" /><p class="min-w-0 break-words">{{ error }}</p></div>
    <Transition name="page"><p v-if="notice" class="flex items-center gap-2 rounded-2xl border border-emerald-200 bg-emerald-50 p-3 text-sm font-semibold text-emerald-800" role="status"><CircleCheck :size="17" />{{ notice }}</p></Transition>

    <div v-if="loading" class="space-y-3" role="status" :aria-label="t('loading')"><div v-for="i in 6" :key="i" class="skeleton h-14 rounded-2xl"></div></div>

    <!-- USERS -->
    <template v-else-if="tab === 'users'">
      <div class="flex flex-wrap items-center gap-2">
        <label class="relative block w-full sm:w-72">
          <Search :size="15" class="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-slate-400" />
          <input v-model="search" type="search" class="form-control !min-h-10 !ps-9 !text-sm" :placeholder="t('searchPlaceholder')" :aria-label="t('searchPlaceholder')" />
        </label>
        <select v-model="roleFilter" class="form-control !min-h-10 !w-auto !py-2 !text-sm" :aria-label="t('role')"><option value="">{{ t('allRoles') }}</option><option v-for="role in roles" :key="role.code" :value="role.code">{{ roleName(role.code) }}</option></select>
        <select v-model="departmentFilter" class="form-control !min-h-10 !w-auto !py-2 !text-sm" :aria-label="t('department')"><option value="">{{ t('allDepartments') }}</option><option v-for="d in departments" :key="d.code" :value="d.code">{{ departmentName(d.code) }}</option></select>
        <select v-model="statusFilter" class="form-control !min-h-10 !w-auto !py-2 !text-sm" :aria-label="t('status')"><option value="">{{ t('allStatuses') }}</option><option value="active">{{ t('active') }}</option><option value="inactive">{{ t('inactive') }}</option><option value="locked">{{ t('locked') }}</option></select>
        <button v-if="filtering" type="button" class="inline-flex items-center gap-1.5 rounded-lg px-3 py-2 text-xs font-bold text-brand-dark hover:bg-brand-50" @click="clearFilters"><X :size="14" />{{ t('clear') }}</button>
        <span class="ms-auto text-xs text-slate-500">{{ fill(t('showing'), { n: filteredUsers.length, total: users.length }) }}</span>
      </div>

      <div v-if="!users.length" class="rounded-2xl border border-dashed bg-white p-10 text-center text-sm text-slate-500">{{ t('empty') }}</div>
      <div v-else-if="!filteredUsers.length" class="rounded-2xl border border-dashed bg-white p-10 text-center text-sm text-slate-500">{{ t('noMatch') }}</div>
      <div v-else class="surface-card overflow-hidden">
        <div class="table-scroll overflow-x-auto">
          <table class="w-full min-w-[860px] text-start text-sm">
            <thead class="bg-slate-50 text-[11px] text-slate-500">
              <tr><th class="px-5 py-3 text-start font-bold">{{ t('name') }}</th><th class="px-4 py-3 text-start font-bold">{{ t('role') }}</th><th class="px-4 py-3 text-start font-bold">{{ t('department') }}</th><th class="px-4 py-3 text-start font-bold">{{ t('status') }}</th><th class="px-4 py-3 text-start font-bold">{{ t('lastSignIn') }}</th><th class="px-5 py-3 text-end font-bold">{{ t('actions') }}</th></tr>
            </thead>
            <tbody>
              <tr v-for="user in filteredUsers" :key="user.id" class="border-t border-slate-100 transition hover:bg-slate-50/70" :class="{ 'opacity-60': !user.is_active }">
                <td class="px-5 py-3"><b class="block text-brand-navy">{{ user.full_name || '—' }} <span v-if="isSelf(user)" class="ms-1 rounded-full bg-brand-50 px-2 py-0.5 text-[10px] font-bold text-brand-dark">{{ t('you') }}</span></b><small v-if="user.employee_code || user.specialty || user.shift" class="block text-xs font-semibold text-slate-700">{{ [user.employee_code, user.shift ? (ar ? `وردية ${user.shift}` : `Shift ${user.shift}`) : '', specialtyLabel(user.specialty, locale.locale) || user.specialty].filter(Boolean).join(' · ') }}</small><small v-if="!user.employee_code || !user.email.endsWith('@energya.local')" class="block text-xs text-slate-500" dir="ltr">{{ user.email }}</small></td>
                <td class="px-4 py-3"><span class="whitespace-nowrap rounded-lg bg-slate-100 px-2 py-1 text-xs font-semibold text-slate-700">{{ roleName(user.role) }}</span></td>
                <td class="px-4 py-3 text-xs text-slate-600"><b v-if="user.department" class="block text-slate-800">{{ departmentName(user.department) }}</b><span v-else>—</span><span v-for="x in (user.extra_departments ?? [])" :key="x" class="me-1 mt-1 inline-block rounded-full bg-slate-100 px-2 py-0.5 text-[10px] font-semibold text-slate-600">{{ departmentName(x) }}</span></td>
                <td class="px-4 py-3"><span class="inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 text-xs font-semibold" :class="user.is_active ? 'bg-emerald-50 text-emerald-800' : 'bg-slate-200 text-slate-600'"><i class="h-1.5 w-1.5 rounded-full" :class="user.is_active ? 'bg-emerald-500' : 'bg-slate-400'"></i>{{ user.is_active ? t('active') : t('inactive') }}</span><span v-if="locks[user.id]" class="mt-1 flex w-fit items-center gap-1 rounded-full bg-red-50 px-2.5 py-1 text-xs font-semibold text-red-700" :title="fill(t('lockedUntil'), { time: formatDateTime(locks[user.id]!, locale.locale) })"><LockKeyhole :size="12" />{{ t('locked') }}</span></td>
                <td class="px-4 py-3 text-xs text-slate-500">{{ user.last_sign_in_at ? formatDateTime(user.last_sign_in_at, locale.locale) : t('never') }}</td>
                <td class="px-5 py-3">
                  <div class="flex justify-end gap-1">
                    <button v-if="locks[user.id]" type="button" class="inline-flex h-8 items-center gap-1 rounded-lg bg-red-50 px-2.5 text-xs font-bold text-red-700 hover:bg-red-100 disabled:opacity-50" :disabled="busy" :data-testid="`unlock-${user.employee_code ?? user.email}`" @click="unlock(user)"><LockKeyholeOpen :size="14" />{{ t('unlock') }}</button>
                    <button type="button" class="grid h-8 w-8 place-items-center rounded-lg text-slate-500 hover:bg-brand-50 hover:text-brand-dark" :title="t('edit')" :aria-label="t('edit')" @click="openEdit(user)"><Pencil :size="15" /></button>
                    <button type="button" class="grid h-8 w-8 place-items-center rounded-lg text-slate-500 hover:bg-brand-50 hover:text-brand-dark" :title="t('resetPassword')" :aria-label="t('resetPassword')" @click="openPassword(user)"><KeyRound :size="15" /></button>
                    <button type="button" class="grid h-8 w-8 place-items-center rounded-lg disabled:cursor-not-allowed disabled:opacity-30" :class="user.is_active ? 'text-red-500 hover:bg-red-50' : 'text-emerald-600 hover:bg-emerald-50'" :disabled="isSelf(user) && user.is_active" :title="user.is_active ? t('deactivate') : t('activate')" :aria-label="user.is_active ? t('deactivate') : t('activate')" @click="openActive(user)"><CircleSlash v-if="user.is_active" :size="15" /><CircleCheck v-else :size="15" /></button>
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>

      <div class="surface-card p-5">
        <h2 class="mb-3 font-extrabold text-brand-navy">{{ t('delegationsTitle') }}</h2>
        <form class="grid gap-3 md:grid-cols-5 md:items-end" @submit.prevent="submitDelegation">
          <label class="grid gap-1 text-xs font-bold text-slate-600">
            {{ t('name') }}
            <select v-model="delUserId" required class="form-control !min-h-10 !py-2 !text-xs">
              <option value="" disabled>—</option>
              <option v-for="u in users.filter((x) => x.is_active)" :key="u.id" :value="u.id">{{ u.full_name }}</option>
            </select>
          </label>
          <label class="grid gap-1 text-xs font-bold text-slate-600">
            {{ t('delegateDept') }}
            <select v-model="delDepartment" required class="form-control !min-h-10 !py-2 !text-xs">
              <option value="" disabled>—</option>
              <option v-for="d in departments" :key="d.code" :value="d.code">{{ departmentName(d.code) }}</option>
            </select>
          </label>
          <label class="grid gap-1 text-xs font-bold text-slate-600">
            {{ t('startsAt') }}
            <input v-model="delStartsAt" type="datetime-local" required class="form-control !min-h-10 !py-2 !text-xs" />
          </label>
          <label class="grid gap-1 text-xs font-bold text-slate-600">
            {{ t('endsAt') }}
            <input v-model="delEndsAt" type="datetime-local" required class="form-control !min-h-10 !py-2 !text-xs" />
          </label>
          <button type="submit" :disabled="delegationBusy" class="rounded-xl bg-brand px-3 py-2.5 text-xs font-bold text-white hover:bg-brand-dark disabled:opacity-50">{{ t('grantDelegation') }}</button>
        </form>
        <p v-if="delegationError" class="mt-2 rounded-lg bg-red-50 p-2 text-xs text-red-700" role="alert">{{ delegationError }}</p>
        <div v-if="delegations.length" class="mt-4 space-y-2">
          <div v-for="d in delegations" :key="d.id" class="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-slate-200 bg-slate-50 px-3 py-2 text-xs">
            <span>
              <b>{{ userNameById(d.delegate_user_id) }}</b> → <b>{{ departmentName(d.department) }}</b>
              <span class="ms-2 text-slate-500">{{ formatDateTime(d.starts_at, locale.locale) }} — {{ formatDateTime(d.ends_at, locale.locale) }}</span>
            </span>
            <span v-if="d.revoked_at" class="rounded-full bg-slate-200 px-2 py-0.5 text-[10px] font-bold text-slate-600">{{ t('revoked') }}</span>
            <button v-else type="button" :disabled="delegationBusy" class="rounded-lg border border-red-200 bg-white px-2.5 py-1 text-[11px] font-bold text-red-700 hover:bg-red-50" @click="handleRevokeDelegation(d.id)">{{ t('revoke') }}</button>
          </div>
        </div>
      </div>
    </template>

    <!-- ROLES -->
    <template v-else>
      <form v-if="newRoleOpen" class="surface-card grid gap-3 p-4 md:grid-cols-[1fr_1fr_1fr_1fr_auto_auto] md:items-end" @submit.prevent="addRole">
        <label class="block text-xs font-bold text-slate-600">{{ t('roles.code') }}<input v-model="newRole.code" class="form-control mt-1 !min-h-10 !py-2 font-mono uppercase" dir="ltr" maxlength="40" placeholder="QUALITY_INSPECTOR" @input="newRole.code = newRole.code.toUpperCase()" /><small class="mt-1 block font-normal text-slate-400">{{ t('roles.codeHint') }}</small></label>
        <label class="block text-xs font-bold text-slate-600">{{ t('roles.nameEn') }}<input v-model="newRole.name_en" class="form-control mt-1 !min-h-10 !py-2" dir="ltr" maxlength="120" /><small class="mt-1 block">&nbsp;</small></label>
        <label class="block text-xs font-bold text-slate-600">{{ t('roles.nameAr') }}<input v-model="newRole.name_ar" class="form-control mt-1 !min-h-10 !py-2" dir="rtl" maxlength="120" /><small class="mt-1 block">&nbsp;</small></label>
        <label class="block text-xs font-bold text-slate-600">{{ locale.locale === 'ar' ? 'بيشتغل زي' : 'Works like' }}<select v-model="newRole.acts_as" class="form-control mt-1 !min-h-10 !py-2"><option v-for="c in ACTS_AS" :key="c" :value="c">{{ roleName(c) }}</option></select><small class="mt-1 block font-normal text-slate-400">{{ locale.locale === 'ar' ? 'وبعدها غيّر صلاحياته براحتك' : 'then change its permissions as you like' }}</small></label>
        <label class="mb-6 inline-flex items-center gap-2 text-xs font-bold text-slate-600"><input v-model="newRole.web_access" type="checkbox" class="h-4 w-4 rounded" />{{ t('roles.webAccess') }}</label>
        <div class="mb-6 flex gap-2"><button type="button" class="rounded-lg border px-3 py-2 text-xs" @click="newRoleOpen = false">{{ t('cancel') }}</button><button type="submit" class="rounded-lg bg-brand px-3 py-2 text-xs font-bold text-white disabled:opacity-50" :disabled="roleBusy === '__new__'">{{ roleBusy === '__new__' ? t('saving') : t('roles.addRole') }}</button></div>
        <p v-if="newRoleError" class="rounded-lg bg-red-50 p-3 text-sm text-red-700 md:col-span-6" role="alert">{{ newRoleError }}</p>
      </form>

      <p v-if="roleError" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ roleError }}</p>
      <div v-if="!roles.length" class="rounded-2xl border border-dashed bg-white p-10 text-center text-sm text-slate-500">{{ t('roles.empty') }}</div>
      <div v-else class="surface-card overflow-hidden">
        <div class="flex flex-wrap items-end justify-between gap-2 p-5 pb-3"><div><h2 class="font-extrabold text-brand-navy">{{ t('roles.title') }}</h2><p class="mt-1 text-xs text-slate-400">{{ t('roles.subtitle') }}</p></div><span class="text-[11px] text-slate-400">{{ t('roles.noDelete') }}</span></div>
        <div class="table-scroll overflow-x-auto">
          <table class="w-full min-w-[760px] text-sm">
            <thead class="bg-slate-50 text-[11px] text-slate-500"><tr><th class="px-5 py-3 text-start font-bold">{{ t('roles.code') }}</th><th class="px-3 py-3 text-start font-bold">{{ t('roles.nameEn') }}</th><th class="px-3 py-3 text-start font-bold">{{ t('roles.nameAr') }}</th><th class="px-3 py-3 text-start font-bold">{{ t('roles.webAccess') }}</th><th class="px-5 py-3 text-end font-bold">{{ t('actions') }}</th></tr></thead>
            <tbody>
              <tr v-for="role in roles" :key="role.code" class="border-t border-slate-100 align-middle">
                <td class="px-5 py-2.5"><b class="font-mono text-xs text-brand-navy" dir="ltr">{{ role.code }}</b><small class="block text-[10px] text-slate-400">{{ roleUsage[role.code] ?? 0 }} {{ t('roles.users') }}</small></td>
                <td class="px-3 py-2.5"><input v-if="drafts[role.code]" v-model="drafts[role.code].name_en" class="form-control !min-h-9 !py-1.5 !text-sm" dir="ltr" maxlength="120" :aria-label="`${role.code} ${t('roles.nameEn')}`" /></td>
                <td class="px-3 py-2.5"><input v-if="drafts[role.code]" v-model="drafts[role.code].name_ar" class="form-control !min-h-9 !py-1.5 !text-sm" dir="rtl" maxlength="120" :aria-label="`${role.code} ${t('roles.nameAr')}`" /></td>
                <td class="px-3 py-2.5">
                  <button v-if="drafts[role.code]" type="button" role="switch" :aria-checked="drafts[role.code].web_access" :aria-label="`${role.code} ${t('roles.webAccess')}`" class="relative inline-flex h-6 w-11 shrink-0 items-center rounded-full transition" :class="drafts[role.code].web_access ? 'bg-emerald-500' : 'bg-slate-300'" @click="drafts[role.code].web_access = !drafts[role.code].web_access">
                    <span class="absolute h-5 w-5 rounded-full bg-white shadow transition-all" :class="drafts[role.code].web_access ? 'start-[22px]' : 'start-0.5'"></span>
                  </button>
                </td>
                <td class="px-5 py-2.5">
                  <div class="flex items-center justify-end gap-2">
                    <span v-if="isDirty(role)" class="text-[10px] font-semibold text-amber-600">{{ t('roles.unsaved') }}</span>
                    <button v-if="isDirty(role)" type="button" class="rounded-lg border px-2.5 py-1.5 text-xs" @click="resetDraft(role)">{{ t('roles.reset') }}</button>
                    <button type="button" class="rounded-lg bg-brand px-3 py-1.5 text-xs font-bold text-white disabled:opacity-40" :disabled="!isDirty(role) || Boolean(roleBusy)" @click="saveRole(role)">{{ roleBusy === role.code ? t('saving') : t('save') }}</button>
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </template>

    <!-- create / edit dialog -->
    <div v-if="userDialog" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="userDialog = null">
      <form role="dialog" aria-modal="true" aria-labelledby="user-dialog-title" class="max-h-[92vh] w-full max-w-xl overflow-y-auto rounded-2xl bg-white p-6 shadow-xl" @submit.prevent="submitUser">
        <div class="mb-5 flex items-center justify-between gap-3"><h2 id="user-dialog-title" class="text-xl font-bold">{{ userDialog.mode === 'create' ? t('createUser') : t('editUser') }}</h2><button type="button" class="rounded-lg px-3 py-1 text-slate-500 hover:bg-slate-100" :aria-label="t('close')" @click="userDialog = null">×</button></div>
        <div class="grid gap-4 sm:grid-cols-2">
          <label class="block text-sm font-medium sm:col-span-2">{{ t('fullName') }}<input v-model="form.full_name" class="form-control mt-1" required maxlength="120" autocomplete="off" /></label>
          <label class="block text-sm font-medium">{{ t('employeeCode') }} <small class="text-slate-500">({{ ar ? '4 أرقام، بيدخل بيه' : '4 digits, signs in with it' }})</small><input v-model="form.employee_code" class="form-control mt-1" dir="ltr" inputmode="numeric" :maxlength="userDialog.mode === 'create' ? 4 : 40" :placeholder="userDialog.mode === 'create' ? (ar ? 'سيبه فاضي ونختاره' : 'blank: chosen for you') : ''" autocomplete="off" data-testid="user-code" /></label>
          <label v-if="userDialog.mode === 'create'" class="block text-sm font-medium">{{ t('password') }}
            <span class="relative mt-1 block"><input v-model="form.password" :type="showPassword ? 'text' : 'password'" class="form-control !pe-11" dir="ltr" required :minlength="MIN_PASSWORD" autocomplete="new-password" /><button type="button" class="absolute end-1 top-1/2 grid h-9 w-9 -translate-y-1/2 place-items-center rounded-lg text-slate-500 hover:bg-slate-100" :aria-label="ar ? 'اظهر كلمة السر' : 'Show the password'" :aria-pressed="showPassword" @click="showPassword = !showPassword"><EyeOff v-if="showPassword" :size="16" /><Eye v-else :size="16" /></button></span>
            <small class="mt-1 block text-slate-500">{{ t('passwordMin') }}</small>
          </label>
          <label class="block text-sm font-medium" :class="{ 'sm:col-span-2': userDialog.mode === 'create' }">{{ t('email') }} <small class="text-slate-500">({{ t('optional') }})</small><input v-model="form.email" type="email" class="form-control mt-1" dir="ltr" :disabled="userDialog.mode === 'edit'" autocomplete="off" /></label>
          <label class="block text-sm font-medium" :class="{ 'sm:col-span-2': !repairs }">{{ t('role') }}<select v-model="form.role" class="form-control mt-1" required><option value="" disabled>{{ t('selectRole') }}</option><option v-for="role in roles" :key="role.code" :value="role.code">{{ role.name_ar }} · {{ role.name_en }}</option></select></label>
          <label v-if="SHIFT_ROLES.includes(form.role)" class="block text-sm font-medium">{{ ar ? 'الوردية' : 'Shift' }} <small class="text-slate-500">({{ t('optional') }})</small><select v-model="form.shift" class="form-control mt-1" data-testid="user-shift"><option value="">—</option><option v-for="n in ['1', '2', '3']" :key="n" :value="n">{{ ar ? `الوردية ${n}` : `Shift ${n}` }}</option></select></label>
          <label class="block text-sm font-medium">{{ ar ? 'الموبايل' : 'Phone' }} <small class="text-slate-500">({{ ar ? 'للواتساب، يشوفه هو والأدمن' : 'for WhatsApp, only they and you see it' }})</small><input v-model="form.phone" class="form-control mt-1" dir="ltr" type="tel" inputmode="tel" maxlength="20" autocomplete="off" data-testid="user-phone" /></label>
          <label class="block text-sm font-medium">{{ ar ? 'إيميل التقرير' : 'Report e-mail' }} <small class="text-slate-500">({{ t('optional') }})</small><input v-model="form.contact_email" class="form-control mt-1" dir="ltr" type="email" maxlength="120" autocomplete="off" data-testid="user-report-email" /></label>
          <label v-if="repairs || form.specialty" class="block text-sm font-medium">{{ t('specialty') }}<select v-model="form.specialty" class="form-control mt-1"><option value="">—</option><option v-for="[code, name, en] in SPECIALTIES" :key="code" :value="code">{{ ar ? name : en }}</option></select></label>
          <fieldset v-if="form.role && !isAdminRole" class="text-sm font-medium sm:col-span-2" data-testid="user-departments">
            <legend>{{ ar ? 'أقسامه' : 'Departments' }} <b v-if="deptRequired" class="text-red-600">*</b></legend>
            <p class="mt-0.5 text-xs font-normal leading-5 text-slate-600">{{ repairs ? (ar ? 'الصيانة بتشتغل على كل أقسام مصنعها. اختار قسم بس عشان يتحدد المصنع.' : 'Maintenance works in every department of its factory. A department only says which factory.') : (ar ? 'اختار أي عدد. بيشوفهم وياخد أكشن فيهم كلهم.' : 'Choose any number. They see and act in all of them.') }}</p>
            <div v-for="group in deptGroups" :key="group.code" class="mt-2">
              <span v-if="deptGroups.length > 1" class="text-xs font-bold text-slate-600">{{ group.name }}</span>
              <div class="mt-1 flex flex-wrap gap-1.5">
                <button v-for="d in group.list" :key="d.code" type="button" class="chip" :class="{ 'is-on': chosenDepts.includes(d.code) }" :aria-pressed="chosenDepts.includes(d.code)" @click="toggleDept(d.code)">{{ shortName(d) }}</button>
              </div>
            </div>
            <label v-if="chosenDepts.length > 1" class="mt-3 flex flex-wrap items-center gap-2 text-xs">{{ ar ? 'القسم الأساسي (بيفتح عليه):' : 'Main department (opens first):' }}<select class="form-control !min-h-9 !w-auto !py-1.5 !text-xs" :value="form.department" @change="setDepts([($event.target as HTMLSelectElement).value, ...chosenDepts.filter((c) => c !== ($event.target as HTMLSelectElement).value)])"><option v-for="c in chosenDepts" :key="c" :value="c">{{ departmentName(c) }}</option></select></label>
          </fieldset>
          <fieldset v-if="factories.length > 1 && form.role && !isAdminRole" class="grid gap-1.5 text-sm font-medium sm:col-span-2"><legend>{{ ar ? 'مصانع زيادة يشوفها' : 'More factories to see' }} <small class="text-slate-500">({{ ar ? 'غير مصانع أقسامه' : 'besides those of the departments' }})</small></legend><div class="flex flex-wrap gap-1.5"><button v-for="f in factories" :key="f.code" type="button" class="chip" :class="{ 'is-on': form.factories.includes(f.code) }" :aria-pressed="form.factories.includes(f.code)" @click="form.factories = form.factories.includes(f.code) ? form.factories.filter((c) => c !== f.code) : [...form.factories, f.code]">{{ ar ? f.name_ar : f.name_en }}</button></div></fieldset>
        </div>
        <p v-if="dialogError" class="mt-4 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ dialogError }}</p>
        <div class="mt-6 flex justify-end gap-2"><button type="button" class="rounded-lg border px-4 py-2 text-sm" @click="userDialog = null">{{ t('cancel') }}</button><button type="submit" :disabled="busy" class="rounded-lg bg-brand px-4 py-2 text-sm font-semibold text-white disabled:opacity-50">{{ userDialog.mode === 'create' ? (busy ? t('creating') : t('create')) : (busy ? t('saving') : t('save')) }}</button></div>
      </form>
    </div>

    <!-- activate / deactivate confirm -->
    <div v-if="activeTarget" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="activeTarget = null">
      <section role="alertdialog" aria-modal="true" aria-labelledby="active-dialog-title" class="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl">
        <h2 id="active-dialog-title" class="text-xl font-bold">{{ activeTarget.is_active ? t('confirmDeactivateTitle') : t('confirmActivateTitle') }}</h2>
        <p class="mt-3 text-sm text-slate-600">{{ fill(activeTarget.is_active ? t('confirmDeactivate') : t('confirmActivate'), { name: activeTarget.full_name || activeTarget.email }) }}</p>
        <p v-if="activeError" class="mt-4 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ activeError }}</p>
        <div class="mt-6 flex justify-end gap-2"><button type="button" class="rounded-lg border px-4 py-2 text-sm" @click="activeTarget = null">{{ t('cancel') }}</button><button type="button" :disabled="busy" class="rounded-lg px-4 py-2 text-sm font-semibold text-white disabled:opacity-50" :class="activeTarget.is_active ? 'bg-red-600' : 'bg-emerald-700'" @click="submitActive">{{ busy ? t('saving') : (activeTarget.is_active ? t('deactivate') : t('activate')) }}</button></div>
      </section>
    </div>

    <!-- reset password -->
    <div v-if="passwordTarget" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="passwordTarget = null">
      <form role="dialog" aria-modal="true" aria-labelledby="password-dialog-title" class="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl" @submit.prevent="submitPassword">
        <div class="mb-2 flex items-center justify-between gap-3"><h2 id="password-dialog-title" class="text-xl font-bold">{{ t('resetPassword') }}</h2><button type="button" class="rounded-lg px-3 py-1 text-slate-500 hover:bg-slate-100" :aria-label="t('close')" @click="passwordTarget = null">×</button></div>
        <p class="mb-4 text-sm text-slate-500">{{ fill(t('resetFor'), { name: passwordTarget.full_name || passwordTarget.email }) }}</p>
        <div class="space-y-3">
          <label class="block text-sm font-medium">{{ t('newPassword') }}<input v-model="newPassword" type="password" class="form-control mt-1" dir="ltr" required :minlength="MIN_PASSWORD" autocomplete="new-password" /></label>
          <label class="block text-sm font-medium">{{ t('confirmPassword') }}<input v-model="confirmPassword" type="password" class="form-control mt-1" dir="ltr" required :minlength="MIN_PASSWORD" autocomplete="new-password" /></label>
          <p class="text-[11px] text-slate-400">{{ t('passwordMin') }}</p>
        </div>
        <p v-if="passwordError" class="mt-4 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ passwordError }}</p>
        <div class="mt-6 flex justify-end gap-2"><button type="button" class="rounded-lg border px-4 py-2 text-sm" @click="passwordTarget = null">{{ t('cancel') }}</button><button type="submit" :disabled="busy" class="rounded-lg bg-brand px-4 py-2 text-sm font-semibold text-white disabled:opacity-50">{{ busy ? t('saving') : t('confirm') }}</button></div>
      </form>
    </div>
  </section>
</template>
