<script setup lang="ts">
import { RouterLink } from 'vue-router'
import { CalendarClock } from 'lucide-vue-next'
import type { OpenWorkOrderRow } from '../../lib/dashboard'
import { formatDateTime, statusClass, statusLabel } from '../../lib/workOrders'
import { useDeptScopeStore } from '../../stores/deptScope'
import { useLocaleStore } from '../../stores/locale'

defineProps<{
  items: OpenWorkOrderRow[]
}>()

const deptScope = useDeptScopeStore()
const locale = useLocaleStore()
const t = (key: string) => locale.t(`dashboard.${key}`)
</script>

<template>
  <article class="chart-card rise-in min-w-0 overflow-hidden !p-0">
    <div class="flex flex-wrap items-center justify-between gap-2 p-5 pb-3">
      <div>
        <h2 class="flex items-center gap-2 font-extrabold text-brand-navy">
          <CalendarClock :size="17" class="text-amber-600" />
          <span>{{ t('upcomingPmTitle') }}</span>
        </h2>
        <p class="mt-1 text-xs text-slate-400">{{ t('upcomingPmSubtitle') }}</p>
      </div>
      <RouterLink to="/pm" class="rounded-lg px-2 py-1 text-xs font-bold text-brand-dark hover:bg-brand-50">
        {{ locale.t('nav.pm') }}
      </RouterLink>
    </div>

    <p v-if="!items.length" class="border-t border-dashed p-8 text-center text-sm text-slate-400">
      {{ t('noUpcomingPm') }}
    </p>

    <ul v-else class="divide-y divide-slate-100 border-t border-slate-100">
      <li v-for="pm in items.slice(0, 10)" :key="pm.id">
        <RouterLink
          :to="`/work-orders/${pm.id}`"
          class="flex items-center justify-between gap-3 px-5 py-3 transition hover:bg-sky-50/60"
        >
          <div class="min-w-0 flex-1">
            <p class="truncate text-sm font-bold text-brand-navy" dir="auto">{{ pm.title }}</p>
            <p class="mt-0.5 truncate text-[11px] text-slate-500">
              <span dir="ltr" class="font-mono font-semibold">{{ pm.machine?.code || '—' }}</span>
              <span
                v-if="deptScope.isOtherDept(pm.machine?.department)"
                class="ms-1.5 rounded-full bg-amber-100 px-2 py-0.5 text-[10px] font-bold text-amber-800"
              >
                {{ locale.t('deptScope.otherDeptBadge') }}
              </span>
              · {{ pm.due_at ? formatDateTime(pm.due_at, locale.locale) : '—' }}
            </p>
          </div>
          <span class="shrink-0 rounded-full px-2.5 py-0.5 text-[10px] font-bold" :class="statusClass(pm.status)">
            {{ statusLabel(pm.status, locale.locale) }}
          </span>
        </RouterLink>
      </li>
    </ul>
  </article>
</template>
