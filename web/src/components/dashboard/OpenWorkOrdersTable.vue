<script setup lang="ts">
import { computed } from 'vue'
import { RouterLink } from 'vue-router'
import { ClipboardList } from 'lucide-vue-next'
import { isOrderOverdue, sortOpenWorkOrders, type OpenWorkOrderRow } from '../../lib/dashboard'
import { formatDateTime, priorityInfo, statusClass, statusLabel } from '../../lib/workOrders'
import { useDeptScopeStore } from '../../stores/deptScope'
import { useLocaleStore } from '../../stores/locale'

const props = defineProps<{
  orders: OpenWorkOrderRow[]
  nowMs?: number
}>()

const deptScope = useDeptScopeStore()
const locale = useLocaleStore()
const t = (key: string) => locale.t(`dashboard.${key}`)

const sorted = computed(() => sortOpenWorkOrders(props.orders, props.nowMs ?? Date.now()).slice(0, 15))
</script>

<template>
  <article class="chart-card rise-in min-w-0 overflow-hidden !p-0">
    <div class="flex flex-wrap items-center justify-between gap-2 p-5 pb-3">
      <div>
        <h2 class="flex items-center gap-2 font-extrabold text-brand-navy">
          <ClipboardList :size="17" class="text-brand" />
          <span>{{ t('openOrdersTableTitle') }}</span>
          <span class="rounded-full bg-slate-100 px-2 py-0.5 text-xs font-bold text-slate-600">
            {{ orders.length }}
          </span>
        </h2>
        <p class="mt-1 text-xs text-slate-400">{{ t('openOrdersTableSubtitle') }}</p>
      </div>
      <RouterLink to="/work-orders" class="rounded-lg px-2 py-1 text-xs font-bold text-brand-dark hover:bg-brand-50">
        {{ t('viewAllOrders') }}
      </RouterLink>
    </div>

    <p v-if="!sorted.length" class="border-t border-dashed p-8 text-center text-sm text-slate-400">
      {{ t('noOpenOrders') }}
    </p>

    <div v-else class="overflow-x-auto border-t border-slate-100">
      <table class="w-full min-w-[520px] text-xs">
        <thead>
          <tr class="border-b border-slate-100 bg-slate-50/70 text-slate-500">
            <th class="px-4 py-2.5 text-start font-bold">{{ locale.t('workOrders.heading') }}</th>
            <th class="px-3 py-2.5 text-start font-bold">{{ locale.t('workOrders.machine') }}</th>
            <th class="px-3 py-2.5 text-start font-bold">{{ locale.t('workOrders.priority') }}</th>
            <th class="px-3 py-2.5 text-start font-bold">{{ locale.t('workOrders.status') }}</th>
            <th class="px-4 py-2.5 text-end font-bold">{{ t('dueDate') }}</th>
          </tr>
        </thead>
        <tbody class="divide-y divide-slate-100">
          <tr
            v-for="wo in sorted"
            :key="wo.id"
            :class="isOrderOverdue(wo, nowMs ?? Date.now()) ? 'bg-red-50/85' : 'hover:bg-sky-50/50'"
          >
            <td class="px-4 py-2.5">
              <RouterLink
                :to="`/work-orders/${wo.id}`"
                class="block max-w-[240px] truncate font-bold text-brand-navy hover:underline"
                dir="auto"
              >
                {{ wo.title || wo.id.slice(0, 8) }}
              </RouterLink>
            </td>
            <td class="px-3 py-2.5 font-mono font-semibold text-slate-600" dir="ltr">
              {{ wo.machine?.code || '—' }}
              <span
                v-if="deptScope.isOtherDept(wo.machine?.department)"
                class="ms-1.5 rounded-full bg-amber-100 px-2 py-0.5 font-sans text-[10px] font-bold text-amber-800"
                dir="auto"
              >
                {{ locale.t('deptScope.otherDeptBadge') }}
              </span>
            </td>
            <td class="px-3 py-2.5">
              <span
                class="rounded-full px-2 py-0.5 text-[10px] font-bold"
                :class="priorityInfo(wo.priority, locale.locale).className"
              >
                {{ priorityInfo(wo.priority, locale.locale).label }}
              </span>
            </td>
            <td class="px-3 py-2.5">
              <span class="rounded-full px-2 py-0.5 text-[10px] font-bold" :class="statusClass(wo.status)">
                {{ statusLabel(wo.status, locale.locale) }}
              </span>
            </td>
            <td
              class="px-4 py-2.5 text-end tabular-nums"
              :class="isOrderOverdue(wo, nowMs ?? Date.now()) ? 'font-extrabold text-red-700' : 'text-slate-500'"
            >
              {{ wo.due_at ? formatDateTime(wo.due_at, locale.locale) : '—' }}
            </td>
          </tr>
        </tbody>
      </table>
    </div>
  </article>
</template>
