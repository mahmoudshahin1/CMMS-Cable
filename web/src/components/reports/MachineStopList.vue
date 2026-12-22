<script setup lang="ts">
import { RouterLink } from 'vue-router'
import { useLocaleStore } from '../../stores/locale'
import type { MachineReportRow } from '../../lib/machineReports'
import { fmtDuration, isStoppedNow, runningPercent, splitOf, stoppedHours } from '../../lib/machineReportStats'
import { departmentLabel } from '../../lib/workOrders'
import HoursBar from './HoursBar.vue'

// Machines that lost time, one line each: who, how long, why, and the share that was left for running.
defineProps<{ rows: readonly MachineReportRow[]; showDepartment?: boolean; showStatus?: boolean }>()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)

function breakdownCount(n: number): string {
  if (locale.locale !== 'ar') return `${n} ${n === 1 ? 'breakdown' : 'breakdowns'}`
  if (n === 1) return 'بلاغ عطل واحد'
  if (n === 2) return 'بلاغين أعطال'
  return n <= 10 ? `${n} بلاغات أعطال` : `${n} بلاغ عطل`
}

function reasons(row: MachineReportRow): string {
  const types = [
    [row.mechanical_count, tx('ميكانيكا', 'mechanical')],
    [row.electrical_count, tx('كهرباء', 'electrical')],
    [row.both_count, tx('ميكانيكا وكهرباء', 'both')],
  ].filter(([count]) => count).map(([count, label]) => (Number(count) > 1 ? `${label} ${count}` : label)).join(tx('، ', ', '))
  const parts: string[] = []
  if (row.breakdown_count) parts.push(`${breakdownCount(row.breakdown_count)}${types ? ` (${types})` : ''}`)
  else if (row.downtime_hours >= 0.1) parts.push(tx('عطل مستمر من قبل الفترة', 'Breakdown carried over'))
  if (row.internal_stop_count) parts.push(`${row.internal_stop_count} ${tx('توقف داخلي', 'internal stops')}`)
  return parts.join(' · ')
}
</script>

<template>
  <ul class="divide-y divide-slate-100">
    <li v-for="row in rows" :key="row.machine_id">
      <RouterLink :to="`/machines/${encodeURIComponent(row.machine_id)}`" class="stop-row" :data-testid="`stop-row-${row.code}`">
        <span class="min-w-0">
          <span class="flex items-center gap-2">
            <b class="truncate text-sm text-brand-navy" dir="ltr">{{ row.code }}<span v-if="row.name && row.name !== row.code" class="font-semibold text-slate-600"> · {{ row.name }}</span></b>
            <span v-if="showStatus && isStoppedNow(row)" class="shrink-0 rounded-full bg-red-50 px-2 py-0.5 text-[11px] font-bold text-red-700">{{ tx('واقفة دلوقتي', 'Stopped now') }}</span>
          </span>
          <span class="mt-0.5 block truncate text-xs text-slate-500"><template v-if="showDepartment">{{ departmentLabel(row.department, locale.locale) }} · </template>{{ reasons(row) }}</span>
        </span>
        <span class="bar"><HoursBar :split="splitOf(row)" /><small class="mt-1 block text-xs text-slate-500">{{ tx('شغالة', 'Running') }} {{ runningPercent(splitOf(row)) }}%</small></span>
        <span class="whitespace-nowrap text-end text-sm font-extrabold text-brand-navy">{{ fmtDuration(stoppedHours(splitOf(row)), locale.locale) }}</span>
      </RouterLink>
    </li>
  </ul>
</template>

<style scoped>
.stop-row { display: grid; grid-template-columns: minmax(0, 1fr) auto; align-items: center; gap: .35rem 1rem; padding: .7rem 1.1rem; transition: background-color .15s ease; }
.stop-row:hover { background: #f5f8fd; }
.stop-row .bar { grid-column: 1 / -1; grid-row: 2; }
@media (min-width: 768px) {
  .stop-row { grid-template-columns: minmax(0, 1.2fr) minmax(0, 1fr) 6.5rem; }
  .stop-row .bar { grid-column: auto; grid-row: auto; }
}
</style>
