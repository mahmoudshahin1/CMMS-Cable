<script setup lang="ts">
import { computed } from 'vue'
import { useLocaleStore } from '../../stores/locale'
import { fmtNumber, runningPercent, stoppedHours, type HoursSplit } from '../../lib/machineReportStats'

// One bar for one stretch of time: running, breakdown and other stops, with a 2px gap between the parts.
const props = withDefaults(defineProps<{ split: HoursSplit; size?: 'thin' | 'tall' }>(), { size: 'thin' })
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)

const parts = computed(() => {
  const total = props.split.running + stoppedHours(props.split)
  return [
    { key: 'run', label: tx('تشغيل', 'Running'), hours: props.split.running },
    { key: 'breakdown', label: tx('أعطال', 'Breakdowns'), hours: props.split.breakdown },
    { key: 'other', label: tx('توقف داخلي', 'Internal stops'), hours: props.split.other },
  ].filter((p) => p.hours >= 0.05).map((p) => ({ ...p, share: total > 0 ? (p.hours / total) * 100 : 0 }))
})
const text = computed(() => parts.value.map((p) => `${p.label}: ${fmtNumber(p.hours)} ${tx('ساعة', 'h')} (${fmtNumber(p.share)}%)`).join(' · '))
</script>

<template>
  <div class="hours-bar" :class="size" role="img" :aria-label="text">
    <span v-for="p in parts" :key="p.key" class="part" :class="`fill-${p.key}`" :style="{ flexGrow: Math.max(p.share, 0.6) }" :title="`${p.label}: ${fmtNumber(p.hours)} ${tx('ساعة', 'h')} (${fmtNumber(p.share)}%)`">
      <b v-if="size === 'tall' && p.share >= 9">{{ p.key === 'run' ? runningPercent(split) : Math.round(p.share) }}%</b>
    </span>
  </div>
</template>

<style scoped>
.hours-bar { display: flex; gap: 2px; width: 100%; transform-origin: left; animation: grow .55s cubic-bezier(.2,.75,.25,1) backwards; }
[dir='rtl'] .hours-bar { transform-origin: right; }
.part { flex-basis: 0; min-width: 3px; transition: filter .15s ease; }
.part:hover { filter: brightness(1.08); }
.thin { height: 8px; }
.thin .part:first-child { border-start-start-radius: 4px; border-end-start-radius: 4px; }
.thin .part:last-child { border-start-end-radius: 4px; border-end-end-radius: 4px; }
/* The tall bar is a beam: each part has a lit top edge, and the last one a shaded end. */
.tall { height: 34px; padding-top: 8px; padding-inline-end: 8px; }
.tall .part { position: relative; }
.tall .part::before { position: absolute; inset: -8px 0 auto; height: 8px; content: ''; background: inherit; filter: brightness(1.45) saturate(.72); transform: skewX(-45deg); transform-origin: bottom; }
.tall .part:last-child::after { position: absolute; inset-block: 0; inset-inline-start: 100%; width: 8px; content: ''; background: inherit; filter: brightness(.68); transform: skewY(-45deg); transform-origin: left; }
[dir='rtl'] .tall .part::before { transform: skewX(45deg); }
[dir='rtl'] .tall .part:last-child::after { transform: skewY(45deg); transform-origin: right; }
.tall b { padding-inline-start: .55rem; font-size: .8rem; line-height: 26px; color: #fff; white-space: nowrap; }
@keyframes grow { from { transform: scaleX(0); } }
</style>
