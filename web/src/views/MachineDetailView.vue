<script setup lang="ts">
import { computed, onUnmounted, ref, watch } from 'vue'
import { RouterLink, useRoute } from 'vue-router'
import { ArrowLeft, ArrowRight, ChevronLeft, ChevronRight, Plus, TriangleAlert } from 'lucide-vue-next'
import { useLocaleStore } from '../stores/locale'
import { useDeptScopeStore } from '../stores/deptScope'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { liveChannel, supabase } from '../api/supabase'
import StatusBadge from '../components/StatusBadge.vue'
import type { Machine } from '../stores/liveMonitoring'
import { departmentLabel, fetchMachinePeriodReport, formatDateTime, priorityInfo, relativeTime, statusClass, statusLabel, type MachinePeriodReport, typeLabel } from '../lib/workOrders'
import { computePresetRange } from '../lib/breakdownReport'
import { formatMtbfHours, formatMttrMinutes } from '../lib/dashboard'
import { downtimeCategoryLabel, formatCairoDate } from '../lib/downtime'
import { createLiveRefresh } from '../lib/liveRefresh'

type Downtime = { id: string; category: string | null; reason: string; started_at: string; ended_at: string | null; shift_minutes: Record<string, number> | null; work_order_id: string | null }
type BomItem = { id: string; quantity_per_machine: number; part: { id: string; part_code: string; name: string; unit: string; quantity_on_hand: number; reorder_level: number } | null }
const route = useRoute()
const locale = useLocaleStore()
const deptScope = useDeptScopeStore()
const t = locale.t
const machine = ref<Machine | null>(null)
const downtime = ref<Downtime[]>([])
const bom = ref<BomItem[]>([])
const periodReport = ref<MachinePeriodReport | null>(null)
const periodLoading = ref(false)
const openBreakdowns = ref<{ id: string; code: string; title: string; status: string; created_at: string }[]>([])
const initialMonthly = computePresetRange('monthly')
const periodFrom = ref(initialMonthly.fromDate)
const periodTo = ref(initialMonthly.toDate)
const loading = ref(true)
const error = ref('')
const machineId = computed(() => decodeURIComponent(String(route.params.id ?? '')))
const isUuid = computed(() => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(machineId.value))
const liveRefresh = createLiveRefresh(refresh)
let channel: RealtimeChannel | null = null

async function refresh() {
  if (!supabase) { error.value = t('machineDetail.supabaseMissing'); loading.value = false; return }
  const queryField = isUuid.value ? 'id' : 'code'
  const [machineResult, machineDbResult] = await Promise.all([
    supabase.from('v_machine_status_live').select('*').eq(queryField, machineId.value).maybeSingle(),
    supabase.from('machines').select('id,code').eq(queryField, machineId.value).maybeSingle(),
  ])
  if (machineResult.error) error.value = `${t('machineDetail.errMachine')}: ${machineResult.error.message}`
  else if (!machineResult.data) error.value = t('machineDetail.notFound')
  else { machine.value = machineResult.data as Machine; error.value = '' }
  if (machineDbResult.error) error.value ||= `${t('machineDetail.errId')}: ${machineDbResult.error.message}`
  const dbMachineId = machineDbResult.data?.id ?? (isUuid.value ? machineId.value : machine.value?.id ?? machineId.value)
  const [openResult, downtimeResult, bomResult] = await Promise.all([
    supabase.from('work_orders').select('id,code,title,status,created_at').eq('machine_id', dbMachineId).eq('type', 'breakdown').in('status', ['open', 'assigned', 'inProgress', 'pendingParts', 'completed', 'verified']).order('created_at', { ascending: false }),
    supabase.from('downtime_logs').select('id,category,reason,started_at,ended_at,shift_minutes,work_order_id').eq('machine_id', dbMachineId).order('started_at', { ascending: false }).limit(20),
    supabase.from('machine_bom').select('id,machine_id,quantity_per_machine,spare_part_id'),
  ])
  if (!openResult.error) openBreakdowns.value = openResult.data ?? []
  if (downtimeResult.error) error.value ||= `${t('machineDetail.errDowntime')}: ${downtimeResult.error.message}`
  else downtime.value = downtimeResult.data ?? []
  if (bomResult.error) error.value ||= `${t('machineDetail.errBom')}: ${bomResult.error.message}`
  else {
    const rows = (bomResult.data ?? []).filter((row) => row.machine_id === dbMachineId || row.machine_id === machineId.value)
    const ids = rows.map((row) => row.spare_part_id)
    const partsResult = ids.length ? await supabase.from('spare_parts').select('id,part_code,name,unit,quantity_on_hand,reorder_level').in('id', ids) : { data: [], error: null }
    if (partsResult.error) error.value ||= `${t('machineDetail.errParts')}: ${partsResult.error.message}`
    const parts = new Map((partsResult.data ?? []).map((part) => [part.id, part]))
    bom.value = rows.map((row) => ({ id: row.id, quantity_per_machine: row.quantity_per_machine, part: parts.get(row.spare_part_id) ?? null }))
  }
  loading.value = false
  await loadPeriodReport(dbMachineId)
}

async function loadPeriodReport(targetId?: string) {
  const id = targetId ?? machine.value?.id ?? machineId.value
  if (!id || !periodFrom.value || !periodTo.value) return
  periodLoading.value = true
  try {
    const fromDate = new Date(`${periodFrom.value}T00:00:00`)
    const toDate = new Date(`${periodTo.value}T00:00:00`)
    toDate.setDate(toDate.getDate() + 1)
    periodReport.value = await fetchMachinePeriodReport(id, fromDate, toDate)
  } catch (cause) {
    error.value ||= cause instanceof Error ? cause.message : String(cause)
  } finally {
    periodLoading.value = false
  }
}

watch(machineId, async (newVal, oldVal) => {
  if (oldVal && supabase && channel) {
    await supabase.removeChannel(channel)
    channel = null
  }
  if (!newVal) return
  await refresh()
  if (supabase) {
    channel = liveChannel(`machine-detail-${newVal}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'machines' }, () => liveRefresh.request())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'downtime_logs' }, () => liveRefresh.request())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'work_orders' }, () => liveRefresh.request())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'machine_bom' }, () => liveRefresh.request())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'spare_parts' }, () => liveRefresh.request())
      .subscribe()
  }
}, { immediate: true })

onUnmounted(() => { liveRefresh.dispose(); if (supabase && channel) void supabase.removeChannel(channel) })
</script>

<template>
  <div>
    <RouterLink to="/plant-floor" class="inline-flex items-center gap-2 rounded-lg px-2 py-1 text-sm font-semibold text-brand-dark transition-colors hover:bg-brand-50"><component :is="locale.direction === 'rtl' ? ArrowRight : ArrowLeft" :size="16" />{{ t('machineDetail.back') }}</RouterLink>
    <p v-if="loading" class="mt-5 text-slate-500">{{ t('machineDetail.loading') }}</p>
    <div v-else-if="error" class="mt-5 rounded-xl bg-red-50 p-4 text-red-700">{{ error }}</div>
    <template v-else-if="machine">
      <header class="page-head mt-4 !items-start">
        <div>
          <p class="text-sm font-semibold text-slate-500">{{ departmentLabel(machine.department, locale.locale) }}</p>
          <h1 class="mt-1">{{ machine.code }} · {{ machine.name }}</h1>
          <p class="sub">{{ machine.sub_category || t('machineDetail.noSub') }}</p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <StatusBadge :status="machine.status" />
          <RouterLink v-if="deptScope.canActOnDept(machine.department)" :to="`/work-orders/new?machine=${encodeURIComponent(machine.id)}`" class="btn-primary"><Plus :size="15" />{{ t('nav.reportBreakdown') }}</RouterLink>
          <RouterLink :to="`/machines/qr-print?codes=${encodeURIComponent(machine.code)}`" class="btn-outline">{{ t('qrPrint.printSingleBtn') }}</RouterLink>
        </div>
      </header>
      <RouterLink v-for="wo in openBreakdowns" :key="wo.id" :to="`/work-orders/${wo.id}`" class="open-breakdown" data-testid="open-breakdown">
        <TriangleAlert :size="20" class="shrink-0 text-red-600" />
        <span class="min-w-0 flex-1"><b class="block truncate text-sm text-red-900"><bdi>{{ wo.title }}</bdi></b><span class="text-xs text-red-800"><b dir="ltr">{{ wo.code }}</b> · {{ relativeTime(wo.created_at, locale.locale) }}</span></span>
        <span class="shrink-0 rounded-full px-2.5 py-0.5 text-xs font-bold" :class="statusClass(wo.status)">{{ statusLabel(wo.status, locale.locale) }}</span>
        <component :is="locale.direction === 'rtl' ? ChevronLeft : ChevronRight" :size="16" class="shrink-0 text-red-700" />
      </RouterLink>
      <section class="grid grid-cols-2 gap-3 sm:grid-cols-3">
        <div class="stat-tile"><p class="text-xs text-slate-500">{{ t('machineDetail.speed') }}</p><p class="mt-1 text-xl font-bold">{{ machine.current_speed_mpm ?? 0 }} <span class="text-sm font-normal">{{ t('machineDetail.unitSpeed') }}</span></p></div>
        <div class="stat-tile"><p class="text-xs text-slate-500">{{ t('machineDetail.produced') }}</p><p class="mt-1 text-xl font-bold">{{ Number(machine.total_meters_produced ?? 0).toLocaleString(locale.locale === 'ar' ? 'ar-EG' : 'en-US') }} <span class="text-sm font-normal">{{ t('machineDetail.unitMeters') }}</span></p></div>
        <div class="stat-tile col-span-2 sm:col-span-1"><p class="text-xs text-slate-500">{{ t('machineDetail.lastMaintenance') }}</p><p class="mt-1 font-semibold">{{ formatDateTime(machine.last_maintenance_at, locale.locale) }}</p></div>
      </section>
      <section class="mt-4 panel p-4 sm:p-5">
        <div class="mb-4 flex flex-wrap items-end justify-between gap-3">
          <div>
            <h2 class="text-lg font-bold text-brand-navy">{{ t('machineDetail.periodHistoryTitle') }}</h2>
            <p class="text-xs text-slate-500">{{ t('machineDetail.periodHistorySubtitle') }}</p>
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <input v-model="periodFrom" type="date" class="rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs" />
            <span class="text-xs text-slate-400">→</span>
            <input v-model="periodTo" type="date" class="rounded-lg border border-slate-300 px-2.5 py-1.5 text-xs" />
            <button type="button" class="rounded-lg bg-brand px-3 py-1.5 text-xs font-bold text-white hover:bg-brand-dark" @click="loadPeriodReport()">{{ t('machineDetail.applyPeriod') }}</button>
          </div>
        </div>
        <div v-if="periodLoading" class="text-sm text-slate-500">{{ t('machineDetail.loading') }}</div>
        <template v-else-if="periodReport">
          <div class="mb-5 grid grid-cols-2 gap-3 lg:grid-cols-5">
            <div class="rounded-xl bg-slate-50 p-3"><p class="text-xs text-slate-500">{{ t('machineDetail.periodTotalWos') }}</p><p class="mt-1 text-xl font-extrabold text-brand-navy">{{ periodReport.total_work_orders }}</p></div>
            <div class="rounded-xl bg-slate-50 p-3"><p class="text-xs text-slate-500">{{ t('machineDetail.periodBreakdowns') }}</p><p class="mt-1 text-xl font-extrabold text-red-700">{{ periodReport.breakdown_count }}</p></div>
            <div class="rounded-xl bg-slate-50 p-3"><p class="text-xs text-slate-500">MTBF</p><p class="mt-1 text-xl font-extrabold text-brand-navy" dir="ltr">{{ formatMtbfHours(periodReport.mtbf_hours, locale.locale) }}</p></div>
            <div class="rounded-xl bg-slate-50 p-3"><p class="text-xs text-slate-500">MTTR</p><p class="mt-1 text-xl font-extrabold text-brand-navy" dir="ltr">{{ formatMttrMinutes(periodReport.mttr_minutes, locale.locale) }}</p></div>
            <div class="rounded-xl bg-slate-50 p-3"><p class="text-xs text-slate-500">{{ t('machineDetail.periodDowntime') }}</p><p class="mt-1 text-xl font-extrabold text-slate-800">{{ periodReport.total_downtime_minutes }} {{ t('downtime.min') }}</p></div>
          </div>
          <div v-if="!periodReport.work_orders.length" class="rounded-lg border border-dashed p-5 text-center text-sm text-slate-500">{{ t('machineDetail.noPeriodWos') }}</div>
          <ul v-else class="divide-y divide-slate-100 rounded-xl border border-slate-200">
            <li v-for="wo in periodReport.work_orders" :key="wo.id">
              <RouterLink :to="`/work-orders/${wo.id}`" class="wo-line">
                <span class="min-w-0">
                  <span class="block truncate text-sm font-bold text-brand-navy" dir="auto">{{ wo.title }}</span>
                  <span class="mt-0.5 block text-xs text-slate-500">{{ typeLabel(wo.type, locale.locale) }} · {{ formatDateTime(wo.created_at, locale.locale) }}<template v-if="wo.downtime_minutes !== null"> · {{ wo.downtime_minutes }} {{ t('downtime.min') }}</template></span>
                  <span v-if="wo.root_cause" class="mt-0.5 block truncate text-xs text-slate-600" dir="auto">{{ t('workOrders.root') }}: {{ wo.root_cause }}</span>
                </span>
                <span class="flex shrink-0 flex-wrap items-center justify-end gap-1.5">
                  <span class="hidden rounded-full px-2 py-0.5 text-[11px] font-bold sm:inline" :class="priorityInfo(wo.priority, locale.locale).className">{{ priorityInfo(wo.priority, locale.locale).label }}</span>
                  <span class="rounded-full px-2 py-0.5 text-[11px] font-bold" :class="statusClass(wo.status)">{{ statusLabel(wo.status, locale.locale) }}</span>
                  <component :is="locale.direction === 'rtl' ? ChevronLeft : ChevronRight" :size="16" class="text-slate-400" />
                </span>
              </RouterLink>
            </li>
          </ul>
        </template>
      </section>
      <section class="mt-4 grid gap-4" :class="downtime.length ? 'xl:grid-cols-2' : ''"><div v-if="downtime.length" class="panel p-5"><div class="mb-4"><h2 class="text-lg font-bold">{{ t('machineDetail.downtimeLog') }}</h2></div><div class="space-y-3"><article v-for="entry in downtime" :key="entry.id" class="rounded-lg bg-slate-50 p-3 transition hover:bg-brand-50"><div class="flex justify-between gap-3"><p class="font-semibold">{{ downtimeCategoryLabel(entry.category, locale.locale) }}</p><span :class="entry.ended_at ? 'text-slate-500' : 'text-red-700'" class="text-xs">{{ entry.ended_at ? t('machineDetail.closed') : t('machineDetail.active') }}</span></div><p class="mt-1 text-sm">{{ entry.reason || t('machineDetail.noDesc') }}</p><p class="mt-1 text-xs text-slate-500">{{ formatCairoDate(entry.started_at, locale.locale) }}<template v-if="entry.ended_at"> — {{ formatCairoDate(entry.ended_at, locale.locale) }}</template></p></article></div></div><div class="panel p-5"><h2 class="mb-4 text-lg font-bold">{{ t('machineDetail.bom') }}</h2><div v-if="!bom.length" class="text-sm text-slate-500">{{ t('machineDetail.noBom') }}</div><div v-else class="space-y-3"><article v-for="item in bom" :key="item.id" class="flex items-center justify-between gap-3 rounded-lg bg-slate-50 p-3 transition hover:bg-brand-50"><div><p class="font-semibold">{{ item.part?.name ?? t('machineDetail.partUnavailable') }}</p><p class="text-xs text-slate-500">{{ item.part?.part_code ?? '—' }} · {{ t('machineDetail.required') }} {{ item.quantity_per_machine }} {{ item.part?.unit ?? '' }}</p></div><span class="text-sm" :class="(item.part?.quantity_on_hand ?? 0) <= (item.part?.reorder_level ?? 0) ? 'text-red-700' : 'text-slate-600'">{{ t('machineDetail.stock') }}: {{ item.part?.quantity_on_hand ?? '—' }}</span></article></div></div></section>
    </template>
  </div>
</template>

<style scoped>
.open-breakdown { display: flex; align-items: center; gap: .75rem; margin-bottom: .75rem; border: 1px solid #fecaca; border-radius: .75rem; background: #fef2f2; padding: .75rem 1rem; transition: background-color .15s ease, border-color .15s ease; }
.open-breakdown:hover, .open-breakdown:focus-visible { border-color: #f87171; background: #fee2e2; }
.wo-line { display: flex; align-items: center; justify-content: space-between; gap: .75rem; padding: .7rem 1rem; transition: background-color .15s ease; }
.wo-line:hover, .wo-line:focus-visible { background: #f5f8fd; }
</style>
