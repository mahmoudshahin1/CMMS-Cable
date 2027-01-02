<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { RouterLink } from 'vue-router'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { AlarmClock, ChevronLeft, ChevronRight, CircleCheck, Plus, RefreshCw, TriangleAlert, Wrench } from 'lucide-vue-next'
import PlantMap from '../components/dashboard/PlantMap.vue'
import OpenBreakdowns from '../components/dashboard/OpenBreakdowns.vue'
import IsoIcon from '../components/IsoIcon.vue'
import StatTile from '../components/StatTile.vue'
import { liveChannel, supabase } from '../api/supabase'
import { countPmThisWeek, isOrderOverdue, workStage, type OpenWorkOrderRow, type RepeatFailureRow, type WorkStage } from '../lib/dashboard'
import { createLiveRefresh } from '../lib/liveRefresh'
import { departmentLabel, formatDateTime, TRIAL_MACHINE } from '../lib/workOrders'
import { useDeptScopeStore } from '../stores/deptScope'
import type { Machine } from '../stores/liveMonitoring'
import { useConfigStore } from '../stores/config'
import { useLocaleStore } from '../stores/locale'

const NOT_CLOSED = ['open', 'assigned', 'inProgress', 'pendingParts', 'completed', 'verified']
const ORDER_FIELDS = 'id, code, title, status, priority, due_at, created_at, type, breakdown_type, machine:machines!work_orders_machine_id_fkey(code, name, department)'

const deptScope = useDeptScopeStore()
const config = useConfigStore()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)

const machines = ref<Machine[]>([])
const breakdowns = ref<OpenWorkOrderRow[]>([])
const preventive = ref<OpenWorkOrderRow[]>([])
const repeats = ref<RepeatFailureRow[]>([])
const loading = ref(true)
const refreshing = ref(false)
const error = ref('')
const updatedAt = ref<Date | null>(null)
const now = ref(Date.now())
const liveRefresh = createLiveRefresh(refresh)
let channel: RealtimeChannel | null = null
let timer: ReturnType<typeof setInterval> | null = null

const myMachines = computed(() => deptScope.filterItems(machines.value, (m) => m.department))
const myBreakdowns = computed(() => deptScope.filterItems(breakdowns.value, (o) => o.machine?.department))
const myPreventive = computed(() => deptScope.filterItems(preventive.value, (o) => o.machine?.department))
const myRepeats = computed(() => deptScope.filterItems(repeats.value, (r) => r.department))

const toWorkOn = computed(() => myBreakdowns.value.filter((o) => workStage(o.status) !== 'waiting'))
const inStage = (stage: WorkStage) => myBreakdowns.value.filter((o) => workStage(o.status) === stage).length
const ordersLink = (quick: string) => ({ path: '/work-orders', query: { type: 'breakdown', quick } })
const tiles = computed(() => {
  const overdue = myBreakdowns.value.filter((o) => isOrderOverdue(o, now.value)).length
  return [
    { quick: 'new', icon: TriangleAlert, tone: 'red', value: inStage('new'), label: tx('بلاغات جديدة', 'New reports'), hint: tx('لسه محدش استلمها', 'Nobody has taken them yet') },
    { quick: 'active', icon: Wrench, tone: 'amber', value: inStage('active'), label: tx('شغالين عليها', 'Being worked on'), hint: tx('مع الصيانة دلوقتي', 'With maintenance now') },
    { quick: 'waiting', icon: CircleCheck, tone: 'emerald', value: inStage('waiting'), label: tx('خلصت ومستنية تتقفل', 'Done, waiting to be closed'), hint: tx('محتاجة تأكيد', 'Need a confirmation') },
    { quick: 'overdue', icon: AlarmClock, tone: overdue ? 'red' : 'brand', value: overdue, label: tx('متأخرة عن ميعادها', 'Overdue'), hint: tx('عدّت الوقت المحدد', 'Past the due time') },
  ] as const
})

const pmThisWeek = computed(() => countPmThisWeek(myPreventive.value, new Date(now.value)))
const nextPm = computed(() => myPreventive.value.filter((o) => o.due_at).slice(0, 5))
const isLate = (due: string | null) => Boolean(due && Date.parse(due) < now.value)

async function refresh() {
  if (!supabase) {
    error.value = locale.t('dashboard.supabaseError')
    loading.value = false
    return
  }
  refreshing.value = true
  const [machineRows, breakdownRows, preventiveRows, repeatRows] = await Promise.all([
    supabase.from('v_machine_status_live').select('*').order('code'),
    supabase.from('work_orders').select(ORDER_FIELDS).eq('type', 'breakdown').neq('machine_id', TRIAL_MACHINE).in('status', NOT_CLOSED).order('created_at', { ascending: false }).limit(500),
    supabase.from('work_orders').select(ORDER_FIELDS).eq('type', 'preventive').neq('machine_id', TRIAL_MACHINE).not('status', 'in', '(completed,verified,verifiedClosed)').order('due_at', { ascending: true, nullsFirst: false }).limit(200),
    supabase.from('v_repeat_failures').select('*'),
  ])
  if (!machineRows.error) machines.value = (machineRows.data ?? []) as Machine[]
  if (!breakdownRows.error) breakdowns.value = (breakdownRows.data ?? []) as unknown as OpenWorkOrderRow[]
  if (!preventiveRows.error) preventive.value = (preventiveRows.data ?? []) as unknown as OpenWorkOrderRow[]
  if (!repeatRows.error) repeats.value = (repeatRows.data ?? []) as RepeatFailureRow[]
  error.value = [...new Set([machineRows, breakdownRows, preventiveRows, repeatRows].flatMap((r) => (r.error ? [r.error.message] : [])))].join(' · ')
  now.value = Date.now()
  updatedAt.value = new Date()
  loading.value = false
  refreshing.value = false
}

onMounted(() => {
  void refresh()
  timer = setInterval(() => { now.value = Date.now() }, 30000)
  if (!supabase) return
  channel = liveChannel('web-dashboard-live')
  for (const table of ['machines', 'work_orders']) {
    channel.on('postgres_changes', { event: '*', schema: 'public', table }, () => liveRefresh.request())
  }
  channel.subscribe()
})
onUnmounted(() => {
  if (timer) clearInterval(timer)
  liveRefresh.dispose()
  if (supabase && channel) void supabase.removeChannel(channel)
})
</script>

<template>
  <section class="space-y-4" :dir="locale.direction">
    <header class="page-head !mb-0">
      <div class="min-w-0">
        <h1>{{ locale.t('dashboard.title') }}</h1>
        <p class="sub">{{ locale.t('dashboard.lastSync') }} {{ updatedAt ? updatedAt.toLocaleTimeString(locale.locale === 'ar' ? 'ar-EG' : 'en-US', { hour: '2-digit', minute: '2-digit', timeZone: 'Africa/Cairo' }) : '—' }}</p>
      </div>
      <div class="flex items-center gap-2">
        <button type="button" class="btn-outline" :disabled="refreshing" @click="refresh"><RefreshCw :size="14" :class="{ 'animate-spin': refreshing }" />{{ locale.t('dashboard.refresh') }}</button>
        <RouterLink v-if="config.can('order_create')" to="/work-orders/new" class="btn-primary" data-testid="dashboard-report"><Plus :size="15" />{{ locale.t('nav.reportBreakdown') }}</RouterLink>
      </div>
    </header>

    <div v-if="error" class="rounded-xl border border-amber-200 bg-amber-50 p-3 text-sm text-amber-900" role="status">
      <p class="font-bold">{{ locale.t('dashboard.sourceError') }}</p>
      <p class="mt-1 break-words text-xs">{{ error }}</p>
    </div>

    <div v-if="loading" class="space-y-4" role="status" :aria-label="locale.t('dashboard.loading')">
      <div class="grid grid-cols-2 gap-3 xl:grid-cols-4"><div v-for="i in 4" :key="i" class="skeleton h-[84px] rounded-xl" /></div>
      <div class="grid gap-4 xl:grid-cols-[1.6fr_1fr]"><div class="skeleton h-80 rounded-xl" /><div class="skeleton h-80 rounded-xl" /></div>
    </div>

    <template v-else>
      <div class="grid grid-cols-2 gap-3 xl:grid-cols-4" data-tour="kpis">
        <StatTile v-for="tile in tiles" :key="tile.quick" :to="ordersLink(tile.quick)" :icon="tile.icon" :tone="tile.tone" :value="tile.value" :label="tile.label" :hint="tile.hint" tinted :data-testid="`tile-${tile.quick}`" />
      </div>

      <PlantMap v-if="myMachines.length" :machines="myMachines" />

      <div class="grid items-start gap-4 xl:grid-cols-[1.6fr_1fr]">
        <div class="grid min-w-0 gap-4">
          <OpenBreakdowns :orders="toWorkOn" :now-ms="now" />

          <article v-if="myRepeats.length" class="surface-card min-w-0 overflow-hidden">
            <h2 class="flex items-center gap-2 px-4 py-3.5 font-extrabold text-brand-navy sm:px-5"><IsoIcon name="wrench" tone="#C62828" :size="34" />{{ tx('نفس العطل بيتكرر', 'Same failure keeps coming back') }}</h2>
            <ul class="divide-y divide-slate-100 border-t border-slate-100">
              <li v-for="row in myRepeats" :key="`${row.machine_id}-${row.failure_code}`">
                <RouterLink :to="`/machines/${encodeURIComponent(row.code || row.machine_id)}`" class="line">
                  <span class="min-w-0"><span class="block truncate text-sm font-semibold text-slate-700"><b class="text-brand-navy" dir="ltr">{{ row.code }}</b> {{ row.failure_name_ar }}</span><span class="text-xs text-slate-500">{{ departmentLabel(row.department, locale.locale) }}</span></span>
                  <b class="shrink-0 text-sm text-red-700">{{ row.occurrences }} {{ tx('مرات في 30 يوم', 'times in 30 days') }}</b>
                </RouterLink>
              </li>
            </ul>
          </article>
        </div>

        <div class="grid min-w-0 gap-4">
          <article class="surface-card min-w-0 overflow-hidden">
            <header class="flex items-center justify-between gap-3 px-4 py-3.5 sm:px-5">
              <h2 class="flex items-center gap-2 font-extrabold text-brand-navy"><IsoIcon name="calendar" :size="34" />{{ tx('الصيانة الوقائية', 'Preventive maintenance') }}</h2>
              <RouterLink :to="config.can('page_pm') ? '/pm' : { path: '/work-orders', query: { type: 'preventive', quick: 'open' } }" class="text-sm font-bold text-brand hover:underline">{{ pmThisWeek }} {{ tx('الأسبوع ده', 'this week') }}</RouterLink>
            </header>
            <p v-if="!nextPm.length" class="border-t border-slate-100 px-5 py-6 text-center text-sm text-slate-500">{{ tx('مفيش صيانة وقائية جاية.', 'Nothing is planned.') }}</p>
            <ul v-else class="divide-y divide-slate-100 border-t border-slate-100">
              <li v-for="pm in nextPm" :key="pm.id">
                <RouterLink :to="`/work-orders/${pm.id}`" class="line">
                  <span class="min-w-0"><span class="block truncate text-sm font-semibold text-slate-700" dir="auto">{{ pm.title }}</span><span class="text-xs" :class="isLate(pm.due_at) ? 'font-bold text-red-700' : 'text-slate-500'">{{ isLate(pm.due_at) ? tx('فات ميعادها', 'Overdue') + ' · ' : '' }}{{ formatDateTime(pm.due_at, locale.locale) }}</span></span>
                  <component :is="locale.direction === 'rtl' ? ChevronLeft : ChevronRight" :size="16" class="shrink-0 text-slate-400" />
                </RouterLink>
              </li>
            </ul>
          </article>
        </div>
      </div>
    </template>
  </section>
</template>

<style scoped>
.line { display: flex; align-items: center; justify-content: space-between; gap: .75rem; padding: .65rem 1rem; transition: background-color .15s ease; }
.line:hover, .line:focus-visible { background: #f5f8fd; }
@media (min-width: 640px) { .line { padding-inline: 1.25rem; } }
</style>
