<script setup lang="ts">
import { computed } from 'vue'
import VChart from 'vue-echarts'
import { use } from 'echarts/core'
import { CustomChart } from 'echarts/charts'
import { GridComponent, TooltipComponent } from 'echarts/components'
import { CanvasRenderer } from 'echarts/renderers'
import { BLOCK, blockFaces } from '../../lib/blockChart'
import { fmtNumber } from '../../lib/machineReportStats'
import { useLocaleStore } from '../../stores/locale'

// Stopped hours of each day as solid blocks: breakdowns below, internal stops on top.
use([CustomChart, GridComponent, TooltipComponent, CanvasRenderer])

const props = defineProps<{ days: { day: string; breakdown: number; other: number }[]; /** Internal stops this person is not shown. */ hideInternal?: boolean }>()
const locale = useLocaleStore()
const ar = computed(() => locale.locale === 'ar')
const tx = (a: string, e: string) => (ar.value ? a : e)
const trend = computed(() => props.days)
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
        return `<div dir="${rtl ? 'rtl' : 'ltr'}"><b>${dayLabel(d.day)}</b><br/>${names.breakdown}: <b>${fmtNumber(d.breakdown)}</b> ${unit}${props.hideInternal ? '' : `<br/>${names.other}: <b>${fmtNumber(d.other)}</b> ${unit}`}${whole && `<br/>${whole}`}</div>`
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
</script>

<template>
  <article class="chart-card">
    <div class="flex flex-wrap items-center justify-between gap-x-6 gap-y-1">
      <h2 class="font-extrabold text-brand-navy">{{ tx('ساعات الوقوف كل يوم', 'Stopped hours per day') }}</h2>
      <ul class="flex gap-4 text-xs text-slate-600">
        <li class="flex items-center gap-1.5"><i class="fill-breakdown h-2.5 w-2.5 rounded-sm" />{{ tx('أعطال', 'Breakdowns') }}</li>
        <li v-if="!hideInternal" class="flex items-center gap-1.5"><i class="fill-other h-2.5 w-2.5 rounded-sm" />{{ tx('توقف داخلي', 'Internal stops') }}</li>
      </ul>
    </div>
    <p v-if="hasTrend" class="mt-1 text-sm text-slate-600">{{ tx('أكتر يوم', 'Worst day') }}: <b class="text-brand-navy">{{ dayLabel(peak.day) }}</b><template v-if="wholeDay(peak.breakdown + peak.other)">، {{ wholeDay(peak.breakdown + peak.other) }}</template></p>
    <VChart v-if="hasTrend" class="mt-2 h-72 w-full" :option="trendOption" autoresize :aria-label="tx('رسم ساعات الوقوف كل يوم', 'Chart of stopped hours per day')" />
    <p v-else class="grid h-40 place-items-center text-sm text-slate-500">{{ tx('مفيش توقفات متسجلة في الفترة دي.', 'No stops were recorded in this period.') }}</p>
  </article>
</template>
