<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { supabase } from '../api/supabase'
import { useAuthStore } from '../stores/auth'
import { useDeptScopeStore } from '../stores/deptScope'
import type { Machine } from '../stores/liveMonitoring'
import { buildChronology, calculateShiftMinutes, downtimeCategories, downtimeCategoryLabel, formatCairoDate } from '../lib/downtime'
import { isProductionScoped, SUPERVISOR_ROLES } from '../lib/roles'
import { useLocaleStore } from '../stores/locale'
import { ClipboardList, Clock3, Factory, FileText, Hourglass, Search, Siren, Wrench } from 'lucide-vue-next'
import StatTile from '../components/StatTile.vue'
import { createLiveRefresh } from '../lib/liveRefresh'
import { safeRandomUUID } from '../lib/uuid'

type Downtime = { id: string; machine_id: string; category: string | null; reason: string; is_maintenance_requested: boolean; comments: string | null; started_at: string; ended_at: string | null; work_order_id: string | null }
const auth = useAuthStore()
const deptScope = useDeptScopeStore()
const locale = useLocaleStore()
const t = locale.t
const route = useRoute()
const logs = ref<Downtime[]>([])
const machines = ref<Machine[]>([])
const loading = ref(true)
const saving = ref(false)
const error = ref('')
const notice = ref('')
const now = ref(Date.now())
const form = ref({ machineId: String(route.query.machine ?? ''), category: 'processSetup', reason: '', comments: '', maintenanceRequested: false })
const role = computed(() => auth.role.toUpperCase())
const canCreate = computed(() => (SUPERVISOR_ROLES as readonly string[]).includes(role.value))
const canClose = computed(() => (SUPERVISOR_ROLES as readonly string[]).includes(role.value))
const visibleMachines = computed(() => {
  if (isProductionScoped(role.value) && auth.department) {
    return machines.value.filter((m) => m.department === auth.department)
  }
  return machines.value
})
const machineDept = (machineId: string) => machines.value.find((m) => m.id === machineId)?.department
const scopedLogs = computed(() => deptScope.filterItems(logs.value, (log) => machineDept(log.machine_id)))
const sortedLogs = computed(() => [...scopedLogs.value].sort((a, b) => new Date(b.started_at).getTime() - new Date(a.started_at).getTime()))

type HistoryFilter = 'all' | 'active' | 'closed'
const historyFilter = ref<HistoryFilter>('all')
const search = ref('')
// "Today" follows the browser clock; `now` ticks every 30s so it also rolls over at midnight.
const summary = computed(() => {
  const nowMs = now.value
  const day = new Date(nowMs); day.setHours(0, 0, 0, 0)
  const since = day.getTime()
  let active = 0; let awaiting = 0; let started = 0; let minutes = 0
  for (const log of scopedLogs.value) {
    const start = new Date(log.started_at).getTime()
    const end = log.ended_at ? new Date(log.ended_at).getTime() : nowMs
    if (!log.ended_at) { active += 1; if (log.is_maintenance_requested) awaiting += 1 }
    if (start >= since) started += 1
    const overlap = Math.min(end, nowMs) - Math.max(start, since)
    if (overlap > 0) minutes += overlap / 60000
  }
  return { active, awaiting, started, minutes: Math.round(minutes) }
})
const tiles = computed(() => [
  { key: 'active', label: t('downtime.tileActive'), value: summary.value.active, tone: 'red', icon: Siren, hint: '' },
  { key: 'today', label: t('downtime.tileToday'), value: summary.value.started, tone: 'brand', icon: ClipboardList, hint: '' },
  { key: 'minutes', label: t('downtime.tileMinutes'), value: minutesLabel(summary.value.minutes), tone: 'amber', icon: Hourglass, hint: t('downtime.tileMinutesHint') },
  { key: 'maintenance', label: t('downtime.tileMaintenance'), value: summary.value.awaiting, tone: 'violet', icon: Wrench, hint: '' },
] as const)
const historyChips = computed(() => [
  { key: 'all' as const, label: t('downtime.filterAll'), count: scopedLogs.value.length },
  { key: 'active' as const, label: t('downtime.active'), count: summary.value.active },
  { key: 'closed' as const, label: t('downtime.closed'), count: scopedLogs.value.length - summary.value.active },
])
const visibleLogs = computed(() => {
  const query = search.value.trim().toLowerCase()
  return sortedLogs.value.filter((log) =>
    (historyFilter.value === 'all' || (historyFilter.value === 'active' ? !log.ended_at : Boolean(log.ended_at)))
    && (!query || `${machineInfo(log.machine_id)} ${log.reason} ${categoryName(log.category)}`.toLowerCase().includes(query)))
})

function canCloseLog(log: Downtime): boolean {
  if (!canClose.value) return false
  if (isProductionScoped(role.value)) {
    if (!auth.department) return false
    const machine = machines.value.find((m) => m.id === log.machine_id)
    return machine ? machine.department === auth.department : false
  }
  return true
}

function formatRpcError(cause: unknown, fallbackKey: string): string {
  if (!cause) return t(fallbackKey)
  const err = cause as { code?: string; message?: string }
  if (err.code === '42501' || (typeof err.message === 'string' && (err.message.includes('42501') || err.message.toUpperCase().includes('FORBIDDEN') || err.message.toUpperCase().includes('UNAUTHORIZED')))) {
    return t('downtime.permissionDenied')
  }
  if (typeof err.message === 'string' && err.message.trim()) {
    return err.message
  }
  return t(fallbackKey)
}
const liveRefresh = createLiveRefresh(refresh)
let channel: RealtimeChannel | null = null
let timer: ReturnType<typeof setInterval> | null = null

async function refresh() {
  if (!supabase) { error.value = t('workOrders.supabaseMissing'); loading.value = false; return }
  const [logResult, machineResult] = await Promise.all([
    supabase.from('downtime_logs').select('id,machine_id,category,reason,is_maintenance_requested,comments,started_at,ended_at,work_order_id').order('started_at', { ascending: false }).limit(500),
    supabase.from('v_machine_status_live').select('*').order('code'),
  ])
  if (logResult.error) error.value = logResult.error.message
  else { logs.value = (logResult.data ?? []) as Downtime[]; error.value = '' }
  if (machineResult.error) error.value ||= machineResult.error.message
  else {
    machines.value = (machineResult.data ?? []) as Machine[]
    if (visibleMachines.value.length && (!form.value.machineId || !visibleMachines.value.some((m) => m.id === form.value.machineId))) form.value.machineId = visibleMachines.value[0].id
  }
  loading.value = false
}

async function createDowntime() {
  if (!supabase || !canCreate.value || !form.value.machineId || !form.value.reason.trim()) return
  saving.value = true; error.value = ''; notice.value = ''
  try {
    const { error: rpcError } = await supabase.rpc('rpc_create_downtime_log', {
      p_id: safeRandomUUID(), p_machine_id: form.value.machineId, p_category: form.value.category,
      p_reason: form.value.reason.trim(), p_is_maintenance_requested: form.value.maintenanceRequested,
      p_work_order_id: null, p_comments: form.value.comments.trim() || null,
      p_start_chronology: buildChronology(), p_shift_minutes: {},
    })
    if (rpcError) throw rpcError
    notice.value = t('downtime.saved')
    form.value.reason = ''; form.value.comments = ''; form.value.maintenanceRequested = false
    await refresh()
  } catch (cause) { error.value = formatRpcError(cause, 'downtime.saveError') }
  finally { saving.value = false }
}

async function closeDowntime(log: Downtime) {
  if (!supabase || !canCloseLog(log) || log.ended_at) return
  saving.value = true; error.value = ''; notice.value = ''
  const endedAt = new Date()
  try {
    const { error: rpcError } = await supabase.rpc('rpc_close_downtime_log', {
      p_id: log.id, p_end_chronology: buildChronology(endedAt), p_shift_minutes: calculateShiftMinutes(log.started_at, endedAt),
    })
    if (rpcError) throw rpcError
    notice.value = t('downtime.closedSuccess')
    await refresh()
  } catch (cause) { error.value = formatRpcError(cause, 'downtime.closeError') }
  finally { saving.value = false }
}

function machineInfo(id: string) {
  const machine = machines.value.find((item) => item.id === id)
  return machine ? `${machine.code} · ${machine.name} · ${t(`downtime.departments.${machine.department}`)}` : id
}
function minutesLabel(total: number) {
  const hours = Math.floor(total / 60)
  const days = Math.floor(hours / 24)
  if (days) return `${days} ${t('downtime.day')} ${t('downtime.and')} ${hours % 24} ${t('downtime.hour')}`
  if (hours) return `${hours} ${t('downtime.hour')} ${t('downtime.and')} ${total % 60} ${t('downtime.min')}`
  return `${total} ${t('downtime.min')}`
}
function duration(startedAt: string, endedAt: string | null) {
  const end = endedAt ? new Date(endedAt).getTime() : now.value
  return minutesLabel(Math.max(0, Math.floor((end - new Date(startedAt).getTime()) / 60000)))
}

function categoryName(value: string | null) { return downtimeCategoryLabel(value, locale.locale) }

onMounted(() => {
  void refresh()
  timer = setInterval(() => { now.value = Date.now() }, 30000)
  if (supabase) channel = supabase.channel('web-downtime-live')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'downtime_logs' }, () => liveRefresh.request())
    .on('postgres_changes', { event: '*', schema: 'public', table: 'machines' }, () => liveRefresh.request())
    .subscribe()
})
onUnmounted(() => { liveRefresh.dispose(); if (timer) clearInterval(timer); if (supabase && channel) void supabase.removeChannel(channel) })
</script>

<template>
  <div :dir="locale.direction" :lang="locale.locale">
    <div class="page-hero enter"><div><h1 class="text-2xl font-extrabold md:text-3xl">{{ t('downtime.title') }}</h1><p class="mt-1 text-sm text-white/60">{{ t('downtime.subtitle') }}</p></div></div>
    <div v-if="!loading" class="mb-6 grid grid-cols-2 gap-3 lg:grid-cols-4">
<StatTile v-for="(tile, i) in tiles" :key="tile.key" :label="tile.label" :value="tile.value" :tone="tile.tone" :icon="tile.icon" :hint="tile.hint || undefined" :style="{ '--d': `${i * 60}ms` }" />
</div>
<p v-if="error" class="mb-4 rounded-lg bg-red-50 p-4 text-red-700" role="alert">{{ error }}</p>
    <p v-if="notice" class="mb-4 rounded-lg bg-emerald-50 p-4 text-emerald-800" role="status">{{ notice }}</p>
    <form v-if="canCreate" class="surface-card mb-7 overflow-hidden p-0" @submit.prevent="createDowntime">
      <div class="flex items-center gap-3 border-b border-slate-100 bg-gradient-to-l from-accent-50/80 to-white px-5 py-4 md:px-7"><span class="grid h-11 w-11 place-items-center rounded-xl bg-brand text-white shadow-lg shadow-brand-navy/15"><ClipboardList :size="21" /></span><div><h2 class="text-lg font-extrabold text-brand-navy">{{ t('downtime.formTitle') }}</h2><p class="mt-0.5 text-xs text-slate-500">{{ t('downtime.subtitle') }}</p></div></div>
      <div class="grid gap-x-5 gap-y-4 p-5 md:grid-cols-2 md:p-7 xl:grid-cols-3">
        <label class="block text-sm font-bold text-slate-700"><span class="flex items-center gap-2"><Factory :size="15" class="text-brand-dark" />{{ t('downtime.machine') }} <b class="text-red-500">*</b></span><select v-model="form.machineId" required class="form-control mt-2" :aria-label="t('downtime.machine')"><option value="" disabled>{{ t('downtime.machinePlaceholder') }}</option><option v-for="machine in visibleMachines" :key="machine.id" :value="machine.id">{{ machine.code }} · {{ machine.name }}</option></select><small v-if="!visibleMachines.length" class="mt-1 block font-normal text-amber-700">{{ t('downtime.noMachines') }}</small></label>
        <label class="block text-sm font-bold text-slate-700"><span class="flex items-center gap-2"><Wrench :size="15" class="text-brand-dark" />{{ t('downtime.category') }} <b class="text-red-500">*</b></span><select v-model="form.category" required class="form-control mt-2" :aria-label="t('downtime.category')"><option v-for="category in downtimeCategories" :key="category.value" :value="category.value">{{ locale.locale === 'ar' ? category.label : category.labelEn }}</option></select></label>
        <label class="block text-sm font-bold text-slate-700 xl:col-span-1"><span class="flex items-center gap-2"><Clock3 :size="15" class="text-brand-dark" />{{ t('downtime.reason') }} <b class="text-red-500">*</b></span><input v-model="form.reason" required maxlength="500" class="form-control mt-2" :placeholder="t('downtime.reasonPlaceholder')" /></label>
        <label class="block text-sm font-bold text-slate-700 md:col-span-2"><span class="flex items-center gap-2"><FileText :size="15" class="text-brand-dark" />{{ t('downtime.comments') }}</span><textarea v-model="form.comments" rows="3" maxlength="2000" class="form-control mt-2 resize-y" :placeholder="t('downtime.commentsPlaceholder')" /></label>
        <label class="flex cursor-pointer items-center gap-3 rounded-xl border border-amber-200 bg-amber-50/70 px-4 py-3 text-sm font-semibold text-amber-950 transition hover:border-amber-300 hover:bg-amber-50"><input v-model="form.maintenanceRequested" type="checkbox" class="h-4 w-4 rounded border-amber-400 text-brand focus:ring-brand" /><span>{{ t('downtime.maintenance') }}</span></label>
        <div class="flex items-center justify-end md:col-span-2 xl:col-span-2"><button :disabled="saving || !visibleMachines.length" class="inline-flex min-h-11 items-center justify-center gap-2 rounded-xl bg-brand px-6 py-2.5 font-extrabold text-white shadow-md shadow-brand-navy/15 transition hover:-translate-y-0.5 hover:bg-brand-dark disabled:cursor-not-allowed disabled:opacity-50">{{ saving ? t('downtime.submitting') : t('downtime.submit') }}</button></div>
      </div>
    </form>
    <p v-else class="mb-7 rounded-xl border border-blue-100 bg-blue-50 p-4 text-sm text-blue-900">{{ t('downtime.noPermission') }}</p>
    <div class="mb-3 flex flex-wrap items-center justify-between gap-3">
<h2 class="flex items-center gap-2 text-lg font-extrabold text-brand-navy"><Clock3 :size="18" class="text-brand-dark" />{{ t('downtime.history') }}</h2>
<div class="flex flex-wrap items-center gap-2">
<button v-for="chip in historyChips" :key="chip.key" type="button" class="chip" :class="{ 'is-on': historyFilter === chip.key }" :aria-pressed="historyFilter === chip.key" @click="historyFilter = chip.key">{{ chip.label }}<b>{{ chip.count }}</b></button>
<label class="relative block w-full sm:w-56"><Search :size="15" class="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-slate-400" /><input v-model="search" type="search" class="form-control !min-h-10 !ps-9 !text-sm" :placeholder="t('downtime.searchPlaceholder')" :aria-label="t('downtime.searchPlaceholder')" /></label>
</div>
</div>
    <div v-if="loading" class="text-slate-500" role="status">{{ locale.locale === 'ar' ? 'جارٍ تحميل سجل التوقفات…' : 'Loading downtime records…' }}</div>
    <div v-else-if="!sortedLogs.length" class="rounded-xl border border-dashed bg-white p-10 text-center text-slate-500">{{ t('downtime.noLogs') }}</div>
    <div v-else-if="!visibleLogs.length" class="rounded-xl border border-dashed bg-white p-10 text-center text-slate-500">{{ t('downtime.noMatch') }}</div>
<div v-else class="overflow-x-auto panel shadow-sm"><table class="w-full min-w-[850px] text-sm" :class="locale.direction === 'rtl' ? 'text-right' : 'text-left'"><thead class="bg-slate-50 text-slate-600"><tr><th class="p-3">{{ t('downtime.machineDepartment') }}</th><th class="p-3">{{ t('downtime.cause') }}</th><th class="p-3">{{ t('downtime.start') }}</th><th class="p-3">{{ t('downtime.duration') }}</th><th class="p-3">{{ t('downtime.status') }}</th><th class="p-3">{{ t('downtime.action') }}</th></tr></thead><tbody><tr v-for="log in visibleLogs" :key="log.id" class="border-t" :class="log.ended_at ? '' : 'bg-red-50/50'"><td class="p-3 font-semibold">{{ machineInfo(log.machine_id) }} <span v-if="deptScope.isOtherDept(machineDept(log.machine_id))" class="ms-1.5 rounded-full bg-amber-100 px-2 py-0.5 text-[10px] font-bold text-amber-800">{{ t('deptScope.otherDeptBadge') }}</span></td><td class="max-w-xs p-3"><p>{{ categoryName(log.category) }}</p><p class="mt-1 text-xs text-slate-500">{{ log.reason || '—' }}</p><p v-if="log.is_maintenance_requested" class="mt-1 text-xs text-amber-700">{{ t('downtime.maintenanceNeeded') }}</p></td><td class="p-3">{{ formatCairoDate(log.started_at, locale.locale) }}</td><td class="p-3 tabular-nums" :class="log.ended_at ? '' : 'font-bold text-red-700'">{{ duration(log.started_at, log.ended_at) }}</td><td class="p-3"><span class="rounded-full px-3 py-1 text-xs font-semibold" :class="log.ended_at ? 'bg-slate-100 text-slate-600' : 'bg-red-100 text-red-800'">{{ log.ended_at ? t('downtime.closed') : t('downtime.active') }}</span></td><td class="p-3"><button v-if="!log.ended_at && canCloseLog(log)" :disabled="saving" class="rounded-lg bg-brand px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-50" @click="closeDowntime(log)">{{ t('downtime.close') }}</button><span v-else-if="!log.ended_at" class="text-xs text-slate-400">{{ t('downtime.noPermissionClose') }}</span><span v-else class="text-xs text-slate-400">—</span></td></tr></tbody></table></div>
  </div>
</template>
