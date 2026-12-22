<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { Building2, CircleCheck, Cog, Pencil, Plus, RefreshCw, Search, Settings2, Trash2, TriangleAlert, X } from 'lucide-vue-next'
import { liveChannel, supabase } from '../api/supabase'
import {
  createMachine, deleteMachine, fetchFactoryDepartments, fetchMachines, insertDepartment, updateDepartment, updateMachine,
  type DepartmentRow, type MachineRow,
} from '../api/factory'
import { createLiveRefresh } from '../lib/liveRefresh'
import { friendlyError } from '../lib/adminUi'
import { departmentLabel } from '../lib/workOrders'
import { useLocaleStore } from '../stores/locale'
import { useFactoryStore } from '../stores/factory'

const MACHINE_CODE = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,39}$/
const DEPT_CODE = /^[a-z][A-Za-z0-9_]{1,39}$/

const locale = useLocaleStore()
const t = (key: string) => locale.t(`factory.${key}`)
const fill = (text: string, values: Record<string, string | number>) => Object.entries(values).reduce((out, [key, value]) => out.replaceAll(`{${key}}`, String(value)), text)

const tab = ref<'machines' | 'departments' | 'factories'>('machines')
const machines = ref<MachineRow[]>([])
const departments = ref<DepartmentRow[]>([])
const loading = ref(true)
const refreshing = ref(false)
const error = ref('')
const notice = ref('')
const liveConnected = ref(false)

function errorMessage(cause: unknown): string {
  const err = cause as { code?: string; message?: string } | null
  if (err?.code === '42501' || err?.message === 'FORBIDDEN') return t('forbidden')
  if (err?.code === '23505') return t('codeExists')
  if (err?.code === '23503') return t('deleteBlocked')
  return err?.message || String(cause)
}
function flash(message: string) {
  notice.value = message
  window.setTimeout(() => { if (notice.value === message) notice.value = '' }, 4000)
}
const factory = useFactoryStore()
const factoryLabel = (code: string | null | undefined) => factory.factoryName(code, locale.locale === 'ar' ? 'ar' : 'en')
const inSelectedFactory = (code: string | null | undefined) => factory.selected === 'all' || !code || code === factory.selected
// Departments of the factory chosen in the header switcher ('all' = every factory).
const visibleDepartments = computed(() => departments.value.filter((d) => inSelectedFactory(d.factory_code)))
const deptName = (code: string) => {
  const row = departments.value.find((d) => d.code === code)
  return (row && (locale.locale === 'ar' ? row.name_ar : row.name_en)) || departmentLabel(code, locale.locale)
}

async function loadAll() {
  if (!supabase) { loading.value = false; return }
  refreshing.value = !loading.value
  const [m, d] = await Promise.allSettled([fetchMachines(), fetchFactoryDepartments()])
  const problems: string[] = []
  if (m.status === 'fulfilled') machines.value = m.value; else problems.push(errorMessage(m.reason))
  if (d.status === 'fulfilled') { departments.value = d.value; resetDeptDrafts() } else problems.push(errorMessage(d.reason))
  error.value = [...new Set(problems)].join(' · ')
  loading.value = false
  refreshing.value = false
}

// ---------- live: changes by anyone (web, mobile, other admins) refresh this page ----------
const live = createLiveRefresh(() => loadAll(), 500)
let channel: ReturnType<NonNullable<typeof supabase>['channel']> | null = null
function startLive() {
  if (!supabase) return
  channel = liveChannel('web-admin-factory')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'machines' }, () => live.request())
    .on('postgres_changes', { event: '*', schema: 'public', table: 'factory_departments' }, () => live.request())
    .subscribe((status) => { liveConnected.value = status === 'SUBSCRIBED' })
}

// ---------- machines ----------
const search = ref('')
const deptFilter = ref('')
const filteredMachines = computed(() => {
  const q = search.value.trim().toLowerCase()
  return machines.value
    .filter((m) => inSelectedFactory(m.factory_code))
    .filter((m) => !deptFilter.value || m.department === deptFilter.value)
    .filter((m) => !q || `${m.code} ${m.name} ${m.sub_category ?? ''}`.toLowerCase().includes(q))
})
const machineCountByDept = computed(() => machines.value.reduce<Record<string, number>>((acc, m) => { acc[m.department] = (acc[m.department] ?? 0) + 1; return acc }, {}))

type MachineForm = { code: string; name: string; department: string; sub_category: string; design_speed_mpm: string }
const blank = (): MachineForm => ({ code: '', name: '', department: deptFilter.value || '', sub_category: '', design_speed_mpm: '' })
const machineDialog = ref<{ mode: 'create' | 'edit'; machine: MachineRow | null } | null>(null)
const form = ref<MachineForm>(blank())
const dialogError = ref('')
const busy = ref(false)

function openCreate() { form.value = blank(); dialogError.value = ''; machineDialog.value = { mode: 'create', machine: null } }
function openEdit(machine: MachineRow) {
  form.value = { code: machine.code, name: machine.name, department: machine.department, sub_category: machine.sub_category ?? '', design_speed_mpm: machine.design_speed_mpm == null ? '' : String(machine.design_speed_mpm) }
  dialogError.value = ''
  machineDialog.value = { mode: 'edit', machine }
}
async function submitMachine() {
  if (!machineDialog.value || busy.value) return
  const creating = machineDialog.value.mode === 'create'
  const value = { code: form.value.code.trim(), name: form.value.name.trim(), department: form.value.department }
  if (!value.code || !value.name || !value.department) { dialogError.value = t('requiredFields'); return }
  if (creating && !MACHINE_CODE.test(value.code)) { dialogError.value = t('codeInvalid'); return }
  if (creating && machines.value.some((m) => m.code.toLowerCase() === value.code.toLowerCase() || m.id.toLowerCase() === value.code.toLowerCase())) { dialogError.value = t('codeExists'); return }
  const speed = form.value.design_speed_mpm.trim()
  const fields = { name: value.name, department: value.department, sub_category: form.value.sub_category.trim() || null, design_speed_mpm: speed ? Number(speed) : null }
  if (fields.design_speed_mpm != null && (!Number.isFinite(fields.design_speed_mpm) || fields.design_speed_mpm < 0)) { dialogError.value = t('designSpeed'); return }
  busy.value = true; dialogError.value = ''
  try {
    const saved = creating ? await createMachine({ code: value.code, ...fields }) : await updateMachine(machineDialog.value.machine!.id, fields)
    const index = machines.value.findIndex((m) => m.id === saved.id)
    if (index >= 0) machines.value.splice(index, 1, saved); else machines.value.push(saved)
    machineDialog.value = null
    flash(creating ? t('created') : t('updated'))
  } catch (cause) {
    dialogError.value = errorMessage(cause)
  } finally {
    busy.value = false
  }
}

const deleteTarget = ref<MachineRow | null>(null)
const deleteError = ref('')
function openDelete(machine: MachineRow) { deleteTarget.value = machine; deleteError.value = '' }
async function submitDelete() {
  const machine = deleteTarget.value
  if (!machine || busy.value) return
  busy.value = true; deleteError.value = ''
  try {
    await deleteMachine(machine.id)
    machines.value = machines.value.filter((m) => m.id !== machine.id)
    deleteTarget.value = null
    flash(t('deleted'))
  } catch (cause) {
    deleteError.value = errorMessage(cause)
  } finally {
    busy.value = false
  }
}

// ---------- departments ----------
const deptDrafts = ref<Record<string, { name_ar: string; name_en: string }>>({})
const deptBusy = ref('')
const deptError = ref('')
function resetDeptDrafts() { deptDrafts.value = Object.fromEntries(departments.value.map((d) => [d.code, { name_ar: d.name_ar, name_en: d.name_en }])) }
function deptDirty(d: DepartmentRow) { const x = deptDrafts.value[d.code]; return Boolean(x) && (x.name_ar !== d.name_ar || x.name_en !== d.name_en) }
async function saveDept(d: DepartmentRow) {
  const draft = deptDrafts.value[d.code]
  if (!draft || deptBusy.value) return
  const patch = { name_ar: draft.name_ar.trim(), name_en: draft.name_en.trim() }
  if (!patch.name_ar || !patch.name_en) { deptError.value = t('namesRequired'); return }
  deptBusy.value = d.code; deptError.value = ''
  try {
    await updateDepartment(d.code, patch)
    Object.assign(d, patch)
    deptDrafts.value[d.code] = { ...patch }
    flash(t('deptSaved'))
  } catch (cause) { deptError.value = errorMessage(cause) } finally { deptBusy.value = '' }
}
const defaultFactory = () => (factory.selected !== 'all' ? factory.selected : 'power')
const newDept = ref<DepartmentRow>({ code: '', name_ar: '', name_en: '', factory_code: defaultFactory() })
const newDeptOpen = ref(false)
async function addDept() {
  if (deptBusy.value) return
  const row = { code: newDept.value.code.trim(), name_ar: newDept.value.name_ar.trim(), name_en: newDept.value.name_en.trim(), factory_code: newDept.value.factory_code || defaultFactory() }
  if (!DEPT_CODE.test(row.code)) { deptError.value = t('deptCodeInvalid'); return }
  if (departments.value.some((d) => d.code.toLowerCase() === row.code.toLowerCase())) { deptError.value = t('codeExists'); return }
  if (!row.name_ar || !row.name_en) { deptError.value = t('namesRequired'); return }
  deptBusy.value = '__new__'; deptError.value = ''
  try {
    await insertDepartment(row)
    departments.value = [...departments.value, row].sort((a, b) => a.code.localeCompare(b.code))
    deptDrafts.value[row.code] = { name_ar: row.name_ar, name_en: row.name_en }
    newDept.value = { code: '', name_ar: '', name_en: '', factory_code: defaultFactory() }
    newDeptOpen.value = false
    flash(t('deptAdded'))
  } catch (cause) { deptError.value = errorMessage(cause) } finally { deptBusy.value = '' }
}

// ---------- factories ----------
const newFactory = ref({ code: '', name_ar: '', name_en: '' })
const factoryBusy = ref(false)
const factoryError = ref('')
async function changeFactory(work: () => PromiseLike<{ error: unknown }>) {
  if (factoryBusy.value) return false
  factoryBusy.value = true; factoryError.value = ''
  try {
    const { error: e } = await work()
    if (e) throw e
    await factory.load()
    flash(locale.locale === 'ar' ? 'اتحفظ' : 'Saved')
    return true
  } catch (cause) { factoryError.value = friendlyError(cause, locale.locale === 'ar'); return false } finally { factoryBusy.value = false }
}
async function addFactory() {
  const row = { code: newFactory.value.code.trim().toLowerCase(), name_ar: newFactory.value.name_ar.trim(), name_en: newFactory.value.name_en.trim(), sort_order: factory.factories.length + 1 }
  if (await changeFactory(() => supabase!.from('factories').insert(row))) newFactory.value = { code: '', name_ar: '', name_en: '' }
}
const renameFactory = (code: string, patch: { name_ar?: string; name_en?: string }) => changeFactory(() => supabase!.from('factories').update(patch).eq('code', code))
async function removeDept(d: DepartmentRow) {
  if (!window.confirm(locale.locale === 'ar' ? `تمسح قسم "${d.name_ar}"؟` : `Delete the department "${d.name_en}"?`)) return
  const { error: e } = await supabase!.from('factory_departments').delete().eq('code', d.code)
  if (e) { deptError.value = friendlyError(e, locale.locale === 'ar'); return }
  departments.value = departments.value.filter((x) => x.code !== d.code)
  flash(t('deleted'))
}

onMounted(() => { void loadAll(); startLive() })
onUnmounted(() => {
  live.dispose()
  if (supabase && channel) void supabase.removeChannel(channel)
})

const tabs = [
  { key: 'machines', icon: Cog },
  { key: 'departments', icon: Building2 },
  { key: 'factories', icon: Settings2 },
] as const
const tabLabel = (key: string) => key === 'machines' ? t('tabMachines') : key === 'departments' ? t('tabDepartments') : locale.locale === 'ar' ? 'المصانع' : 'Factories'
</script>

<template>
  <section class="space-y-6" :dir="locale.direction">
    <header class="page-head !mb-0 !block">
      <div class="flex flex-wrap items-end justify-between gap-5">
        <div class="min-w-0">
          <h1>{{ t('title') }}</h1>
          <p class="sub">{{ t('subtitle') }}</p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <span class="inline-flex items-center gap-1.5 rounded-full px-3 py-1.5 text-[11px] font-bold" :class="liveConnected ? 'bg-emerald-50 text-emerald-700' : 'bg-slate-100 text-slate-500'"><i class="h-1.5 w-1.5 rounded-full" :class="liveConnected ? 'bg-emerald-500' : 'bg-slate-400'"></i>{{ t('live') }}</span>
          <button class="btn-outline" :disabled="refreshing || loading" @click="loadAll"><RefreshCw :size="14" :class="refreshing ? 'animate-spin' : ''" />{{ t('refresh') }}</button>
          <button v-if="tab === 'machines'" class="btn-primary" :disabled="loading || !departments.length" @click="openCreate"><Plus :size="14" />{{ t('addMachine') }}</button>
          <button v-else-if="tab === 'departments'" class="btn-primary" @click="newDeptOpen = !newDeptOpen; deptError = ''"><Plus :size="14" />{{ t('addDepartment') }}</button>
        </div>
      </div>
      <div class="mt-4 inline-flex max-w-full flex-wrap rounded-lg border border-slate-200 bg-slate-50 p-1" role="tablist">
        <button v-for="item in tabs" :key="item.key" type="button" role="tab" :aria-selected="tab === item.key" class="inline-flex items-center gap-2 rounded-md px-4 py-1.5 text-xs font-bold transition-colors" :class="tab === item.key ? 'bg-white text-brand-navy ring-1 ring-slate-200' : 'text-slate-500 hover:text-brand-navy'" @click="tab = item.key">
          <component :is="item.icon" :size="14" />{{ tabLabel(item.key) }}
          <span v-if="item.key !== 'factories'" class="rounded-full px-1.5 text-[10px] tabular-nums" :class="tab === item.key ? 'bg-brand-50' : 'bg-slate-200'">{{ item.key === 'machines' ? machines.length : departments.length }}</span>
        </button>
      </div>
    </header>

    <div v-if="error" class="flex items-start gap-3 rounded-2xl border border-red-200 bg-red-50 p-4 text-sm text-red-800" role="alert"><TriangleAlert :size="18" class="mt-0.5 shrink-0" /><p class="min-w-0 break-words">{{ error }}</p></div>
    <Transition name="page"><p v-if="notice" class="flex items-center gap-2 rounded-2xl border border-emerald-200 bg-emerald-50 p-3 text-sm font-semibold text-emerald-800" role="status"><CircleCheck :size="17" />{{ notice }}</p></Transition>

    <div v-if="loading" class="space-y-3" role="status"><div v-for="i in 6" :key="i" class="skeleton h-14 rounded-2xl"></div></div>

    <!-- MACHINES -->
    <template v-else-if="tab === 'machines'">
      <div class="flex flex-wrap items-center gap-2">
        <label class="relative block w-full sm:w-72">
          <Search :size="15" class="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-slate-400" />
          <input v-model="search" type="search" class="form-control !min-h-10 !ps-9 !text-sm" :placeholder="t('search')" :aria-label="t('search')" />
        </label>
        <select v-model="deptFilter" class="form-control !min-h-10 !w-auto !py-2 !text-sm" :aria-label="t('department')"><option value="">{{ t('allDepartments') }}</option><option v-for="d in visibleDepartments" :key="d.code" :value="d.code">{{ deptName(d.code) }}</option></select>
        <button v-if="search || deptFilter" type="button" class="inline-flex items-center gap-1.5 rounded-lg px-3 py-2 text-xs font-bold text-brand-dark hover:bg-brand-50" @click="search = ''; deptFilter = ''"><X :size="14" /></button>
        <span class="ms-auto text-xs text-slate-500">{{ fill(t('showing'), { n: filteredMachines.length, total: machines.length }) }}</span>
      </div>

      <div v-if="!machines.length" class="rounded-2xl border border-dashed bg-white p-10 text-center text-sm text-slate-500">{{ t('empty') }}</div>
      <div v-else-if="!filteredMachines.length" class="rounded-2xl border border-dashed bg-white p-10 text-center text-sm text-slate-500">{{ t('noMatch') }}</div>
      <div v-else class="surface-card overflow-hidden">
        <div class="table-scroll overflow-x-auto">
          <table class="w-full min-w-[760px] text-start text-sm">
            <thead class="bg-slate-50 text-[11px] text-slate-500">
              <tr><th class="px-5 py-3 text-start font-bold">{{ t('code') }}</th><th class="px-4 py-3 text-start font-bold">{{ t('name') }}</th><th class="px-4 py-3 text-start font-bold">{{ t('department') }}</th><th class="px-4 py-3 text-start font-bold">{{ t('subCategory') }}</th><th class="px-4 py-3 text-start font-bold">{{ t('designSpeed') }}</th><th class="px-5 py-3 text-end font-bold">{{ t('actions') }}</th></tr>
            </thead>
            <tbody>
              <tr v-for="m in filteredMachines" :key="m.id" class="border-t border-slate-100 transition hover:bg-slate-50/70">
                <td class="px-5 py-3"><b class="font-mono text-xs text-brand-navy" dir="ltr">{{ m.code }}</b></td>
                <td class="px-4 py-3 font-semibold text-slate-800">{{ m.name }}</td>
                <td class="px-4 py-3 text-xs text-slate-600">{{ deptName(m.department) }}<small v-if="factory.isMulti" class="block text-[10px] text-slate-400">{{ factoryLabel(m.factory_code) }}</small></td>
                <td class="px-4 py-3 text-xs text-slate-500">{{ m.sub_category || '—' }}</td>
                <td class="px-4 py-3 text-xs tabular-nums text-slate-500">{{ m.design_speed_mpm ?? '—' }}</td>
                <td class="px-5 py-3">
                  <div class="flex justify-end gap-1">
                    <button type="button" class="grid h-8 w-8 place-items-center rounded-lg text-slate-500 hover:bg-brand-50 hover:text-brand-dark" :title="t('edit')" :aria-label="`${t('edit')} ${m.code}`" @click="openEdit(m)"><Pencil :size="15" /></button>
                    <button type="button" class="grid h-8 w-8 place-items-center rounded-lg text-red-500 hover:bg-red-50" :title="t('delete')" :aria-label="`${t('delete')} ${m.code}`" @click="openDelete(m)"><Trash2 :size="15" /></button>
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </template>

    <!-- DEPARTMENTS -->
    <template v-else-if="tab === 'departments'">
      <p class="rounded-2xl border border-sky-200 bg-sky-50 p-4 text-xs leading-5 text-sky-900">{{ t('deptNote') }}</p>
      <form v-if="newDeptOpen" class="surface-card grid gap-3 p-4 md:grid-cols-[1fr_1fr_1fr_1fr_auto] md:items-end" @submit.prevent="addDept">
        <label class="block text-xs font-bold text-slate-600">{{ locale.locale === 'ar' ? 'المصنع' : 'Factory' }}<select v-model="newDept.factory_code" class="form-control mt-1 !min-h-10 !py-2" required data-testid="new-dept-factory"><option v-for="f in factory.factories" :key="f.code" :value="f.code">{{ locale.locale === 'ar' ? f.name_ar : f.name_en }}</option></select><small class="mt-1 block">&nbsp;</small></label>
        <label class="block text-xs font-bold text-slate-600">{{ t('deptCode') }}<input v-model="newDept.code" class="form-control mt-1 !min-h-10 !py-2 font-mono" dir="ltr" maxlength="40" placeholder="packing" /><small class="mt-1 block font-normal text-slate-400">{{ t('deptCodeHint') }}</small></label>
        <label class="block text-xs font-bold text-slate-600">{{ t('nameAr') }}<input v-model="newDept.name_ar" class="form-control mt-1 !min-h-10 !py-2" dir="rtl" maxlength="120" /><small class="mt-1 block">&nbsp;</small></label>
        <label class="block text-xs font-bold text-slate-600">{{ t('nameEn') }}<input v-model="newDept.name_en" class="form-control mt-1 !min-h-10 !py-2" dir="ltr" maxlength="120" /><small class="mt-1 block">&nbsp;</small></label>
        <div class="mb-6 flex gap-2"><button type="button" class="rounded-lg border px-3 py-2 text-xs" @click="newDeptOpen = false">{{ t('cancel') }}</button><button type="submit" class="rounded-lg bg-brand px-3 py-2 text-xs font-bold text-white disabled:opacity-50" :disabled="deptBusy === '__new__'">{{ deptBusy === '__new__' ? t('saving') : t('addDepartment') }}</button></div>
      </form>
      <p v-if="deptError" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ deptError }}</p>
      <div class="surface-card overflow-hidden">
        <div class="table-scroll overflow-x-auto">
          <table class="w-full min-w-[680px] text-sm">
            <thead class="bg-slate-50 text-[11px] text-slate-500"><tr><th class="px-5 py-3 text-start font-bold">{{ t('deptCode') }}</th><th class="px-3 py-3 text-start font-bold">{{ t('nameAr') }}</th><th class="px-3 py-3 text-start font-bold">{{ t('nameEn') }}</th><th class="px-5 py-3 text-end font-bold">{{ t('actions') }}</th></tr></thead>
            <tbody>
              <tr v-for="d in visibleDepartments" :key="d.code" class="border-t border-slate-100 align-middle">
                <td class="px-5 py-2.5"><b class="font-mono text-xs text-brand-navy" dir="ltr">{{ d.code }}</b><small class="block text-[10px] text-slate-400">{{ machineCountByDept[d.code] ?? 0 }} {{ t('machinesCount') }} · {{ factoryLabel(d.factory_code) }}</small></td>
                <td class="px-3 py-2.5"><input v-if="deptDrafts[d.code]" v-model="deptDrafts[d.code].name_ar" class="form-control !min-h-9 !py-1.5 !text-sm" dir="rtl" maxlength="120" :aria-label="`${d.code} ${t('nameAr')}`" /></td>
                <td class="px-3 py-2.5"><input v-if="deptDrafts[d.code]" v-model="deptDrafts[d.code].name_en" class="form-control !min-h-9 !py-1.5 !text-sm" dir="ltr" maxlength="120" :aria-label="`${d.code} ${t('nameEn')}`" /></td>
                <td class="px-5 py-2.5">
                  <div class="flex items-center justify-end gap-2">
                    <span v-if="deptDirty(d)" class="text-[10px] font-semibold text-amber-600">{{ t('unsaved') }}</span>
                    <button v-if="deptDirty(d)" type="button" class="rounded-lg border px-2.5 py-1.5 text-xs" @click="deptDrafts[d.code] = { name_ar: d.name_ar, name_en: d.name_en }">{{ t('reset') }}</button>
                    <button type="button" class="rounded-lg bg-brand px-3 py-1.5 text-xs font-bold text-white disabled:opacity-40" :disabled="!deptDirty(d) || Boolean(deptBusy)" @click="saveDept(d)">{{ deptBusy === d.code ? t('saving') : t('save') }}</button>
                    <button type="button" class="grid h-8 w-8 place-items-center rounded-lg text-red-600 hover:bg-red-50" :aria-label="`${t('delete')} ${d.code}`" @click="removeDept(d)"><Trash2 :size="15" /></button>
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </template>

    <!-- FACTORIES -->
    <template v-else>
      <form class="surface-card grid gap-2 p-4 md:grid-cols-[10rem_1fr_1fr_auto]" @submit.prevent="addFactory"><input v-model="newFactory.code" required pattern="[a-zA-Z][a-zA-Z0-9_]{1,29}" class="form-control !min-h-10 !py-1.5 font-mono !text-sm" dir="ltr" placeholder="fiber" :aria-label="t('code')" /><input v-model="newFactory.name_ar" required maxlength="80" class="form-control !min-h-10 !py-1.5 !text-sm" :placeholder="t('nameAr')" /><input v-model="newFactory.name_en" required maxlength="80" class="form-control !min-h-10 !py-1.5 !text-sm" dir="ltr" :placeholder="t('nameEn')" /><button class="btn-blue justify-center" :disabled="factoryBusy"><Plus :size="15" />{{ locale.locale === 'ar' ? 'مصنع جديد' : 'Add factory' }}</button></form>
      <p v-if="factoryError" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ factoryError }}</p>
      <ul class="surface-card divide-y divide-slate-100"><li v-for="f in factory.factories" :key="f.code" class="grid items-center gap-2 px-4 py-3 md:grid-cols-[10rem_1fr_1fr]"><b class="font-mono text-xs text-brand-navy" dir="ltr">{{ f.code }}</b><input :value="f.name_ar" maxlength="80" class="form-control !min-h-9 !py-1 !text-sm" :aria-label="`${f.code} ${t('nameAr')}`" @change="renameFactory(f.code, { name_ar: ($event.target as HTMLInputElement).value.trim() })" /><input :value="f.name_en" maxlength="80" class="form-control !min-h-9 !py-1 !text-sm" dir="ltr" :aria-label="`${f.code} ${t('nameEn')}`" @change="renameFactory(f.code, { name_en: ($event.target as HTMLInputElement).value.trim() })" /></li></ul>
    </template>

    <!-- machine dialog -->
    <div v-if="machineDialog" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="machineDialog = null">
      <form role="dialog" aria-modal="true" aria-labelledby="machine-dialog-title" class="max-h-[92vh] w-full min-w-0 max-w-xl overflow-y-auto rounded-2xl bg-white p-6 shadow-xl" @submit.prevent="submitMachine">
        <div class="mb-5 flex items-center justify-between gap-3"><h2 id="machine-dialog-title" class="text-xl font-bold">{{ machineDialog.mode === 'create' ? t('addMachine') : t('editMachine') }}</h2><button type="button" class="rounded-lg px-3 py-1 text-slate-500 hover:bg-slate-100" :aria-label="t('close')" @click="machineDialog = null">×</button></div>
        <div class="grid gap-4 sm:grid-cols-2">
          <label class="block text-sm font-medium">{{ t('code') }}<input v-model="form.code" class="form-control mt-1 font-mono" dir="ltr" maxlength="40" required :disabled="machineDialog.mode === 'edit'" placeholder="DR05" autocomplete="off" /></label>
          <label class="block text-sm font-medium">{{ t('department') }}<select v-model="form.department" class="form-control mt-1" required><option value="" disabled>—</option><option v-for="d in visibleDepartments" :key="d.code" :value="d.code">{{ deptName(d.code) }}</option></select></label>
          <p class="-mt-2 text-[11px] text-slate-400 sm:col-span-2">{{ t('codeHint') }}</p>
          <label class="block text-sm font-medium sm:col-span-2">{{ t('name') }}<input v-model="form.name" class="form-control mt-1" maxlength="120" required autocomplete="off" /></label>
          <label class="block text-sm font-medium">{{ t('subCategory') }} <small class="text-slate-400">({{ t('optional') }})</small><input v-model="form.sub_category" class="form-control mt-1" maxlength="120" /></label>
          <label class="block text-sm font-medium">{{ t('designSpeed') }} <small class="text-slate-400">({{ t('optional') }})</small><input v-model="form.design_speed_mpm" type="number" min="0" step="any" class="form-control mt-1" dir="ltr" /></label>
        </div>
        <p v-if="dialogError" class="mt-4 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ dialogError }}</p>
        <div class="mt-6 flex justify-end gap-2"><button type="button" class="rounded-lg border px-4 py-2 text-sm" @click="machineDialog = null">{{ t('cancel') }}</button><button type="submit" :disabled="busy" class="rounded-lg bg-brand px-4 py-2 text-sm font-semibold text-white disabled:opacity-50">{{ busy ? t('saving') : t('save') }}</button></div>
      </form>
    </div>

    <!-- delete confirm -->
    <div v-if="deleteTarget" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="deleteTarget = null">
      <section role="alertdialog" aria-modal="true" aria-labelledby="delete-dialog-title" class="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl">
        <h2 id="delete-dialog-title" class="text-xl font-bold">{{ t('confirmDeleteTitle') }}</h2>
        <p class="mt-3 text-sm text-slate-600">{{ fill(t('confirmDelete'), { name: `${deleteTarget.code} — ${deleteTarget.name}` }) }}</p>
        <p v-if="deleteError" class="mt-4 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ deleteError }}</p>
        <div class="mt-6 flex justify-end gap-2"><button type="button" class="rounded-lg border px-4 py-2 text-sm" @click="deleteTarget = null">{{ t('cancel') }}</button><button type="button" :disabled="busy" class="rounded-lg bg-red-600 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50" @click="submitDelete">{{ busy ? t('saving') : t('delete') }}</button></div>
      </section>
    </div>
  </section>
</template>
