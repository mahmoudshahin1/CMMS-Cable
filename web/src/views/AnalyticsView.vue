<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import type { RealtimeChannel } from '@supabase/supabase-js'
import VChart from 'vue-echarts'
import { use } from 'echarts/core'
import { CustomChart } from 'echarts/charts'
import { GridComponent, TooltipComponent } from 'echarts/components'
import { CanvasRenderer } from 'echarts/renderers'
import { RouterLink } from 'vue-router'
import { Activity, OctagonAlert, RefreshCw, Timer, Wrench } from 'lucide-vue-next'
import { liveChannel, supabase } from '../api/supabase'
import { createLiveRefresh } from '../lib/liveRefresh'
import { fetchMachineReport, fetchStopDays, type MachineReportRow, type StopDay } from '../lib/machineReports'
import { BLOCK, blockFaces } from '../lib/blockChart'
import { dayKey, fillDays, fmtDuration, fmtNumber, runningPercent, stoppedHours, stoppedMachines, summarize } from '../lib/machineReportStats'
import { departmentLabel } from '../lib/workOrders'
import { useDeptScopeStore } from '../stores/deptScope'
import { useLocaleStore } from '../stores/locale'
import BlockBar from '../components/reports/BlockBar.vue'
import MachineStopList from '../components/reports/MachineStopList.vue'
import RunSummary from '../components/reports/RunSummary.vue'
import StatTile from '../components/StatTile.vue'

use([CustomChart, GridComponent, TooltipComponent, CanvasRenderer])

const PERIODS = [7, 30, 90] as const
const TOP_MACHINES = 5

const locale = useLocaleStore()
const deptScope = useDeptScopeStore()
const ar = computed(() => locale.locale === 'ar')
const tx = (a: string, e: string) => (ar.value ? a : e)
const label = (code: string) => departmentLabel(code, locale.locale)

const days = ref<(typeof PERIODS)[number]>(30)
const dept = ref('')
const rows = ref<MachineReportRow[]>([])
const stopDays = ref<StopDay[]>([])
const range = ref({ from: '', to: '' })
const loading = ref(true)
const refreshing = ref(false)
const error = ref('')
let request = 0
let channel: RealtimeChannel | null = null
const liveRefresh = createLiveRefresh(load)

const inDept = <T extends { department: string }>(items: T[]) => items.filter((r) => !dept.value || r.department === dept.value)
const scoped = computed(() => deptScope.filterItems(rows.value, (r) => r.department))
const visible = computed(() => inDept(scoped.value))
const summary = computed(() => summarize(visible.value))
const worst = computed(() => stoppedMachines(visible.value).slice(0, TOP_MACHINES))
const departments = computed(() => [...new Set(scoped.value.map((r) => r.department))].map((code) => {
  const total = summarize(scoped.value.filter((r) => r.department === code))
  return { code, hours: stoppedHours(total), percent: runningPercent(total) }
}).sort((a, b) => b.hours - a.hours || a.code.localeCompare(b.code)))
const stoppedDepts = computed(() => departments.value.filter((d) => d.hours >= 0.1))
const quietDepts = computed(() => departments.value.length - stoppedDepts.value.length)
const allDeptHours = computed(() => departments.value.reduce((sum, d) => sum + d.hours, 0))
const percentOf = (part: number, whole: number) => (!whole || !part ? '0%' : part / whole < 0.01 ? tx('أقل من 1%', '<1%') : `${Math.round((part / whole) * 100)}%`)
const longestDept = computed(() => Math.max(1, ...departments.value.map((d) => d.hours)))

const breakdownTypes = computed(() => [
  { key: 'mechanical', label: tx('ميكانيكا', 'Mechanical'), count: summary.value.mechanical },
  { key: 'electrical', label: tx('كهرباء', 'Electrical'), count: summary.value.electrical },
  { key: 'mechanical_electrical', label: tx('ميكانيكا وكهرباء', 'Both'), count: summary.value.both },
  { key: 'unspecified', label: tx('النوع مش متحدد', 'Type not set'), count: summary.value.unspecified },
])
// Every number opens the report on the same days, department and type.
const reportLink = (kind = '') => ({ path: '/reports/machines', query: { from: range.value.from, to: range.value.to, ...(dept.value && { dept: dept.value }), ...(kind && { kind }) } })
const mostOfType = computed(() => Math.max(1, ...breakdownTypes.value.map((t) => t.count)))

const trend = computed(() => (range.value.from
  ? fillDays(inDept(deptScope.filterItems(stopDays.value, (r) => r.department)), range.value.from, range.value.to)
  : []))
const hasTrend = computed(() => trend.value.some((d) => d.breakdown + d.other > 0))
const dayLabel = (day: string) => new Date(`${day}T12:00:00Z`).toLocaleDateString(ar.value ? 'ar-EG-u-nu-latn' : 'en-GB', { day: 'numeric', month: 'short', timeZone: 'UTC' })

const HOURS_IN_DAY = 24
const peak = computed(() => trend.value.reduce((best, d) => (d.breakdown + d.other > best.breakdown + best.other ? d : best), trend.value[0]!))
const machinesText = (n: number) => (ar.value ? (n === 1 ? 'ماكينة واحدة' : n === 2 ? 'ماكينتين' : n <= 10 ? `${n} ماكينات` : `${n} ماكينة`) : `${n} machine${n === 1 ? '' : 's'}`)
/** 262 hours in one day says little; "11 machines stopped all day" says it at once. */
const wholeDay = (hours: number) => {
  const machines = Math.round(hours / HOURS_IN_DAY)
  return machines ? tx(`زي ما ${machinesText(machines)} واقفة اليوم كله`, `like ${machinesText(machines)} stopped all day`) : ''
}

const trendOption = computed(() => {
  const list = trend.value
  const rtl = ar.value
  const names = { breakdown: tx('أعطال', 'Breakdowns'), other: tx('توقف داخلي', 'Internal stops') }
  const top = list.indexOf(peak.value)
  return {
    animationDuration: 450,
    textStyle: { fontFamily: 'Cairo Variable, Cairo, sans-serif' },
    grid: { top: 34, bottom: 4, left: 4, right: 12, containLabel: true },
    tooltip: {
      trigger: 'axis', axisPointer: { type: 'shadow', shadowStyle: { color: 'rgba(12,69,149,.06)' } }, borderColor: '#e2e8f0',
      formatter: (items: { dataIndex: number }[]) => {
        const d = list[items[0]?.dataIndex ?? 0]
        if (!d) return ''
        const unit = tx('ساعة', 'h')
        const whole = wholeDay(d.breakdown + d.other)
        return `<div dir="${rtl ? 'rtl' : 'ltr'}"><b>${dayLabel(d.day)}</b><br/>${names.breakdown}: <b>${fmtNumber(d.breakdown)}</b> ${unit}<br/>${names.other}: <b>${fmtNumber(d.other)}</b> ${unit}${whole && `<br/>${whole}`}</div>`
      },
    },
    xAxis: { type: 'category', inverse: rtl, data: list.map((d) => dayLabel(d.day)), axisTick: { show: false }, axisLine: { lineStyle: { color: '#94a3b8' } }, axisLabel: { color: '#475569', fontSize: 12, hideOverlap: true } },
    yAxis: { type: 'value', position: rtl ? 'right' : 'left', splitNumber: 3, splitLine: { lineStyle: { color: '#e2e8f0' } }, axisLabel: { color: '#475569', fontSize: 12, formatter: (v: number) => fmtNumber(v) } },
    series: [{
      type: 'custom',
      encode: { x: 0, y: 3 },
      data: list.map((d, day) => [day, d.breakdown, d.other, d.breakdown + d.other]),
      renderItem: (_: unknown, api: { value: (i: number) => number; coord: (p: [number, number]) => [number, number]; size: (p: [number, number]) => [number, number] }) => {
        const [day, breakdown, other, total] = [api.value(0), api.value(1), api.value(2), api.value(3)]
        if (!total) return null
        const slot = api.size([1, 0])[0]
        const width = Math.min(26, slot * 0.62)
        const depth = Math.min(8, width * 0.4)
        const [center, floor] = api.coord([day, 0])
        const x = center - (width + depth) / 2
        const block = (from: number, hours: number, colors: { front: string; top: string; side: string }, lid: boolean) =>
          blockFaces(x, api.coord([day, from + hours])[1], width, from ? api.coord([day, from])[1] : floor, depth, lid)
            .map((face) => ({ type: 'polygon', shape: { points: face.points }, style: { fill: colors[face.key] } }))
        return {
          type: 'group',
          children: [
            ...(breakdown ? block(0, breakdown, BLOCK.breakdown, !other) : []),
            ...(other ? block(breakdown, other, BLOCK.other, true) : []),
            ...(day === top ? [{ type: 'text', style: { text: `${fmtNumber(total)} ${tx('س', 'h')}`, x: center, y: api.coord([day, total])[1] - depth - 5, textAlign: 'center', textVerticalAlign: 'bottom', fill: '#082957', font: '700 13px "Cairo Variable", Cairo, sans-serif' } }] : []),
          ],
        }
      },
    }],
  }
})

async function load() {
  const mine = ++request
  refreshing.value = true
  error.value = ''
  const to = new Date()
  const from = new Date(to.getFullYear(), to.getMonth(), to.getDate() - days.value + 1)
  const next = { from: dayKey(from), to: dayKey(to) }
  try {
    const [report, perDay] = await Promise.all([fetchMachineReport(from, to), fetchStopDays(next.from, next.to)])
    if (mine !== request) return
    rows.value = report
    stopDays.value = perDay
    range.value = next
  } catch (e) {
    if (mine === request) error.value = e instanceof Error ? e.message : String(e)
  } finally {
    if (mine === request) { loading.value = false; refreshing.value = false }
  }
}

watch(days, load)
watch(departments, (list) => { if (dept.value && !list.some((d) => d.code === dept.value)) dept.value = '' })
onMounted(() => {
  void load()
  if (!supabase) return
  channel = liveChannel('web-analytics-live')
  for (const table of ['machines', 'work_orders', 'downtime_logs', 'machine_internal_stops']) {
    channel.on('postgres_changes', { event: '*', schema: 'public', table }, () => liveRefresh.request())
  }
  channel.subscribe()
})
onUnmounted(() => { liveRefresh.dispose(); if (supabase && channel) void supabase.removeChannel(channel) })
</script>

<template>
  <section class="space-y-4">
    <header class="page-head !mb-0">
      <div>
        <h1>{{ tx('التحليلات', 'Analytics') }}</h1>
        <p class="sub">{{ tx('المصنع واقف فين، وبقاله قد إيه، وليه.', 'Where the plant stops, for how long, and why.') }}</p>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <div class="flex rounded-xl border border-slate-300 bg-white p-1" role="group" :aria-label="tx('الفترة', 'Period')">
          <button v-for="p in PERIODS" :key="p" type="button" class="period" :class="{ on: days === p }" :aria-pressed="days === p" @click="days = p">{{ p }} {{ tx('يوم', 'days') }}</button>
        </div>
        <button type="button" class="btn-outline" :disabled="refreshing" @click="load"><RefreshCw :size="14" :class="{ 'animate-spin': refreshing }" />{{ tx('تحديث', 'Refresh') }}</button>
      </div>
    </header>

    <div v-if="departments.length > 1" class="dept-chips">
      <button type="button" class="chip" :class="{ 'is-on': !dept }" :aria-pressed="!dept" @click="dept = ''">{{ tx('كل الأقسام', 'All departments') }}</button>
      <button v-for="d in departments" :key="d.code" type="button" class="chip" :class="{ 'is-on': dept === d.code }" :aria-pressed="dept === d.code" @click="dept = dept === d.code ? '' : d.code">{{ label(d.code) }}</button>
    </div>

    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <div v-if="loading" class="space-y-4" aria-busy="true"><div class="skeleton h-48 rounded-xl" /><div class="skeleton h-72 rounded-xl" /></div>
    <p v-else-if="!visible.length && !error" class="surface-card p-10 text-center text-sm text-slate-500">{{ tx('مفيش بيانات للعرض.', 'Nothing to show.') }}</p>

    <template v-else-if="visible.length">
      <div class="grid gap-4 xl:grid-cols-[1.4fr_1fr]">
        <RunSummary :summary="summary" :title="dept ? label(dept) : tx('كل الماكينات', 'All machines')" />
        <div class="grid grid-cols-2 gap-3">
          <StatTile :icon="OctagonAlert" tone="red" :value="summary.stoppedNow" :to="{ path: '/plant-floor', query: { status: 'down', ...(dept && { dept }) } }" :label="tx('واقفة دلوقتي', 'Stopped now')" :hint="`${tx('من', 'of')} ${summary.machines} ${tx('ماكينة', 'machines')}`" />
          <StatTile :icon="Wrench" tone="amber" :value="summary.breakdowns" :to="reportLink()" :label="tx('بلاغات أعطال', 'Breakdowns')" :hint="tx('في الفترة دي', 'in this period')" />
          <StatTile :icon="Timer" :value="summary.repairHours === null ? '—' : fmtDuration(summary.repairHours, locale.locale)" :to="reportLink()" :label="tx('متوسط مدة العطل', 'Average breakdown time')" :hint="summary.repairHours === null ? tx('مفيش عطل اتقفل لسه', 'No breakdown closed yet') : tx('من البلاغ لحد الإصلاح', 'from report to repair')" />
          <StatTile :icon="Activity" tone="emerald" :value="summary.hoursBetween === null ? '—' : fmtDuration(summary.hoursBetween, locale.locale)" :to="reportLink()" :label="tx('تشغيل بين كل عطلين', 'Run between breakdowns')" :hint="summary.hoursBetween === null ? tx('مفيش أعطال في الفترة', 'No breakdowns in this period') : tx('متوسط الماكينة الواحدة', 'average per machine')" />
        </div>
      </div>

      <article class="chart-card">
        <div class="flex flex-wrap items-center justify-between gap-x-6 gap-y-1">
          <h2 class="font-extrabold text-brand-navy">{{ tx('ساعات الوقوف كل يوم', 'Stopped hours per day') }}</h2>
          <ul class="flex gap-4 text-xs text-slate-600">
            <li class="flex items-center gap-1.5"><i class="fill-breakdown h-2.5 w-2.5 rounded-sm" />{{ tx('أعطال', 'Breakdowns') }}</li>
            <li class="flex items-center gap-1.5"><i class="fill-other h-2.5 w-2.5 rounded-sm" />{{ tx('توقف داخلي', 'Internal stops') }}</li>
          </ul>
        </div>
        <p v-if="hasTrend" class="mt-1 text-sm text-slate-600">{{ tx('أكتر يوم', 'Worst day') }}: <b class="text-brand-navy">{{ dayLabel(peak.day) }}</b><template v-if="wholeDay(peak.breakdown + peak.other)">، {{ wholeDay(peak.breakdown + peak.other) }}</template></p>
        <VChart v-if="hasTrend" class="mt-2 h-72 w-full" :option="trendOption" autoresize :aria-label="tx('رسم ساعات الوقوف كل يوم', 'Chart of stopped hours per day')" />
        <p v-else class="grid h-40 place-items-center text-sm text-slate-500">{{ tx('مفيش توقفات متسجلة في الفترة دي.', 'No stops were recorded in this period.') }}</p>
      </article>

      <div class="grid items-start gap-4" :class="departments.length > 1 ? 'xl:grid-cols-2' : ''">
        <article v-if="departments.length > 1" class="chart-card">
          <h2 class="font-extrabold text-brand-navy">{{ tx('ساعات الوقوف حسب القسم', 'Stopped hours by department') }}</h2>
          <ul class="mt-3 space-y-1">
            <li v-for="d in stoppedDepts" :key="d.code">
              <button type="button" class="rank" :class="{ on: dept === d.code }" :aria-pressed="dept === d.code" :title="`${tx('شغالة', 'Running')} ${d.percent}%`" @click="dept = dept === d.code ? '' : d.code">
                <span class="truncate text-start text-sm font-semibold text-slate-700">{{ label(d.code) }}</span>
                <BlockBar :share="d.hours / longestDept" />
                <span class="text-end tabular-nums"><b class="block text-base leading-tight text-brand-navy">{{ fmtNumber(d.hours) }} {{ tx('س', 'h') }}</b><small class="text-xs text-slate-500">{{ percentOf(d.hours, allDeptHours) }}</small></span>
              </button>
            </li>
          </ul>
          <p v-if="quietDepts" class="px-2 pt-2 text-sm text-slate-500">{{ tx(`${quietDepts} أقسام من غير أي توقف متسجل`, `${quietDepts} departments without a recorded stop`) }}</p>
        </article>

        <article class="chart-card">
          <h2 class="font-extrabold text-brand-navy">{{ tx('نوع الأعطال', 'Breakdown types') }}</h2>
          <ul v-if="summary.breakdowns" class="mt-3 space-y-1">
            <li v-for="t in breakdownTypes" :key="t.key"><RouterLink :to="reportLink(t.key)" class="rank">
              <span class="truncate text-sm font-semibold text-slate-700">{{ t.label }}</span>
              <BlockBar :share="t.count / mostOfType" />
              <span class="text-end tabular-nums"><b class="block text-base leading-tight text-brand-navy">{{ t.count }}</b><small class="text-xs text-slate-500">{{ percentOf(t.count, summary.breakdowns) }}</small></span>
            </RouterLink></li>
          </ul>
          <p v-else class="grid h-28 place-items-center text-sm text-slate-500">{{ tx('مفيش بلاغات أعطال في الفترة دي.', 'No breakdowns in this period.') }}</p>
        </article>
      </div>

      <article class="surface-card overflow-hidden">
        <div class="flex items-center justify-between gap-3 px-5 py-4">
          <h2 class="font-extrabold text-brand-navy">{{ tx('أكتر ماكينات وقفت', 'Most stopped machines') }}</h2>
          <RouterLink :to="reportLink()" class="text-sm font-bold text-brand hover:underline">{{ tx('افتح التقرير', 'Open the report') }}</RouterLink>
        </div>
        <MachineStopList v-if="worst.length" :rows="worst" :show-department="!dept && departments.length > 1" show-status class="border-t border-slate-100" />
        <p v-else class="border-t border-slate-100 px-5 py-8 text-center text-sm text-slate-500">{{ tx('مفيش ماكينة وقفت في الفترة دي.', 'No machine stopped in this period.') }}</p>
      </article>

      <p class="px-1 text-xs text-slate-500">{{ tx('الساعات محسوبة على مدار اليوم كله (24 ساعة)، من بلاغات الأعطال والتوقفات المتسجلة.', 'Hours cover the full 24-hour day and come from recorded breakdowns and stops.') }}</p>
    </template>
  </section>
</template>

<style scoped>
.dept-chips { display: flex; gap: .5rem; overflow-x: auto; scrollbar-width: none; }
.dept-chips .chip { flex-shrink: 0; }
@media (min-width: 640px) { .dept-chips { flex-wrap: wrap; } }
.period { border-radius: .55rem; padding: .4rem .8rem; font-size: .8rem; font-weight: 700; color: #475569; transition: background-color .15s ease, color .15s ease; }
.period:hover { color: #0C4595; }
.period.on { background: #082957; color: #fff; }
.rank { display: grid; width: 100%; grid-template-columns: minmax(5rem, 9rem) minmax(0, 1fr) 4.75rem; align-items: center; gap: .75rem; border-radius: .5rem; padding: .45rem .5rem; }
.rank { cursor: pointer; transition: background-color .15s ease; }
.rank:hover, .rank:focus-visible, .rank.on { background: #f1f6fd; }
</style>
