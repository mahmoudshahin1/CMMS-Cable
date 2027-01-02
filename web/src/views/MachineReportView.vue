<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { RouterLink, useRoute } from 'vue-router'
import { Bolt, ChevronDown, CircleCheck, FileSpreadsheet, HelpCircle, Layers, Printer, Settings2, TimerReset, TriangleAlert, Zap } from 'lucide-vue-next'
import { friendlyError } from '../lib/adminUi'
import { useAuthStore } from '../stores/auth'
import { useConfigStore } from '../stores/config'
import { useLocaleStore } from '../stores/locale'
import { useDeptScopeStore } from '../stores/deptScope'
import { fetchMachineReport, fetchStopDays, type MachineReportRow, type StopDay } from '../lib/machineReports'
import { fillDays, hadStop, stoppedMachines, summarize, unexplainedStops } from '../lib/machineReportStats'
import { customRange, downloadExcel, EVENT_LIMIT, fetchStopEvents, hoursText, kindLabel, mergedHours, periodRange, reportSheets, STOP_KINDS, type Period, type PeriodKey, type StopEvent, type StopKind } from '../lib/stopReport'
import { departmentLabel } from '../lib/workOrders'
import MachineStopList from '../components/reports/MachineStopList.vue'
import RunSummary from '../components/reports/RunSummary.vue'
import StopEventList from '../components/reports/StopEventList.vue'
import StopDaysChart from '../components/reports/StopDaysChart.vue'
import StatTile from '../components/StatTile.vue'

const locale = useLocaleStore()
const config = useConfigStore()
const deptScope = useDeptScopeStore()
const route = useRoute()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const label = (code: string) => departmentLabel(code, locale.locale)
const linked = (key: string) => (typeof route.query[key] === 'string' ? (route.query[key] as string) : '')

const linkedRange = customRange(linked('from'), linked('to'))
const periodKey = ref<PeriodKey>(linkedRange ? 'custom' : 'monthly')
const period = ref<Period>(linkedRange ?? periodRange('monthly'))
const fromDate = ref(period.value.fromDate)
const toDate = ref(period.value.toDate)
const dept = ref(linked('dept'))
const machine = ref(linked('machine'))
const kind = ref<StopKind | ''>(STOP_KINDS.find((k) => k.key === linked('kind'))?.key ?? '')
const tab = ref<'events' | 'machines'>('events')
const rows = ref<MachineReportRow[]>([])
const events = ref<StopEvent[]>([])
const stopDays = ref<StopDay[]>([])
const loading = ref(true)
const exporting = ref(false)
const error = ref('')
let request = 0
const today = new Date().toLocaleDateString('en-CA', { timeZone: 'Africa/Cairo' })

const periods = computed(() => ([
  { key: 'daily', label: tx('النهارده', 'Today') },
  { key: 'weekly', label: tx('الأسبوع ده', 'This week') },
  { key: 'monthly', label: tx('الشهر ده', 'This month') },
  { key: 'lastMonth', label: tx('الشهر اللي فات', 'Last month') },
  { key: 'custom', label: tx('فترة تانية', 'Other dates') },
] as const))

const scoped = computed(() => deptScope.filterItems(rows.value, (r) => r.department))
const departments = computed(() => [...new Set(scoped.value.map((r) => r.department))])
const machineChoices = computed(() => scoped.value.filter((r) => !dept.value || r.department === dept.value))
const visible = computed(() => machineChoices.value.filter((r) => !machine.value || r.machine_id === machine.value))
const ofScope = computed(() => {
  const ids = new Set(visible.value.map((r) => r.machine_id))
  return events.value.filter((e) => ids.has(e.machine_id))
})
const shownEvents = computed(() => ofScope.value.filter((e) => !kind.value || e.kind === kind.value))
const hoursOf = (list: StopEvent[]) => hoursText(mergedHours(list, period.value.from, period.value.to), locale.locale)

const seesInternal = computed(() => !['SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'TECHNICIAN', 'MAINTENANCE_TECH', 'STOREKEEPER'].includes(useAuthStore().role.toUpperCase()))
const kindIcons = { mechanical: Settings2, electrical: Zap, mechanical_electrical: Bolt, internal: TimerReset, unspecified: HelpCircle }
const kindTones = { mechanical: 'brand', electrical: 'amber', mechanical_electrical: 'violet', internal: 'emerald', unspecified: 'red' } as const
const tiles = computed(() => [
  { key: '' as const, label: tx('كل التوقفات', 'All stops'), icon: Layers, tone: 'brand' as const, list: ofScope.value },
  ...STOP_KINDS.map((k) => ({ key: k.key, label: k[locale.locale], icon: kindIcons[k.key], tone: kindTones[k.key], list: ofScope.value.filter((e) => e.kind === k.key) })),
  // Internal stops belong to production: for whoever may not see them a zero would be untrue.
].filter((tile) => tile.list.length > 0 || (tile.key !== 'unspecified' && (tile.key !== 'internal' || seesInternal.value)))
  .map((tile) => ({ ...tile, value: tile.list.length, hint: hoursOf(tile.list) })))

const summary = computed(() => summarize(visible.value))
const stopped = computed(() => stoppedMachines(visible.value))
// The status is today's, so it can only be compared with a period that is still running.
const stillRunning = computed(() => period.value.to.getTime() > Date.now())
const unexplained = computed(() => (stillRunning.value ? unexplainedStops(visible.value) : []))
const healthy = computed(() => visible.value.filter((r) => !hadStop(r) && !unexplained.value.includes(r)))

const scopeText = computed(() => {
  const chosen = visible.value.find((r) => r.machine_id === machine.value)
  return chosen ? `${chosen.code} — ${chosen.name}` : dept.value ? label(dept.value) : departments.value.length === 1 ? label(departments.value[0]!) : tx('كل الأقسام', 'All departments')
})

// Day by day, for more than one day and not for a single machine (the days are counted per department).
const perDay = computed(() => {
  const to = period.value.toDate < today ? period.value.toDate : today
  if (machine.value || period.value.fromDate >= to) return []
  return fillDays(deptScope.filterItems(stopDays.value, (r) => r.department).filter((r) => !dept.value || r.department === dept.value), period.value.fromDate, to)
})

async function load() {
  const mine = ++request
  loading.value = true
  error.value = ''
  try {
    const last = period.value.toDate < today ? period.value.toDate : today
    const [report, list, perDay] = await Promise.all([
      fetchMachineReport(period.value.from, period.value.to), fetchStopEvents(period.value.from, period.value.to), fetchStopDays(period.value.fromDate, last).catch(() => []),
    ])
    if (mine !== request) return
    rows.value = report
    events.value = list
    stopDays.value = perDay
  } catch (e) {
    if (mine === request) error.value = friendlyError(e, locale.locale === 'ar')
  } finally {
    if (mine === request) loading.value = false
  }
}
function choosePeriod(key: PeriodKey) {
  periodKey.value = key
  if (key === 'custom') return
  period.value = periodRange(key)
  fromDate.value = period.value.fromDate
  toDate.value = period.value.toDate
}
function applyDates() {
  const range = customRange(fromDate.value, toDate.value)
  if (range) period.value = range
  else error.value = tx('تاريخ البداية لازم يكون قبل النهاية.', 'The start date must be before the end date.')
}
async function exportExcel() {
  exporting.value = true
  try {
    const sheets = reportSheets({ events: shownEvents.value, machines: visible.value, period: period.value, scope: scopeText.value, locale: locale.locale, departmentName: label })
    await downloadExcel(sheets, `stops-${period.value.fromDate}_${period.value.toDate}.xlsx`, locale.locale === 'ar')
  } catch (e) {
    error.value = friendlyError(e, locale.locale === 'ar')
  } finally {
    exporting.value = false
  }
}
const print = () => window.print()

onMounted(load)
watch(period, load)
watch(dept, () => { if (machine.value && !machineChoices.value.some((m) => m.machine_id === machine.value)) machine.value = '' })
</script>

<template>
  <section class="space-y-4">
    <header class="page-head !mb-0">
      <div>
        <h1>{{ tx('التقرير', 'Report') }}</h1>
        <p class="sub print:hidden">{{ tx('اختار الفترة والقسم، وشوف كل الأعطال والتوقفات، ونزّلها Excel أو اطبعها.', 'Choose the period and department, see every stop, then export or print it.') }}</p>
        <p class="sub hidden print:block">{{ scopeText }} · {{ period.fromDate }} → {{ period.toDate }}<template v-if="kind"> · {{ kindLabel(kind, locale.locale) }}</template></p>
      </div>
      <div class="flex gap-2 print:hidden">
        <button type="button" class="btn-outline" :disabled="loading" @click="print"><Printer :size="15" />{{ tx('طباعة / PDF', 'Print / PDF') }}</button>
        <button type="button" class="btn-blue" :disabled="loading || exporting || !visible.length" data-testid="export-excel" @click="exportExcel"><FileSpreadsheet :size="15" />{{ tx('تنزيل Excel', 'Export Excel') }}</button>
      </div>
    </header>

    <div class="surface-card grid gap-3 p-4 print:hidden">
      <div class="scroll-row" role="group" :aria-label="tx('الفترة', 'Period')">
        <button v-for="p in periods" :key="p.key" type="button" class="chip" :class="{ 'is-on': periodKey === p.key }" :aria-pressed="periodKey === p.key" :data-testid="`period-${p.key}`" @click="choosePeriod(p.key)">{{ p.label }}</button>
      </div>
      <div class="grid grid-cols-2 gap-3 lg:flex lg:flex-wrap lg:items-end">
        <template v-if="periodKey === 'custom'">
          <label class="field">{{ tx('من يوم', 'From') }}<input v-model="fromDate" type="date" class="form-control" @change="applyDates" /></label>
          <label class="field">{{ tx('لحد يوم', 'To') }}<input v-model="toDate" type="date" class="form-control" @change="applyDates" /></label>
        </template>
        <label v-if="departments.length > 1 || dept" class="field">{{ tx('القسم', 'Department') }}
          <select v-model="dept" class="form-control" data-testid="report-dept"><option value="">{{ tx('كل الأقسام', 'All departments') }}</option><option v-for="d in departments" :key="d" :value="d">{{ label(d) }}</option></select>
        </label>
        <label class="field">{{ tx('الماكينة', 'Machine') }}
          <select v-model="machine" class="form-control" data-testid="report-machine"><option value="">{{ tx('كل الماكينات', 'All machines') }}</option><option v-for="m in machineChoices" :key="m.machine_id" :value="m.machine_id">{{ m.code }} — {{ m.name }}</option></select>
        </label>
      </div>
    </div>

    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <div v-if="loading" class="space-y-4" aria-busy="true"><div class="skeleton h-24 rounded-xl" /><div class="skeleton h-44 rounded-xl" /><div class="skeleton h-72 rounded-xl" /></div>
    <p v-else-if="!visible.length" class="surface-card p-10 text-center text-sm text-slate-500">{{ tx('مفيش ماكينات للعرض.', 'No machines to show.') }}</p>

    <template v-else>
      <div class="grid grid-cols-2 gap-3 md:grid-cols-3" :class="tiles.length > 5 ? 'xl:grid-cols-6' : 'xl:grid-cols-5'">
        <StatTile v-for="tile in tiles" :key="tile.key" interactive :active="kind === tile.key" :icon="tile.icon" :tone="tile.tone" :value="tile.value" :label="tile.label" :hint="tile.hint" :data-testid="`kind-${tile.key || 'all'}`" @select="kind = tile.key; tab = 'events'" />
      </div>

      <RunSummary :summary="summary" :title="scopeText" />
      <StopDaysChart v-if="perDay.length" :days="perDay" />

      <article class="surface-card overflow-hidden">
        <div class="flex gap-1 border-b border-slate-200 px-3 pt-2 print:hidden" role="tablist">
          <button type="button" role="tab" class="tab" :class="{ on: tab === 'events' }" :aria-selected="tab === 'events'" @click="tab = 'events'">{{ kind ? kindLabel(kind, locale.locale) : tx('كل التوقفات بالتفصيل', 'Every stop') }} ({{ shownEvents.length }})</button>
          <button type="button" role="tab" class="tab" :class="{ on: tab === 'machines' }" :aria-selected="tab === 'machines'" data-testid="tab-machines" @click="tab = 'machines'">{{ tx('حسب الماكينة', 'By machine') }} ({{ stopped.length }})</button>
        </div>

        <template v-if="tab === 'events'">
          <StopEventList v-if="shownEvents.length" :events="shownEvents" />
          <p v-else class="flex items-center justify-center gap-2 px-5 py-12 text-sm text-slate-500"><CircleCheck :size="18" class="text-emerald-600" />{{ tx('مفيش توقفات متسجلة هنا.', 'No stops recorded here.') }}</p>
          <p v-if="events.length >= EVENT_LIMIT" class="border-t border-slate-100 px-5 py-3 text-xs text-amber-800">{{ tx(`ظاهر آخر ${EVENT_LIMIT} توقف بس. صغّر الفترة عشان تشوف الباقي.`, `Only the latest ${EVENT_LIMIT} stops are shown. Choose a shorter period to see the rest.`) }}</p>
        </template>
        <template v-else>
          <MachineStopList v-if="stopped.length" :rows="stopped" :show-department="!dept && departments.length > 1" :show-status="stillRunning" />
          <p v-else class="px-5 py-12 text-center text-sm text-slate-500">{{ tx('مفيش ماكينة وقفت في الفترة دي.', 'No machine stopped in this period.') }}</p>
        </template>
      </article>

      <template v-if="tab === 'machines'">
        <details v-if="unexplained.length" class="surface-card group" open>
          <summary class="fold"><TriangleAlert :size="18" class="shrink-0 text-amber-600" /><span class="flex-1">{{ tx('واقفة دلوقتي من غير بلاغ', 'Stopped now without a report') }} ({{ unexplained.length }})<small class="block text-xs font-normal text-slate-500">{{ tx('ساعاتها مش محسوبة لأن محدش سجّل سبب الوقوف.', 'Their hours are not counted because nobody recorded why.') }}</small></span><ChevronDown :size="18" class="shrink-0 text-slate-400 transition-transform group-open:rotate-180" /></summary>
          <div class="codes"><RouterLink v-for="r in unexplained" :key="r.machine_id" :to="`/machines/${encodeURIComponent(r.machine_id)}`" class="chip" :title="r.name">{{ r.code }}</RouterLink></div>
        </details>
        <details v-if="healthy.length" class="surface-card group">
          <summary class="fold"><CircleCheck :size="18" class="shrink-0 text-emerald-600" /><span class="flex-1">{{ tx('شغالة من غير توقف', 'Ran without a stop') }} ({{ healthy.length }})</span><ChevronDown :size="18" class="shrink-0 text-slate-400 transition-transform group-open:rotate-180" /></summary>
          <div class="codes"><RouterLink v-for="r in healthy" :key="r.machine_id" :to="`/machines/${encodeURIComponent(r.machine_id)}`" class="chip" :title="r.name">{{ r.code }}</RouterLink></div>
        </details>
      </template>

      <p class="px-1 text-xs text-slate-500">{{ tx('المدة محسوبة جوه الفترة بس، على مدار 24 ساعة. العطل بيتحسب من وقت البلاغ لحد ما الإصلاح يخلص.', 'Durations cover only the chosen period, around the clock. A breakdown counts from its report until the repair ends.') }}<template v-if="config.internalStops === 'trial'"> {{ tx('التوقفات الداخلية لسه تجريبية.', 'Internal stops are still on trial.') }}</template></p>
    </template>
  </section>
</template>

<style scoped>
.scroll-row { display: flex; gap: .5rem; overflow-x: auto; scrollbar-width: none; }
.scroll-row .chip { flex-shrink: 0; }
.field { display: grid; min-width: 0; gap: .3rem; font-size: .75rem; font-weight: 700; color: #475569; }
.field .form-control { min-height: 42px; padding-block: .45rem; }
@media (min-width: 1024px) { .field { min-width: 13rem; } }
.tab { border-bottom: 3px solid transparent; padding: .6rem .8rem; font-size: .85rem; font-weight: 700; color: #64748b; transition: color .15s ease, border-color .15s ease; }
.tab:hover { color: #0C4595; }
.tab.on { border-color: #F04E37; color: #082957; }
.fold { display: flex; cursor: pointer; align-items: center; gap: .75rem; padding: .9rem 1.25rem; font-weight: 800; color: #082957; list-style: none; }
.fold::-webkit-details-marker { display: none; }
.codes { display: flex; flex-wrap: wrap; gap: .5rem; border-top: 1px solid #f1f5f9; padding: 1rem 1.25rem; }
</style>
