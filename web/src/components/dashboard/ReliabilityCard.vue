<script setup lang="ts">
import { computed } from 'vue'
import { RouterLink } from 'vue-router'
import { Activity, Award, TrendingDown } from 'lucide-vue-next'
import {
  formatMtbfHours,
  formatMttrMinutes,
  type DepartmentReliabilityRow,
  type MachineReliabilityRow,
} from '../../lib/dashboard'
import { departmentLabel } from '../../lib/workOrders'
import { useDeptScopeStore } from '../../stores/deptScope'
import { useLocaleStore } from '../../stores/locale'

const props = defineProps<{
  departments: DepartmentReliabilityRow[]
  machines: MachineReliabilityRow[]
}>()

const deptScope = useDeptScopeStore()
const locale = useLocaleStore()
const t = (key: string) => locale.t(`dashboard.${key}`)

const machinesWithFailures = computed(() =>
  props.machines.filter((m) => Number(m.failures) > 0 && m.mtbf_hours !== null),
)

const bestMachine = computed(() => {
  if (!machinesWithFailures.value.length) return null
  return [...machinesWithFailures.value].sort(
    (a, b) => Number(b.mtbf_hours) - Number(a.mtbf_hours),
  )[0]
})

const worstMachine = computed(() => {
  if (!machinesWithFailures.value.length) return null
  return [...machinesWithFailures.value].sort(
    (a, b) => Number(a.mtbf_hours) - Number(b.mtbf_hours),
  )[0]
})
</script>

<template>
  <section class="chart-card rise-in min-w-0">
    <div class="mb-4 flex flex-wrap items-end justify-between gap-2">
      <div>
        <h2 class="flex items-center gap-2 font-extrabold text-brand-navy">
          <Activity :size="17" class="text-brand" />
          <span>{{ t('reliabilityTitle') }}</span>
        </h2>
        <p class="mt-1 text-xs text-slate-400">{{ t('reliabilitySubtitle') }}</p>
      </div>
    </div>

    <div class="grid gap-4 lg:grid-cols-[1.6fr_1fr]">
      <div class="overflow-x-auto">
        <table class="w-full min-w-[380px] text-xs">
          <thead>
            <tr class="border-b border-slate-200 text-slate-500">
              <th class="px-2.5 py-2 text-start font-bold">{{ t('department') }}</th>
              <th class="px-2.5 py-2 text-end font-bold">{{ t('failures90d') }}</th>
              <th class="px-2.5 py-2 text-end font-bold">MTBF</th>
              <th class="px-2.5 py-2 text-end font-bold">MTTR</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-slate-100">
            <tr v-for="dept in departments" :key="dept.department">
              <td class="px-2.5 py-2 font-semibold text-slate-700">
                {{ departmentLabel(dept.department, locale.locale) }}
                <span
                  v-if="deptScope.isOtherDept(dept.department)"
                  class="ms-1.5 rounded-full bg-amber-100 px-2 py-0.5 text-[10px] font-bold text-amber-800"
                >
                  {{ locale.t('deptScope.otherDeptBadge') }}
                </span>
              </td>
              <td class="px-2.5 py-2 text-end tabular-nums text-slate-600">
                {{ dept.failures }}
              </td>
              <td class="px-2.5 py-2 text-end font-bold tabular-nums text-brand-navy" dir="ltr">
                {{ formatMtbfHours(dept.mtbf_hours, locale.locale) }}
              </td>
              <td class="px-2.5 py-2 text-end font-semibold tabular-nums text-slate-700" dir="ltr">
                {{ formatMttrMinutes(dept.mttr_minutes, locale.locale) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-1">
        <div class="rounded-xl border border-emerald-200/80 bg-emerald-50/60 p-3.5">
          <p class="flex items-center gap-1.5 text-[11px] font-bold text-emerald-700">
            <Award :size="14" />
            <span>{{ t('bestMachine') }}</span>
          </p>
          <template v-if="bestMachine">
            <RouterLink
              :to="`/machines/${encodeURIComponent(bestMachine.code || bestMachine.machine_id)}`"
              class="mt-1.5 flex items-center gap-1.5 truncate text-sm font-extrabold text-brand-navy hover:underline"
            >
              <span class="truncate">{{ bestMachine.code }} — {{ bestMachine.name }}</span>
              <span
                v-if="deptScope.isOtherDept(bestMachine.department)"
                class="shrink-0 rounded-full bg-amber-100 px-2 py-0.5 text-[10px] font-bold text-amber-800"
              >
                {{ locale.t('deptScope.otherDeptBadge') }}
              </span>
            </RouterLink>
            <p class="mt-1 text-xs font-semibold text-emerald-800" dir="ltr">
              MTBF: {{ formatMtbfHours(bestMachine.mtbf_hours, locale.locale) }} · MTTR: {{ formatMttrMinutes(bestMachine.mttr_minutes, locale.locale) }}
            </p>
          </template>
          <p v-else class="mt-1.5 text-sm font-bold text-slate-400">—</p>
        </div>

        <div class="rounded-xl border border-red-200/80 bg-red-50/60 p-3.5">
          <p class="flex items-center gap-1.5 text-[11px] font-bold text-red-700">
            <TrendingDown :size="14" />
            <span>{{ t('worstMachine') }}</span>
          </p>
          <template v-if="worstMachine">
            <RouterLink
              :to="`/machines/${encodeURIComponent(worstMachine.code || worstMachine.machine_id)}`"
              class="mt-1.5 flex items-center gap-1.5 truncate text-sm font-extrabold text-brand-navy hover:underline"
            >
              <span class="truncate">{{ worstMachine.code }} — {{ worstMachine.name }}</span>
              <span
                v-if="deptScope.isOtherDept(worstMachine.department)"
                class="shrink-0 rounded-full bg-amber-100 px-2 py-0.5 text-[10px] font-bold text-amber-800"
              >
                {{ locale.t('deptScope.otherDeptBadge') }}
              </span>
            </RouterLink>
            <p class="mt-1 text-xs font-semibold text-red-800" dir="ltr">
              MTBF: {{ formatMtbfHours(worstMachine.mtbf_hours, locale.locale) }} · MTTR: {{ formatMttrMinutes(worstMachine.mttr_minutes, locale.locale) }}
            </p>
          </template>
          <p v-else class="mt-1.5 text-sm font-bold text-slate-400">—</p>
        </div>
      </div>
    </div>
  </section>
</template>
