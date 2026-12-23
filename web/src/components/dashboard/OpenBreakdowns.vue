<script setup lang="ts">
import IsoIcon from '../IsoIcon.vue'
import { isoForOrder } from '../../lib/isoLookup'
import { computed, ref } from 'vue'
import { RouterLink } from 'vue-router'
import { ChevronLeft, ChevronRight, CircleCheck } from 'lucide-vue-next'
import { isOrderOverdue, sortOpenWorkOrders, type OpenWorkOrderRow } from '../../lib/dashboard'
import { departmentLabel, priorityInfo, relativeTime, statusClass, statusLabel } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'

// Breakdowns that still need work, most urgent first. A line opens its report.
const props = defineProps<{ orders: OpenWorkOrderRow[]; nowMs: number }>()
const SHOWN = 8
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)

type Kind = '' | 'mechanical' | 'electrical'
const kind = ref<Kind>('')
const ofKind = (value: Kind) => props.orders.filter((o) => !value || o.breakdown_type === value || o.breakdown_type === 'mechanical_electrical')
const tabs = computed(() => [
  { key: '' as const, label: tx('الكل', 'All') },
  { key: 'mechanical' as const, label: tx('ميكانيكا', 'Mechanical') },
  { key: 'electrical' as const, label: tx('كهرباء', 'Electrical') },
].map((tab) => ({ ...tab, count: ofKind(tab.key).length })))
const rows = computed(() => sortOpenWorkOrders(ofKind(kind.value), props.nowMs).slice(0, SHOWN))
const allLink = computed(() => ({ path: '/work-orders', query: { type: 'breakdown', quick: 'open', ...(kind.value ? { specialty: kind.value } : {}) } }))
</script>

<template>
  <article class="surface-card min-w-0 overflow-hidden" data-tour="open-breakdowns">
    <header class="flex flex-wrap items-center justify-between gap-3 px-4 py-3.5 sm:px-5">
      <h2 class="flex items-center gap-2 font-extrabold text-brand-navy"><IsoIcon name="alarm" tone="#F04E37" :size="34" />{{ tx('أعطال محتاجة شغل', 'Breakdowns to work on') }}</h2>
      <div class="flex gap-1.5" role="group" :aria-label="tx('نوع العطل', 'Breakdown type')">
        <button v-for="tab in tabs" :key="tab.key" type="button" class="chip" :class="{ 'is-on': kind === tab.key }" :aria-pressed="kind === tab.key" @click="kind = tab.key">{{ tab.label }}<b>{{ tab.count }}</b></button>
      </div>
    </header>

    <p v-if="!rows.length" class="flex items-center justify-center gap-2 border-t border-slate-100 px-5 py-12 text-sm text-slate-500"><CircleCheck :size="18" class="text-emerald-600" />{{ tx('مفيش أعطال مفتوحة دلوقتي.', 'No open breakdowns right now.') }}</p>
    <ul v-else class="divide-y divide-slate-100 border-t border-slate-100">
      <li v-for="wo in rows" :key="wo.id">
        <RouterLink :to="`/work-orders/${wo.id}`" class="row" :data-testid="`breakdown-${wo.id}`">
          <IsoIcon :name="isoForOrder(wo.type, wo.breakdown_type ? [wo.breakdown_type] : [])" :tone="wo.priority === 'critical' ? '#DC2626' : '#F04E37'" :size="38" />
          <span class="min-w-0 flex-1">
            <span class="flex items-center gap-2"><span class="code-plate shrink-0">{{ wo.code }}</span><span class="truncate text-sm font-semibold text-slate-700" dir="auto">{{ wo.title }}</span></span>
            <span class="mt-0.5 block truncate text-xs text-slate-500">{{ departmentLabel(wo.machine?.department, locale.locale) }} · {{ relativeTime(wo.created_at, locale.locale) }}<b v-if="isOrderOverdue(wo, nowMs)" class="text-red-700"> · {{ tx('متأخر', 'Overdue') }}</b></span>
          </span>
          <span class="flex shrink-0 items-center gap-1.5">
            <span v-if="wo.priority === 'critical'" class="hidden rounded-full px-2 py-0.5 text-[11px] font-bold sm:inline" :class="priorityInfo(wo.priority, locale.locale).className">{{ priorityInfo(wo.priority, locale.locale).label }}</span>
            <span class="rounded-full px-2 py-0.5 text-[11px] font-bold" :class="statusClass(wo.status)">{{ statusLabel(wo.status, locale.locale) }}</span>
            <component :is="locale.direction === 'rtl' ? ChevronLeft : ChevronRight" :size="16" class="text-slate-400" />
          </span>
        </RouterLink>
      </li>
    </ul>
    <RouterLink v-if="orders.length" :to="allLink" class="block border-t border-slate-100 px-5 py-3 text-center text-sm font-bold text-brand hover:bg-brand-50">{{ tx('عرض كل الأعطال المفتوحة', 'Show all open breakdowns') }}</RouterLink>
  </article>
</template>

<style scoped>
.row { display: flex; align-items: center; justify-content: space-between; gap: .75rem; padding: .7rem 1rem; transition: background-color .15s ease; }
.row:hover, .row:focus-visible { background: #f5f8fd; }
@media (min-width: 640px) { .row { padding-inline: 1.25rem; } }
</style>
