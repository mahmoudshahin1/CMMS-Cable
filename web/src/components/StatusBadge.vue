<script setup lang="ts">
import { MACHINE_TONE } from '../lib/isoLookup'
import { useLocaleStore } from '../stores/locale'
const props = defineProps<{ status: string; dotOnly?: boolean; onDark?: boolean; solid?: boolean }>()
const locale = useLocaleStore()
const labels: Record<string, string> = { running: 'شغالة', idle: 'واقفة مؤقتًا', downtimeProcess: 'واقفة', downtimeMaintenance: 'عليها عطل', underRepair: 'بتتصلح', partial: 'شغالة جزئي', preventiveMaintenance: 'صيانة وقائية', offline: 'غير متصلة' }
const labelsEn: Record<string, string> = { running: 'Running', idle: 'Idle', downtimeProcess: 'Stopped', downtimeMaintenance: 'Breakdown', underRepair: 'Under repair', partial: 'Runs in part', preventiveMaintenance: 'Preventive maintenance', offline: 'Offline' }
const colors: Record<string, string> = { running: 'bg-status-running/10 text-emerald-800', idle: 'bg-status-idle/10 text-amber-800', downtimeProcess: 'bg-status-downProcess/10 text-orange-800', downtimeMaintenance: 'bg-status-downMaintenance/10 text-red-800', underRepair: 'bg-status-underRepair/10 text-violet-800', partial: 'bg-cyan-100 text-cyan-900', preventiveMaintenance: 'bg-status-idle/10 text-amber-800', offline: 'bg-slate-200 text-slate-600' }
const darkColors: Record<string, string> = { running: 'bg-emerald-500/25 text-emerald-100 ring-1 ring-emerald-300/40', idle: 'bg-amber-400/25 text-amber-100 ring-1 ring-amber-300/40', downtimeProcess: 'bg-orange-500/25 text-orange-100 ring-1 ring-orange-300/40', downtimeMaintenance: 'bg-red-500/25 text-red-100 ring-1 ring-red-300/40', underRepair: 'bg-violet-500/25 text-violet-100 ring-1 ring-violet-300/40', partial: 'bg-cyan-500/25 text-cyan-100 ring-1 ring-cyan-300/40', preventiveMaintenance: 'bg-amber-400/25 text-amber-100 ring-1 ring-amber-300/40', offline: 'bg-white/15 text-slate-100 ring-1 ring-white/25' }
const dots: Record<string, string> = { running: 'bg-status-running', idle: 'bg-status-idle', downtimeProcess: 'bg-status-downProcess', downtimeMaintenance: 'bg-status-downMaintenance', underRepair: 'bg-status-underRepair', partial: 'bg-cyan-700', preventiveMaintenance: 'bg-status-idle', offline: 'bg-status-offline' }
</script>
<template>
  <span v-if="props.dotOnly" class="relative inline-flex h-2.5 w-2.5">
    <span class="relative h-2.5 w-2.5 rounded-full" :class="dots[props.status] ?? 'bg-slate-300'"></span>
  </span>
  <span v-else-if="props.solid" class="inline-flex items-center rounded-full px-3 py-1 text-xs font-bold text-white" :style="{ background: MACHINE_TONE(props.status) }">{{ (locale.locale === 'ar' ? labels : labelsEn)[props.status] ?? props.status }}</span>
  <span v-else class="inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-semibold" :class="(props.onDark ? darkColors[props.status] : colors[props.status]) ?? (props.onDark ? 'bg-white/15 text-white ring-1 ring-white/25' : 'bg-slate-100 text-slate-700')">
    <span class="h-1.5 w-1.5 shrink-0 rounded-full" :class="dots[props.status] ?? 'bg-slate-400'"></span>
    {{ (locale.locale === 'ar' ? labels : labelsEn)[props.status] ?? props.status }}
  </span>
</template>
