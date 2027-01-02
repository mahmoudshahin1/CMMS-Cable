<script setup lang="ts">
import { computed } from 'vue'
import { useLocaleStore } from '../../stores/locale'
import { fmtNumber, runningPercent, type ReportSummary } from '../../lib/machineReportStats'
import HoursBar from './HoursBar.vue'

// The headline of both report pages: how much of the time the machines ran, and what took the rest.
const props = defineProps<{ summary: ReportSummary; title: string; single?: boolean; /** Internal stops this person is not shown: a zero would be untrue. */ hideInternal?: boolean }>()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const legend = computed(() => [
  { key: 'run', label: tx('تشغيل', 'Running'), hours: props.summary.running },
  { key: 'breakdown', label: tx('أعطال', 'Breakdowns'), hours: props.summary.breakdown },
  { key: 'other', label: tx('توقف داخلي', 'Internal stops'), hours: props.summary.other },
].filter((item) => item.key !== 'other' || !props.hideInternal))
</script>

<template>
  <article class="surface-card p-5" data-testid="run-summary">
    <p class="text-sm font-bold text-slate-600">{{ title }}</p>
    <div class="mt-1 flex flex-wrap items-baseline gap-x-3">
      <p class="text-5xl font-extrabold tracking-tight text-brand-navy" data-testid="run-percent">{{ runningPercent(summary) }}%</p>
      <p class="text-sm text-slate-500">{{ tx('من الوقت شغالة', 'of the time running') }}<template v-if="!single"> · {{ summary.machines }} {{ tx('ماكينة', 'machines') }}</template></p>
    </div>
    <HoursBar :split="summary" size="tall" class="mt-4" />
    <ul class="mt-3 flex flex-wrap gap-x-6 gap-y-2 text-sm">
      <li v-for="item in legend" :key="item.key" class="flex items-center gap-2 text-slate-600">
        <i class="h-2.5 w-2.5 rounded-sm" :class="`fill-${item.key}`" aria-hidden="true" />
        {{ item.label }} <b class="text-brand-navy">{{ fmtNumber(item.hours) }}</b> {{ tx('س', 'h') }}
      </li>
    </ul>
  </article>
</template>
