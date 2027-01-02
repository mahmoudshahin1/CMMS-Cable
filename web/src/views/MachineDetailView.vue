<script setup lang="ts">
import { computed, onUnmounted, ref, watch } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { Activity, ArrowLeft, ArrowRight, ChevronLeft, ChevronRight, CircleCheck, FileSpreadsheet, OctagonAlert, Plus, QrCode, Timer, TriangleAlert } from 'lucide-vue-next'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { liveChannel, supabase } from '../api/supabase'
import RunSummary from '../components/reports/RunSummary.vue'
import StopEventList from '../components/reports/StopEventList.vue'
import IsoIcon from '../components/IsoIcon.vue'
import { isoForDepartment, MACHINE_TONE } from '../lib/isoLookup'
import StatTile from '../components/StatTile.vue'
import StatusBadge from '../components/StatusBadge.vue'
import { createLiveRefresh } from '../lib/liveRefresh'
import { dayKey, fmtDuration, summarize } from '../lib/machineReportStats'
import { fetchMachineReport, type MachineReportRow } from '../lib/machineReports'
import { EVENT_LIMIT, fetchStopEvents, hoursText, mergedHours, seesInternalStops, type StopEvent } from '../lib/stopReport'
import { departmentLabel, formatDateTime, relativeTime, statusClass, statusLabel } from '../lib/workOrders'
import { useAuthStore } from '../stores/auth'
import { useConfigStore } from '../stores/config'
import { useDeptScopeStore } from '../stores/deptScope'
import type { Machine } from '../stores/liveMonitoring'
import { useLocaleStore } from '../stores/locale'

// One machine: what is wrong with it now, how it has been running, and everything that stopped it.
type OpenOrder = { id: string; code: string; title: string; status: string; created_at: string }
type BomItem = { id: string; quantity_per_machine: number; part: { part_code: string; name: string; unit: string; quantity_on_hand: number; reorder_level: number } | null }
type Reading = { speed_mpm: number; meter_count: number; recorded_at: string }
const PERIODS = [7, 30, 90] as const
const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
// Said once: not again after a reload or the back button.
const justSaved = ref(Boolean(route.query.saved))
if (justSaved.value) void router.replace({ query: { ...route.query, saved: undefined } })
const locale = useLocaleStore()
const config = useConfigStore()
const deptScope = useDeptScopeStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const machine = ref<Machine | null>(null)
const orders = ref<OpenOrder[]>([])
const bom = ref<BomItem[]>([])
const reading = ref<Reading | null>(null)
const row = ref<MachineReportRow | null>(null)
const stops = ref<StopEvent[]>([])
const days = ref<(typeof PERIODS)[number]>(30)
const loading = ref(true)
// Maintenance's faults and the work's own stops, together or one at a time.
type StopFilter = '' | 'maintenance' | 'internal'
const shownStops = ref<StopFilter>(route.query.stops === 'internal' ? 'internal' : '')
const stopGroups = computed(() => ([
  { key: '', label: tx('الكل', 'All'), list: stops.value },
  { key: 'maintenance', label: tx('أعطال صيانة', 'Maintenance faults'), list: stops.value.filter((e) => e.kind !== 'internal') },
  { key: 'internal', label: tx('توقفات داخلية', 'Internal stops'), list: stops.value.filter((e) => e.kind === 'internal') },
] as const).filter((g) => g.key !== 'internal' || g.list.length || seesInternalStops(auth.role)))
const shownList = computed(() => stopGroups.value.find((g) => g.key === shownStops.value)?.list ?? stops.value)
const mayReport = computed(() => Boolean(machine.value) && config.can('order_create') && deptScope.canActOnDept(machine.value!.department))
const mayLogStop = computed(() => Boolean(machine.value) && config.internalStops !== 'off' && config.can('stop_log') && deptScope.canActOnDept(machine.value!.department))
const error = ref('')
const key = computed(() => decodeURIComponent(String(route.params.id ?? '')))
const summary = computed(() => (row.value ? summarize([row.value]) : null))
// Up to this moment every time it is asked, so a stop that has just come in is part of it.
const range = () => { const to = new Date(); return { from: new Date(to.getFullYear(), to.getMonth(), to.getDate() - days.value + 1), to } }
const reportLink = computed(() => { const { from, to } = range(); return { path: '/reports/machines', query: { from: dayKey(from), to: dayKey(to), machine: machine.value?.id } } })
const hoursOf = (list: readonly StopEvent[]) => { const { from, to } = range(); return hoursText(mergedHours(list, from, to), locale.locale) }
const forward = computed(() => (locale.direction === 'rtl' ? ChevronLeft : ChevronRight))
let channel: RealtimeChannel | null = null
let request = 0
const live = createLiveRefresh(load)

async function load() {
  if (!supabase) return
  const db = supabase
  const mine = ++request
  try {
    // QR labels carry the code; links inside the app carry the id. They are the same unless a code was changed.
    const filter = db.from('v_machine_status_live').select('*')
    const { data, error: e } = await filter.or(`id.eq."${key.value.replaceAll('"', '')}",code.eq."${key.value.replaceAll('"', '')}"`).limit(1).maybeSingle()
    if (e) throw e
    if (mine !== request) return
    if (!data) { error.value = tx('الماكينة دي مش موجودة أو مش من أقسامك.', 'This machine does not exist or is not in your departments.'); return }
    const m = data as Machine
    const { from, to } = range()
    const [open, parts, last, report, events] = await Promise.all([
      db.from('work_orders').select('id, code, title, status, created_at').eq('machine_id', m.id).eq('type', 'breakdown').neq('status', 'verifiedClosed').order('created_at', { ascending: false }),
      db.from('machine_bom').select('id, quantity_per_machine, part:spare_parts(part_code, name, unit, quantity_on_hand, reorder_level)').eq('machine_id', m.id),
      db.from('machine_process_logs').select('speed_mpm, meter_count, recorded_at').eq('machine_id', m.id).order('recorded_at', { ascending: false }).limit(1).maybeSingle(),
      fetchMachineReport(from, to), fetchStopEvents(from, to, m.id),
    ])
    if (mine !== request) return
    if (open.error) throw open.error
    machine.value = m
    orders.value = open.data ?? []
    bom.value = (parts.data ?? []) as unknown as BomItem[]
    reading.value = (last.data as Reading | null) ?? null
    row.value = report.find((r) => r.machine_id === m.id) ?? null
    stops.value = events
    error.value = ''
  } catch (cause) {
    if (mine === request) error.value = cause instanceof Error ? cause.message : String((cause as { message?: string })?.message ?? cause)
  } finally {
    if (mine === request) loading.value = false
  }
}
watch(days, () => void load())
watch(key, (id) => {
  if (channel && supabase) void supabase.removeChannel(channel)
  if (!id) return
  loading.value = true
  machine.value = null
  void load()
  channel = liveChannel(`machine-detail-${id}`)
  for (const table of ['machines', 'work_orders', 'machine_bom', 'spare_parts', 'machine_internal_stops']) channel.on('postgres_changes', { event: '*', schema: 'public', table }, () => live.request())
  channel.subscribe()
}, { immediate: true })
onUnmounted(() => { live.dispose(); if (supabase && channel) void supabase.removeChannel(channel) })
</script>

<template>
  <section class="space-y-4">
    <RouterLink :to="config.can('page_plant') ? '/plant-floor' : '/dashboard'" class="inline-flex items-center gap-2 text-sm font-semibold text-brand-dark hover:underline"><component :is="locale.direction === 'rtl' ? ArrowRight : ArrowLeft" :size="16" />{{ config.can('page_plant') ? tx('أرضية المصنع', 'Plant floor') : tx('لوحة القيادة', 'Dashboard') }}</RouterLink>
    <div v-if="loading" class="space-y-4" role="status"><div class="skeleton h-20 rounded-xl"></div><div class="skeleton h-40 rounded-xl"></div></div>
    <p v-else-if="error" class="rounded-xl bg-red-50 p-4 text-red-700" role="alert">{{ error }}</p>
    <template v-else-if="machine">
      <header class="page-head !mb-0">
        <div class="min-w-0">
          <h1 class="flex flex-wrap items-center gap-3"><IsoIcon :name="isoForDepartment(machine.department)" :tone="MACHINE_TONE(machine.status)" :size="64" /><span class="code-plate !text-lg">{{ machine.code }}</span><StatusBadge :status="machine.status" /></h1>
          <p class="sub"><span dir="auto">{{ machine.name }}</span> · {{ departmentLabel(machine.department, locale.locale) }}</p>
          <p v-if="reading" class="sub">{{ tx('آخر قراءة سرعة', 'Last speed reading') }}: <b class="text-slate-800">{{ reading.speed_mpm }} {{ tx('متر/دقيقة', 'm/min') }}</b> · {{ formatDateTime(reading.recorded_at, locale.locale) }}</p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <RouterLink :to="`/machines/qr-print?codes=${encodeURIComponent(machine.code)}`" class="btn-outline"><QrCode :size="15" />QR</RouterLink>
          <RouterLink v-if="mayReport" :to="`/work-orders/new?machine=${encodeURIComponent(machine.id)}`" class="btn-primary" data-testid="machine-report"><Plus :size="15" />{{ mayLogStop ? tx('بلّغ عن عطل أو توقف', 'Report a fault or a stop') : tx('تسجيل بلاغ عطل', 'Report a breakdown') }}</RouterLink>
          <RouterLink v-else-if="mayLogStop" :to="`/internal-stops?machine=${encodeURIComponent(machine.id)}`" class="btn-primary" data-testid="machine-log-stop"><Plus :size="15" />{{ tx('سجّل توقف داخلي', 'Log an internal stop') }}</RouterLink>
        </div>
      </header>

      <p v-if="justSaved" class="rounded-lg bg-emerald-50 p-3 text-sm font-semibold text-emerald-800" role="status">{{ tx('التوقف اتسجل على الماكينة.', 'The stop is saved on the machine.') }}</p>
      <RouterLink v-for="wo in orders" :key="wo.id" :to="`/work-orders/${wo.id}`" class="open-breakdown" data-testid="open-breakdown">
        <TriangleAlert :size="20" class="shrink-0 text-red-600" />
        <span class="min-w-0 flex-1"><b class="block truncate text-sm text-red-900"><bdi>{{ wo.title }}</bdi></b><span class="text-xs text-red-800"><b dir="ltr">{{ wo.code }}</b> · {{ relativeTime(wo.created_at, locale.locale) }}</span></span>
        <span class="shrink-0 rounded-full px-2.5 py-0.5 text-xs font-bold" :class="statusClass(wo.status)">{{ statusLabel(wo.status, locale.locale) }}</span>
        <component :is="forward" :size="16" class="shrink-0 text-red-700" />
      </RouterLink>

      <div class="flex flex-wrap items-center justify-between gap-3">
        <div class="flex gap-2" role="group" :aria-label="tx('الفترة', 'Period')"><button v-for="d in PERIODS" :key="d" type="button" class="chip" :class="{ 'is-on': days === d }" :aria-pressed="days === d" @click="days = d">{{ d }} {{ tx('يوم', 'days') }}</button></div>
        <RouterLink v-if="config.can('page_report')" :to="reportLink" class="inline-flex items-center gap-1.5 text-sm font-bold text-brand hover:underline"><FileSpreadsheet :size="15" />{{ tx('التقرير الكامل و Excel', 'Full report and Excel') }}</RouterLink>
      </div>
      <div v-if="summary" class="grid gap-4 xl:grid-cols-[1.4fr_1fr]">
        <RunSummary :summary="summary" :title="tx(`آخر ${days} يوم`, `Last ${days} days`)" single />
        <div class="grid grid-cols-3 gap-3 xl:grid-cols-1">
          <StatTile :icon="OctagonAlert" tone="red" :value="summary.breakdowns" :label="tx('بلاغات أعطال', 'Breakdowns')" />
          <StatTile :icon="Timer" :value="summary.repairHours === null ? '—' : fmtDuration(summary.repairHours, locale.locale)" :label="tx('متوسط مدة العطل', 'Average breakdown')" />
          <StatTile :icon="Activity" tone="emerald" :value="summary.hoursBetween === null ? '—' : fmtDuration(summary.hoursBetween, locale.locale)" :label="tx('تشغيل بين كل عطلين', 'Run between breakdowns')" />
        </div>
      </div>
      <article class="surface-card overflow-hidden">
        <div class="flex flex-wrap items-center justify-between gap-2 px-4 py-3.5 sm:px-5">
          <h2 class="font-extrabold text-brand-navy">{{ tx('كل اللي وقّفها', 'Everything that stopped it') }}</h2>
          <div class="flex flex-wrap gap-2" role="group" :aria-label="tx('النوع', 'Type')"><button v-for="g in stopGroups" :key="g.key" type="button" class="chip" :class="{ 'is-on': shownStops === g.key }" :aria-pressed="shownStops === g.key" :data-testid="`stops-${g.key || 'all'}`" @click="shownStops = g.key">{{ g.label }} <b>{{ g.list.length }}</b><template v-if="g.list.length"> · {{ hoursOf(g.list) }}</template></button></div>
        </div>
        <StopEventList v-if="shownList.length" :events="shownList" class="border-t border-slate-100" />
        <p v-else class="flex items-center justify-center gap-2 border-t border-slate-100 px-5 py-10 text-sm text-slate-500"><CircleCheck :size="18" class="text-emerald-600" />{{ tx('مفيش توقفات في الفترة دي.', 'No stops in this period.') }}</p>
        <p v-if="stops.length >= EVENT_LIMIT" class="border-t border-slate-100 px-5 py-3 text-xs text-amber-800">{{ tx(`ظاهر آخر ${EVENT_LIMIT} توقف بس. صغّر الفترة عشان تشوف الباقي.`, `Only the latest ${EVENT_LIMIT} stops are shown. Choose a shorter period to see the rest.`) }}</p>
      </article>
      <article v-if="bom.length" class="surface-card overflow-hidden">
        <h2 class="px-4 py-3.5 font-extrabold text-brand-navy sm:px-5">{{ tx('قطع غيارها', 'Its spare parts') }}</h2>
        <ul class="divide-y divide-slate-100 border-t border-slate-100"><li v-for="item in bom" :key="item.id" class="flex items-center justify-between gap-3 px-4 py-2.5 text-sm sm:px-5"><span class="min-w-0"><b class="block truncate text-slate-800" dir="auto">{{ item.part?.name ?? '—' }}</b><small class="text-slate-500"><span dir="ltr">{{ item.part?.part_code }}</span> · {{ tx('محتاجة', 'needs') }} {{ item.quantity_per_machine }} {{ item.part?.unit }}</small></span><b v-if="item.part" class="shrink-0" :class="item.part.quantity_on_hand <= item.part.reorder_level ? 'text-red-700' : 'text-slate-700'">{{ item.part.quantity_on_hand }} {{ tx('في المخزن', 'in stock') }}</b></li></ul>
      </article>
    </template>
  </section>
</template>

<style scoped>
.open-breakdown { display: flex; align-items: center; gap: .75rem; border: 1px solid #fecaca; border-radius: .75rem; background: #fef2f2; padding: .75rem 1rem; transition: background-color .15s ease, border-color .15s ease; }
.open-breakdown:hover, .open-breakdown:focus-visible { border-color: #f87171; background: #fee2e2; }
</style>
