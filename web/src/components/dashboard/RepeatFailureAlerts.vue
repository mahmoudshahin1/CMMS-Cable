<script setup lang="ts">
import { RouterLink } from 'vue-router'
import { AlertOctagon, ArrowLeft, ArrowRight } from 'lucide-vue-next'
import type { RepeatFailureRow } from '../../lib/dashboard'
import { departmentLabel } from '../../lib/workOrders'
import { useDeptScopeStore } from '../../stores/deptScope'
import { useLocaleStore } from '../../stores/locale'

defineProps<{
  alerts: RepeatFailureRow[]
}>()

const deptScope = useDeptScopeStore()
const locale = useLocaleStore()
const t = (key: string) => locale.t(`dashboard.${key}`)
</script>

<template>
  <section
    v-if="alerts.length > 0"
    class="rounded-2xl border border-red-200 bg-red-50/90 p-4 text-red-950 shadow-sm"
    role="alert"
  >
    <div class="mb-2.5 flex items-center gap-2">
      <AlertOctagon :size="18" class="shrink-0 text-red-600" />
      <h2 class="text-sm font-extrabold text-red-800">
        {{ t('repeatFailureTitle') }} ({{ alerts.length }})
      </h2>
    </div>
    <ul class="space-y-1.5">
      <li
        v-for="row in alerts"
        :key="`${row.machine_id}-${row.failure_code}`"
        class="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white/80 px-3 py-2 text-xs"
      >
        <div class="flex min-w-0 flex-wrap items-center gap-2">
          <span dir="ltr" class="rounded bg-red-100 px-2 py-0.5 font-mono font-bold text-red-800">
            {{ row.code }}
          </span>
          <span class="font-bold text-slate-900">{{ row.name }}</span>
          <span class="text-slate-500">({{ departmentLabel(row.department, locale.locale) }})</span>
          <span
            v-if="deptScope.isOtherDept(row.department)"
            class="rounded-full bg-amber-100 px-2 py-0.5 text-[10px] font-bold text-amber-800"
          >
            {{ locale.t('deptScope.otherDeptBadge') }}
          </span>
          <span class="font-semibold text-red-700" dir="auto">
            {{ row.failure_name_ar }} · <span dir="ltr" class="font-mono">{{ row.failure_code }}</span>
          </span>
          <span class="rounded-full bg-red-600 px-2 py-0.5 text-[11px] font-extrabold text-white">
            × {{ row.occurrences }} / 30d
          </span>
        </div>
        <RouterLink
          :to="`/machines/${encodeURIComponent(row.code || row.machine_id)}`"
          class="inline-flex shrink-0 items-center gap-1 font-bold text-red-700 hover:underline"
        >
          <span>{{ t('openMachine') }}</span>
          <ArrowLeft v-if="locale.direction === 'rtl'" :size="13" />
          <ArrowRight v-else :size="13" />
        </RouterLink>
      </li>
    </ul>
  </section>
</template>
