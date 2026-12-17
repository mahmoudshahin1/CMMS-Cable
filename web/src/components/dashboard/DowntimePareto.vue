<script setup lang="ts">
import { computed } from 'vue'
import VChart from 'vue-echarts'
import { use } from 'echarts/core'
import { BarChart, LineChart } from 'echarts/charts'
import { GridComponent, MarkLineComponent, TooltipComponent } from 'echarts/components'
import { CanvasRenderer } from 'echarts/renderers'
import { useLocaleStore } from '../../stores/locale'
import type { ParetoRow } from '../../lib/dashboard'

use([BarChart, LineChart, GridComponent, TooltipComponent, MarkLineComponent, CanvasRenderer])

// Pareto of downtime causes: bars = stop minutes per cause (largest first),
// line = running share of ALL downtime, dashed guide at 80%.

const props = defineProps<{ rows: ParetoRow[]; totalMinutes: number }>()
const locale = useLocaleStore()
const ar = computed(() => locale.locale === 'ar')
const fmt = (v: number, digits = 0) => v.toLocaleString(ar.value ? 'ar-EG' : 'en-US', { maximumFractionDigits: digits })
const hours = (minutes: number) => minutes / 60

const cumulative = computed(() => {
  let run = 0
  return props.rows.map((row) => {
    run += row.minutes
    return props.totalMinutes > 0 ? Math.round((run / props.totalMinutes) * 100) : 0
  })
})

const option = computed(() => {
  const rtl = ar.value
  const pct = cumulative.value
  return {
    textStyle: { fontFamily: 'Cairo Variable, Cairo, sans-serif' },
    grid: { top: 28, bottom: 8, left: 8, right: 8, containLabel: true },
    tooltip: {
      trigger: 'axis',
      axisPointer: { type: 'shadow' },
      formatter: (items: { dataIndex: number }[]) => {
        const i = items[0]?.dataIndex ?? 0
        const row = props.rows[i]
        if (!row) return ''
        const h = rtl ? 'س' : 'h'
        const ev = rtl ? 'مرة' : 'events'
        const cum = rtl ? 'المتراكم' : 'cumulative'
        return `<b>${row.label}</b><br/>${fmt(hours(row.minutes), 1)} ${h} · ${fmt(row.events)} ${ev}<br/>${cum}: ${fmt(pct[i] ?? 0)}%`
      },
    },
    xAxis: {
      type: 'category',
      inverse: rtl,
      data: props.rows.map((r) => r.label),
      axisTick: { show: false },
      axisLine: { lineStyle: { color: '#cbd5e1' } },
      axisLabel: { color: '#475569', fontSize: 11, interval: 0, width: 80, overflow: 'truncate' },
    },
    yAxis: [
      {
        type: 'value',
        position: rtl ? 'right' : 'left',
        splitLine: { lineStyle: { color: '#eef2f7' } },
        axisLabel: { color: '#94a3b8', fontSize: 10, formatter: (v: number) => fmt(hours(v), 0) },
      },
      {
        type: 'value',
        position: rtl ? 'left' : 'right',
        min: 0,
        max: 100,
        splitLine: { show: false },
        axisLabel: { color: '#94a3b8', fontSize: 10, formatter: '{value}%' },
      },
    ],
    series: [
      {
        type: 'bar',
        barMaxWidth: 46,
        data: props.rows.map((r, i) => ({
          value: r.minutes,
          itemStyle: { color: (pct[i - 1] ?? 0) < 80 ? '#0C4595' : '#8aa6d6', borderRadius: [4, 4, 0, 0] },
        })),
        label: { show: true, position: 'top', color: '#0a2540', fontWeight: 700, fontSize: 11, formatter: (p: { value: number }) => fmt(hours(p.value), 1) },
      },
      {
        type: 'line',
        yAxisIndex: 1,
        data: pct,
        symbol: 'circle',
        symbolSize: 7,
        lineStyle: { color: '#F04E37', width: 2 },
        itemStyle: { color: '#fff', borderColor: '#F04E37', borderWidth: 2 },
        label: { show: true, position: 'top', color: '#c2321f', fontWeight: 800, fontSize: 10, formatter: '{c}%' },
        markLine: {
          silent: true,
          symbol: 'none',
          lineStyle: { color: '#F04E37', type: 'dashed', opacity: 0.55 },
          label: { show: false },
          data: [{ yAxis: 80 }],
        },
      },
    ],
  }
})
</script>

<template>
  <VChart class="h-64 w-full" :option="option" autoresize :aria-label="ar ? 'رسم باريتو لأسباب التوقف' : 'Pareto chart of downtime causes'" />
</template>
