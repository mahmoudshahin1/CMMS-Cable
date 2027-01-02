<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, reactive, ref, watch } from 'vue'
import { RouterLink, useRoute } from 'vue-router'
import { ChevronDown, CircleCheck, FileSpreadsheet, FileText, Layers, Printer, Search, TriangleAlert, X } from 'lucide-vue-next'
import { friendlyError } from '../lib/adminUi'
import { useAuthStore } from '../stores/auth'
import { useConfigStore } from '../stores/config'
import { useLocaleStore } from '../stores/locale'
import { useDeptScopeStore } from '../stores/deptScope'
import { fetchMachineReport, fetchStopDays, type MachineReportRow, type StopDay } from '../lib/machineReports'
import { fillDays, hadStop, stoppedMachines, summarize, unexplainedStops } from '../lib/machineReportStats'
import { fetchNames } from '../lib/people'
import { CHOICE_KEYS, choicesInWords, choiceTitle, crewOf, noChoices, NOBODY, optionsOf, pickStops, splitsTime, stopTotals, valueLabel, valuesOf, type ChoiceContext, type ChoiceKey, type Choices, type GroupKey } from '../lib/stopChoices'
import { customRange, downloadExcel, fetchReportStops, hoursText, kindLabel, mergedHours, periodRange, saveFile, seesInternalStops, STOP_KINDS, type Period, type PeriodKey, type StopEvent, type StopKind } from '../lib/stopReport'
import { internalNote, limitNote, overlapNote } from '../lib/reportNotes'
import { reportFonts } from '../lib/reportFonts'
import { internalView, stopSections } from '../lib/stopSections'
import { departmentLabel } from '../lib/workOrders'
import { KIND_STYLE } from '../components/reports/kindStyle'
import ChoicePicker from '../components/reports/ChoicePicker.vue'
import MachineStopList from '../components/reports/MachineStopList.vue'
import RunSummary from '../components/reports/RunSummary.vue'
import StopTotals from '../components/reports/StopTotals.vue'
import StopTypeSection from '../components/reports/StopTypeSection.vue'
import StopDaysChart from '../components/reports/StopDaysChart.vue'
import StatTile from '../components/StatTile.vue'

const auth = useAuthStore()
const locale = useLocaleStore()
const config = useConfigStore()
const deptScope = useDeptScopeStore()
const route = useRoute()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const label = (code: string) => departmentLabel(code, locale.locale)
const linked = (key: string) => (typeof route.query[key] === 'string' ? (route.query[key] as string) : '')

// What was picked stays with the page in the browser's history: back from one of the stops, it is as it was left.
type Kept = { user: string; tab: 'events' | GroupKey; choices: Choices; period: PeriodKey; from: string; to: string }
const left = (window.history.state as { report?: Kept } | null)?.report
// Not for the next one who signs in at the same computer.
const kept = left?.user === (auth.user?.id ?? '') ? left : undefined
const linkedRange = customRange(linked('from'), linked('to'))
const periodKey = ref<PeriodKey>(kept?.period ?? (linkedRange ? 'custom' : 'monthly'))
const period = ref<Period>(periodKey.value !== 'custom' ? periodRange(periodKey.value) : (kept && customRange(kept.from, kept.to)) || linkedRange || periodRange('monthly'))
const fromDate = ref(period.value.fromDate)
const toDate = ref(period.value.toDate)
const choices = reactive<Choices>({
  ...noChoices(), ...(kept?.choices ?? {
    dept: linked('dept') ? [linked('dept')] : [], machine: linked('machine') ? [linked('machine')] : [],
    kind: STOP_KINDS.filter((k) => k.key === linked('kind')).map((k) => k.key),
  }),
})
type Tab = 'events' | GroupKey
const tab = ref<Tab>(kept?.tab ?? 'events')
const rows = ref<MachineReportRow[]>([])
const events = ref<StopEvent[]>([])
const more = ref(false)
const stopDays = ref<StopDay[]>([])
const names = ref<Record<string, string>>({})
const loading = ref(true)
const exporting = ref<'' | 'excel' | 'pdf'>('')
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
const machineChoices = computed(() => scoped.value.filter((r) => !choices.dept.length || choices.dept.includes(r.department)))
const visible = computed(() => machineChoices.value.filter((r) => !choices.machine.length || choices.machine.includes(r.machine_id)))
const inScope = computed(() => {
  const ids = new Set(scoped.value.map((r) => r.machine_id))
  return events.value.filter((e) => ids.has(e.machine_id))
})
const machineNames = computed(() => Object.fromEntries(rows.value.map((r) => [r.machine_id, r.name && r.name !== r.code ? `${r.code} · ${r.name}` : r.code])))
const context = computed<ChoiceContext>(() => ({ locale: locale.locale, shifts: config.shifts, names: names.value, until: period.value.to }))
const hoursOf = (list: StopEvent[]) => hoursText(mergedHours(list, period.value.from, period.value.to), locale.locale)

const internal = computed(() => internalView(auth.role, [...new Set(visible.value.map((r) => r.department))], auth.allDepartments))
// Internal stops cannot stay picked for whoever is shown none.
const used = computed<Choices>(() => ({ ...choices, kind: choices.kind.filter((k) => k !== 'internal' || internal.value !== 'none' || inScope.value.some((e) => e.kind === 'internal')) }))
const kinds = computed(() => used.value.kind as StopKind[])
/** By the other choices the running share of a machine cannot be told, nor its days. */
const narrowed = computed(() => splitsTime(used.value))
const anyKind = computed(() => pickStops(inScope.value, used.value, context.value, 'kind'))
const picked = computed(() => (kinds.value.length ? anyKind.value.filter((e) => kinds.value.includes(e.kind)) : anyKind.value))
const allSections = computed(() => stopSections(anyKind.value, period.value, internal.value, kinds.value))
const sections = computed(() => allSections.value.filter((s) => !kinds.value.length || kinds.value.includes(s.kind)))
const limitText = computed(() => (more.value ? limitNote(events.value.length, locale.locale) : ''))
const internalText = computed(() => internalNote(internal.value, inScope.value.some((e) => e.kind === 'internal') || summary.value.other >= 0.05, locale.locale))
// A zero they are not shown is left out; hours that are there always keep their name.
const noInternal = computed(() => internal.value === 'none' && summary.value.other < 0.05)
const TILE_COLUMNS: Record<number, string> = { 3: 'md:grid-cols-3', 4: 'md:grid-cols-4', 5: 'md:grid-cols-3 xl:grid-cols-5', 6: 'md:grid-cols-3 xl:grid-cols-6' }
const tiles = computed(() => [
  { key: '' as const, label: tx('كل التوقفات', 'All stops'), icon: Layers, tone: 'brand' as const, value: anyKind.value.length, hint: hoursOf(anyKind.value) },
  ...allSections.value.map((s) => ({ key: s.kind, label: s[locale.locale], icon: KIND_STYLE[s.kind].icon, tone: KIND_STYLE[s.kind].tone, value: s.events.length, hint: hoursText(s.hours, locale.locale) })),
])
function showKind(key: StopKind | '') {
  choices.kind = key ? [key] : []
  tab.value = 'events'
}

// The choices themselves: production's and maintenance's, each list with what the others leave in it.
const pickers = computed(() => CHOICE_KEYS.filter((key) => (key === 'dept' ? departments.value.length > 1 || choices.dept.length : key === 'machine' || inScope.value.some((e) => valuesOf(e, key, context.value).length)))
  .map((key) => ({
    key, title: choiceTitle(key, locale.locale),
    options: optionsOf(inScope.value, key, used.value, context.value, machineNames.value, key === 'dept' ? departments.value : key === 'machine' ? machineChoices.value.map((r) => r.machine_id) : []),
  })))
const chips = computed(() => CHOICE_KEYS.flatMap((key) => used.value[key].map((value) => ({ key, value, title: choiceTitle(key, locale.locale), label: valueLabel(key, value, context.value, machineNames.value) }))))
const anyChoice = computed(() => chips.value.length > 0 || Boolean(choices.search.trim()))
const inWords = computed(() => choicesInWords(used.value, context.value, machineNames.value))
// A long list takes a moment to draw again, so it waits for a pause in the typing.
const typed = ref(choices.search)
let pause = 0
function search() {
  window.clearTimeout(pause)
  choices.search = typed.value
}
function type(e: Event) {
  typed.value = (e.target as HTMLInputElement).value
  window.clearTimeout(pause)
  pause = window.setTimeout(search, 250)
}
watch(() => choices.search, (s) => { typed.value = s })
const drop = (key: ChoiceKey, value: string) => { choices[key] = choices[key].filter((v) => v !== value) }
const clear = () => { Object.assign(choices, noChoices()) }
/** From a line of one of the tables: its stops alone. */
function open(key: ChoiceKey, value: string) {
  if (key === 'fixed') choices.shift = []
  if (key === 'shift') choices.fixed = []
  choices[key] = [value]
  tab.value = 'events'
}

// Only the table that is open is added up: a long period has thousands of stops.
const totals = computed(() => (tab.value === 'events' ? [] : stopTotals(inScope.value, used.value, tab.value, period.value, context.value, machineNames.value)))
const ownTable = computed(() => tab.value !== 'machine' || narrowed.value || kinds.value.length > 0)
const tabs = computed(() => ([
  { key: 'events', label: kinds.value.length === 1 ? kindLabel(kinds.value[0]!, locale.locale) : tx('مقسّم حسب النوع', 'By type') },
  { key: 'machine', label: tx('حسب الماكينة', 'By machine') },
  { key: 'shift', label: tx('حسب الوردية', 'By shift') },
  { key: 'reporter', label: tx('حسب المشغّل', 'By operator') },
  { key: 'person', label: tx('حسب شخص الصيانة', 'By maintenance person') },
] as const))

const summary = computed(() => summarize(visible.value))
const stopped = computed(() => stoppedMachines(visible.value))
// The status is today's, so it can only be compared with a period that is still running.
const stillRunning = computed(() => period.value.to.getTime() > Date.now())
const unexplained = computed(() => (stillRunning.value ? unexplainedStops(visible.value) : []))
const healthy = computed(() => visible.value.filter((r) => !hadStop(r) && !unexplained.value.includes(r)))

const scopeText = computed(() => {
  const say = (key: 'dept' | 'machine') => used.value[key].map((v) => valueLabel(key, v, context.value, machineNames.value)).join(tx('، ', ', '))
  return choices.machine.length ? say('machine') : choices.dept.length ? say('dept') : departments.value.length === 1 ? label(departments.value[0]!) : tx('كل الأقسام', 'All departments')
})

// Day by day, for more than one day and not for a single machine (the days are counted per department).
const perDay = computed(() => {
  const to = period.value.toDate < today ? period.value.toDate : today
  if (choices.machine.length || period.value.fromDate >= to) return []
  return fillDays(deptScope.filterItems(stopDays.value, (r) => r.department).filter((r) => !choices.dept.length || choices.dept.includes(r.department)), period.value.fromDate, to)
})

async function load() {
  const mine = ++request
  loading.value = true
  error.value = ''
  try {
    const last = period.value.toDate < today ? period.value.toDate : today
    const [report, list, perDay] = await Promise.all([
      fetchMachineReport(period.value.from, period.value.to), fetchReportStops(period.value.from, period.value.to), fetchStopDays(period.value.fromDate, last).catch(() => []),
    ])
    const people = await fetchNames([...choices.reporter, ...choices.person, ...list.events.flatMap((e) => [e.reporter, ...crewOf(e)])].filter((id) => id !== NOBODY)).catch(() => ({}))
    if (mine !== request) return
    names.value = { ...names.value, ...people }
    rows.value = report
    events.value = list.events
    more.value = list.more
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
/** Exactly what is on the page, with everything that was picked written at the top. */
async function save(as: 'excel' | 'pdf') {
  exporting.value = as
  error.value = ''
  try {
    // A long report takes a few seconds of work: first let the button say so.
    await new Promise((done) => setTimeout(done, 50))
    // The font and the writer are fetched when they are first needed, not with the page.
    const { excelSheets, pdfReport, reportFile } = await import('../lib/stopReportFile')
    const file = reportFile({
      sections: sections.value, all: inScope.value, choices: used.value, context: context.value, machineNames: machineNames.value, machines: visible.value, period: period.value, scope: scopeText.value,
      narrowed: narrowed.value, note: internalText.value, limit: limitText.value, departmentName: label, seesInternal: (d) => seesInternalStops(auth.role, auth.allDepartments.includes(d)),
    })
    const name = `stops-${period.value.fromDate}_${period.value.toDate}`
    if (as === 'excel') await downloadExcel(excelSheets(file), `${name}.xlsx`, locale.locale === 'ar')
    else saveFile(await pdfReport(file, await reportFonts(), new Date()), 'application/pdf', `${name}.pdf`)
  } catch (e) {
    error.value = friendlyError(e, locale.locale === 'ar')
  } finally {
    exporting.value = ''
  }
}
// The screen shows the first stops of each type; paper gets every one of them, also when printed from the browser's own menu.
const printing = ref(false)
const startPrint = () => { printing.value = true }
const endPrint = () => { printing.value = false }
async function print() {
  startPrint()
  await nextTick()
  window.print()
}

onMounted(() => {
  void load()
  window.addEventListener('beforeprint', startPrint)
  window.addEventListener('afterprint', endPrint)
})
onUnmounted(() => {
  window.removeEventListener('beforeprint', startPrint)
  window.removeEventListener('afterprint', endPrint)
})
watch(period, load)
watch(() => choices.dept, () => {
  if (rows.value.length) choices.machine = choices.machine.filter((id) => machineChoices.value.some((m) => m.machine_id === id))
})
watch([choices, period, tab], () => {
  const report: Kept = { user: (auth.user?.id ?? ''), tab: tab.value, choices: JSON.parse(JSON.stringify(choices)) as Choices, period: periodKey.value, from: period.value.fromDate, to: period.value.toDate }
  window.history.replaceState({ ...window.history.state, report }, '')
}, { deep: true })
</script>

<template>
  <section class="space-y-4">
    <header class="page-head !mb-0">
      <div>
        <h1>{{ tx('التقرير', 'Report') }}</h1>
        <p class="sub print:hidden">{{ tx('اختار اللي عايزه: ماكينة، وردية، مشغّل، شخص من الصيانة، نوع التوقف. اللي يظهر قدامك هو اللي هينزل.', 'Pick what you want: machine, shift, operator, maintenance person, type of stop. What you see is what you export.') }}</p>
        <p class="sub hidden print:block">{{ scopeText }} · {{ period.fromDate }} → {{ period.toDate }}</p>
        <ul class="mt-1 hidden text-xs text-slate-600 print:block"><li v-for="c in inWords" :key="c.key"><b>{{ c.title }}:</b> {{ c.values.join(tx('، ', ', ')) }}</li></ul>
      </div>
      <div class="flex flex-wrap gap-2 print:hidden">
        <button type="button" class="btn-outline" :disabled="loading" @click="print"><Printer :size="15" />{{ tx('طباعة', 'Print') }}</button>
        <button type="button" class="btn-blue" :disabled="loading || Boolean(exporting) || !visible.length" data-testid="export-pdf" @click="save('pdf')"><FileText :size="15" />{{ exporting === 'pdf' ? tx('بيتجهّز…', 'Preparing…') : tx('تنزيل PDF', 'Export PDF') }}</button>
        <button type="button" class="btn-blue" :disabled="loading || Boolean(exporting) || !visible.length" data-testid="export-excel" @click="save('excel')"><FileSpreadsheet :size="15" />{{ exporting === 'excel' ? tx('بيتجهّز…', 'Preparing…') : tx('تنزيل Excel', 'Export Excel') }}</button>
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
        <label class="field search">{{ tx('ابحث في التقرير', 'Search the report') }}
          <span class="relative block"><Search :size="16" class="find-icon" aria-hidden="true" /><input :value="typed" type="search" class="form-control" autocomplete="off" data-testid="report-search" @input="type" @change="search" :placeholder="tx('ماكينة، كود أمر، عطل، سبب، أو اسم شخص', 'Machine, order, fault, cause or a name')" /></span>
        </label>
      </div>
      <div class="pickers" role="group" :aria-label="tx('اختيارات التقرير', 'Report choices')">
        <ChoicePicker v-for="p in pickers" :key="p.key" :model-value="used[p.key]" :name="p.key" :title="p.title" :options="p.options" @update:model-value="choices[p.key] = $event" />
      </div>
      <div v-if="chips.length || choices.search" class="flex flex-wrap items-center gap-2" data-testid="picked">
        <button v-for="c in chips" :key="`${c.key}-${c.value}`" type="button" class="chip is-on" :aria-label="tx(`شيل ${c.label}`, `Remove ${c.label}`)" @click="drop(c.key, c.value)"><span class="opacity-75">{{ c.title }}:</span> <span dir="auto">{{ c.label }}</span><X :size="13" aria-hidden="true" /></button>
        <button type="button" class="chip" data-testid="clear-choices" @click="clear">{{ tx('امسح الاختيارات', 'Clear the choices') }}</button>
      </div>
    </div>

    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <div v-if="loading" class="space-y-4" aria-busy="true"><div class="skeleton h-24 rounded-xl" /><div class="skeleton h-44 rounded-xl" /><div class="skeleton h-72 rounded-xl" /></div>
    <p v-else-if="!visible.length" class="surface-card p-10 text-center text-sm text-slate-500">{{ tx('مفيش ماكينات للعرض.', 'No machines to show.') }}</p>

    <template v-else>
      <p v-if="limitText" class="rounded-lg bg-amber-50 p-3 text-sm text-amber-900" role="status" data-testid="report-limited">{{ limitText }}</p>
      <div class="grid grid-cols-2 gap-3" :class="TILE_COLUMNS[tiles.length]">
        <StatTile v-for="tile in tiles" :key="tile.key" interactive :active="tile.key ? kinds.includes(tile.key) : !kinds.length" :icon="tile.icon" :tone="tile.tone" :value="tile.value" :label="tile.label" :hint="tile.hint" :data-testid="`kind-${tile.key || 'all'}`" @select="showKind(tile.key)" />
      </div>

      <p v-if="narrowed" class="px-1 text-xs text-slate-500">{{ tx('نسبة التشغيل بتظهر لما الاختيار يبقى بالقسم أو الماكينة أو النوع بس، لأنها مش بتتقسم على وردية أو شخص.', 'The running share is shown when you pick by department, machine or type only; it cannot be divided by shift or person.') }}</p>
      <RunSummary v-else :summary="summary" :title="scopeText" :hide-internal="noInternal" />
      <StopDaysChart v-if="perDay.length && !narrowed" :days="perDay" :hide-internal="internal === 'none' && perDay.every((d) => !d.other)" />

      <article class="surface-card overflow-hidden">
        <div class="scroll-row border-b border-slate-200 px-3 pt-2 print:hidden" role="tablist">
          <button v-for="t in tabs" :key="t.key" type="button" role="tab" class="tab" :class="{ on: tab === t.key }" :aria-selected="tab === t.key" :data-testid="`tab-${t.key}`" @click="tab = t.key">{{ t.label }}<template v-if="t.key === 'events'"> ({{ picked.length }})</template></button>
        </div>

        <template v-if="tab === 'events'">
          <StopTypeSection v-for="s in sections" :key="s.kind" :section="s" :period="period" :context="context" :narrowed="anyChoice" :full="kinds.length === 1 || printing" :limited="more" :note="s.kind === 'internal' ? internalText : ''" @all="showKind(s.kind)" />
        </template>
        <StopTotals v-else-if="ownTable" :by="tab" :rows="totals" :kinds="sections.map((s) => s.kind)" :narrowed="anyChoice" :limited="more" @pick="open" />
        <template v-else>
          <MachineStopList v-if="stopped.length" :rows="stopped" :show-department="choices.dept.length !== 1 && departments.length > 1" :show-status="stillRunning" />
          <p v-else class="px-5 py-12 text-center text-sm text-slate-500">{{ tx('مفيش ماكينة وقفت في الفترة دي.', 'No machine stopped in this period.') }}</p>
        </template>
      </article>

      <template v-if="tab === 'machine' && !narrowed && !kinds.length">
        <details v-if="unexplained.length" class="surface-card group" open>
          <summary class="fold"><TriangleAlert :size="18" class="shrink-0 text-amber-600" /><span class="flex-1">{{ tx('واقفة دلوقتي من غير بلاغ', 'Stopped now without a report') }} ({{ unexplained.length }})<small class="block text-xs font-normal text-slate-500">{{ tx('ساعاتها مش محسوبة لأن محدش سجّل سبب الوقوف.', 'Their hours are not counted because nobody recorded why.') }}</small></span><ChevronDown :size="18" class="shrink-0 text-slate-400 transition-transform group-open:rotate-180" /></summary>
          <div class="codes"><RouterLink v-for="r in unexplained" :key="r.machine_id" :to="`/machines/${encodeURIComponent(r.machine_id)}`" class="chip" :title="r.name">{{ r.code }}</RouterLink></div>
        </details>
        <details v-if="healthy.length" class="surface-card group">
          <summary class="fold"><CircleCheck :size="18" class="shrink-0 text-emerald-600" /><span class="flex-1">{{ tx('شغالة من غير توقف', 'Ran without a stop') }} ({{ healthy.length }})</span><ChevronDown :size="18" class="shrink-0 text-slate-400 transition-transform group-open:rotate-180" /></summary>
          <div class="codes"><RouterLink v-for="r in healthy" :key="r.machine_id" :to="`/machines/${encodeURIComponent(r.machine_id)}`" class="chip" :title="r.name">{{ r.code }}</RouterLink></div>
        </details>
      </template>

      <p class="px-1 text-xs text-slate-500">{{ tx('المدة محسوبة جوه الفترة بس، على مدار 24 ساعة. العطل بيتحسب من وقت البلاغ لحد ما الإصلاح يخلص.', 'Durations cover only the chosen period, around the clock. A breakdown counts from its report until the repair ends.') }} {{ overlapNote(locale.locale) }}<template v-if="internalText"> {{ internalText }}</template><template v-if="config.internalStops === 'trial'"> {{ tx('التوقفات الداخلية لسه تجريبية.', 'Internal stops are still on trial.') }}</template></p>
    </template>
  </section>
</template>

<style scoped>
.scroll-row { display: flex; gap: .5rem; overflow-x: auto; scrollbar-width: none; }
.scroll-row .chip { flex-shrink: 0; }
.field { display: grid; min-width: 0; gap: .3rem; font-size: .75rem; font-weight: 700; color: #475569; }
.field .form-control { min-height: 42px; padding-block: .45rem; }
@media (min-width: 1024px) { .field { min-width: 13rem; } }
.search { grid-column: 1 / -1; flex: 1 1 20rem; }
.find-icon { position: absolute; top: 50%; inset-inline-start: .8rem; transform: translateY(-50%); color: #94a3b8; pointer-events: none; }
.search input { padding-inline-start: 2.4rem; }
.pickers { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: .75rem; }
@media (max-width: 420px) { .pickers { grid-template-columns: minmax(0, 1fr); } }
@media (min-width: 900px) { .pickers { grid-template-columns: repeat(3, minmax(0, 1fr)); } }
@media (min-width: 1280px) { .pickers { grid-template-columns: repeat(5, minmax(0, 1fr)); } }
.tab { flex-shrink: 0; border-bottom: 3px solid transparent; padding: .6rem .8rem; font-size: .85rem; font-weight: 700; color: #64748b; transition: color .15s ease, border-color .15s ease; }
.tab:hover { color: #0C4595; }
.tab.on { border-color: #F04E37; color: #082957; }
.fold { display: flex; cursor: pointer; align-items: center; gap: .75rem; padding: .9rem 1.25rem; font-weight: 800; color: #082957; list-style: none; }
.fold::-webkit-details-marker { display: none; }
.codes { display: flex; flex-wrap: wrap; gap: .5rem; border-top: 1px solid #f1f5f9; padding: 1rem 1.25rem; }
</style>
