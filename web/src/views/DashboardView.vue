<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { LayoutDashboard, RefreshCw, TriangleAlert } from 'lucide-vue-next'
import KpiRow from '../components/dashboard/KpiRow.vue'
import MachineStatusStrip from '../components/dashboard/MachineStatusStrip.vue'
import OpenWorkOrdersTable from '../components/dashboard/OpenWorkOrdersTable.vue'
import ReliabilityCard from '../components/dashboard/ReliabilityCard.vue'
import RepeatFailureAlerts from '../components/dashboard/RepeatFailureAlerts.vue'
import UpcomingPmList from '../components/dashboard/UpcomingPmList.vue'
import { supabase } from '../api/supabase'
import { countPmThisWeek, isOrderOverdue, type DashboardKpis, type DepartmentReliabilityRow, type MachineReliabilityRow, type OpenWorkOrderRow, type RepeatFailureRow } from '../lib/dashboard'
import { downtimeCategoryLabel } from '../lib/downtime'
import { createLiveRefresh } from '../lib/liveRefresh'
import { departmentLabel } from '../lib/workOrders'
import { useDeptScopeStore } from '../stores/deptScope'
import type { Machine } from '../stores/liveMonitoring'
import { useLocaleStore } from '../stores/locale'

type Pareto = { department: string; category: string; event_count: number; total_minutes: number }
type Mttr = { department: string; closed_count: number; mttr_minutes: number | null }

const OPEN_STATUSES = ['open', 'assigned', 'inProgress', 'pendingParts']

const deptScope = useDeptScopeStore()
const locale = useLocaleStore()
const t = (key: string) => locale.t(`dashboard.${key}`)

const kpis = ref<DashboardKpis>({
  open_count: 0,
  overdue_count: 0,
  pm_this_week: 0,
  completed_this_month: 0,
  assets_in_downtime: 0,
})
const completedMonthRows = ref<{ id: string; machine: { department: string } | { department: string }[] | null }[]>([])
const machines = ref<Machine[]>([])
const openOrders = ref<OpenWorkOrderRow[]>([])
const upcomingPm = ref<OpenWorkOrderRow[]>([])
const deptReliability = ref<DepartmentReliabilityRow[]>([])
const machineReliability = ref<MachineReliabilityRow[]>([])
const repeatFailures = ref<RepeatFailureRow[]>([])
const pareto = ref<Pareto[]>([])
const mttr = ref<Mttr[]>([])
const latestDate = ref('')

const loading = ref(true)
const refreshing = ref(false)
const error = ref('')
const connected = ref(false)
const updatedAt = ref<Date | null>(null)
const now = ref(Date.now())
const liveRefresh = createLiveRefresh(refresh)
let channel: RealtimeChannel | null = null
let timer: ReturnType<typeof setInterval> | null = null

const number = (value: number | string | null | undefined, digits = 0) =>
  value === null || value === undefined
    ? '—'
    : Number(value).toLocaleString(locale.locale === 'ar' ? 'ar-EG' : 'en-US', {
        maximumFractionDigits: digits,
      })
const dateLabel = (value: string) =>
  new Intl.DateTimeFormat(locale.locale === 'ar' ? 'ar-EG' : 'en-GB', {
    day: 'numeric',
    month: 'short',
    timeZone: 'Africa/Cairo',
  }).format(new Date(`${value}T12:00:00Z`))
const durationLabel = (minutes: number) =>
  minutes < 60 ? `${number(minutes)} ${t('minute')}` : `${number(minutes / 60, 1)} ${t('hour')}`

const scopedMachines = computed(() => deptScope.filterItems(machines.value, (m) => m.department))
const scopedOpenOrders = computed(() => deptScope.filterItems(openOrders.value, (o) => o.machine?.department))
const scopedUpcomingPm = computed(() => deptScope.filterItems(upcomingPm.value, (o) => o.machine?.department))
const scopedDeptReliability = computed(() => deptScope.filterItems(deptReliability.value, (r) => r.department))
const scopedMachineReliability = computed(() => deptScope.filterItems(machineReliability.value, (r) => r.department))
const scopedRepeatFailures = computed(() => deptScope.filterItems(repeatFailures.value, (r) => r.department))
const scopedPareto = computed(() => deptScope.filterItems(pareto.value, (r) => r.department))
const scopedMttr = computed(() => deptScope.filterItems(mttr.value, (r) => r.department))

const effectiveKpis = computed<DashboardKpis>(() => {
  if (!deptScope.isScoped) return kpis.value
  const nowMs = now.value
  const scopedCompleted = deptScope.filterItems(completedMonthRows.value, (r) =>
    Array.isArray(r.machine) ? r.machine[0]?.department : r.machine?.department,
  )
  return {
    open_count: scopedOpenOrders.value.length,
    overdue_count: scopedOpenOrders.value.filter((o) => isOrderOverdue(o, nowMs)).length,
    pm_this_week: countPmThisWeek(scopedUpcomingPm.value, new Date(nowMs)),
    completed_this_month: scopedCompleted.length,
    assets_in_downtime: scopedMachines.value.filter((m) => ['downtimeMaintenance', 'underRepair', 'down'].includes(m.status)).length,
  }
})

const mttrRows = computed(() =>
  scopedMttr.value
    .filter((row) => row.mttr_minutes !== null && Number(row.mttr_minutes) > 0 && Number(row.closed_count) > 0)
    .sort((a, b) => Number(b.mttr_minutes) - Number(a.mttr_minutes)),
)
const maxMttr = computed(() => Math.max(1, ...mttrRows.value.map((row) => Number(row.mttr_minutes))))
const topCauses = computed(() => {
  const groups = new Map<string, { minutes: number; events: number }>()
  for (const row of scopedPareto.value) {
    const current = groups.get(row.category) ?? { minutes: 0, events: 0 }
    current.minutes += Number(row.total_minutes) || 0
    current.events += Number(row.event_count) || 0
    groups.set(row.category, current)
  }
  return [...groups.entries()]
    .map(([category, values]) => ({ category, ...values }))
    .sort((a, b) => b.minutes - a.minutes)
    .slice(0, 5)
})
const maxCause = computed(() => Math.max(1, ...topCauses.value.map((row) => row.minutes)))
const dataLagDays = computed(() =>
  latestDate.value
    ? Math.max(0, Math.floor((Date.now() - new Date(`${latestDate.value}T12:00:00Z`).getTime()) / 86400000))
    : null,
)

async function refresh() {
  if (!supabase) {
    error.value = t('supabaseError')
    loading.value = false
    return
  }
  refreshing.value = !loading.value
  const monthStart = new Date()
  monthStart.setDate(1)
  monthStart.setHours(0, 0, 0, 0)
  const results = await Promise.all([
    deptScope.isScoped
      ? Promise.resolve({ data: null, error: null })
      : supabase.from('v_dashboard_kpis').select('*').maybeSingle(),
    supabase.from('v_reliability_department_90d').select('*').order('department'),
    supabase.from('v_reliability_machine_90d').select('*'),
    supabase.from('v_repeat_failures').select('*'),
    supabase.from('v_machine_status_live').select('*').order('code'),
    supabase
      .from('work_orders')
      .select('id, title, status, priority, due_at, created_at, type, machine:machines!work_orders_machine_id_fkey(code, name, department)')
      .in('status', OPEN_STATUSES)
      .order('created_at', { ascending: false })
      .limit(100),
    supabase
      .from('work_orders')
      .select('id, title, status, priority, due_at, created_at, type, machine:machines!work_orders_machine_id_fkey(code, name, department)')
      .eq('type', 'preventive')
      .not('status', 'in', '(completed,verified,verifiedClosed)')
      .order('due_at', { ascending: true, nullsFirst: false })
      .limit(200),
    supabase.from('v_downtime_pareto').select('*').order('total_minutes', { ascending: false }),
    supabase.from('v_mttr_by_department').select('*'),
    supabase.from('v_line_availability_daily').select('production_date').order('production_date', { ascending: false }).limit(1),
    deptScope.isScoped
      ? supabase
          .from('work_orders')
          .select('id, machine:machines!work_orders_machine_id_fkey(department)')
          .in('status', ['completed', 'verified', 'verifiedClosed'])
          .gte('completed_at', monthStart.toISOString())
      : Promise.resolve({ data: [], error: null }),
  ])

  const errors = results.flatMap((result) => (result.error ? [result.error.message] : []))
  if (!results[0].error && results[0].data) kpis.value = results[0].data as DashboardKpis
  if (!results[1].error) deptReliability.value = (results[1].data ?? []) as DepartmentReliabilityRow[]
  if (!results[2].error) machineReliability.value = (results[2].data ?? []) as MachineReliabilityRow[]
  if (!results[3].error) repeatFailures.value = (results[3].data ?? []) as RepeatFailureRow[]
  if (!results[4].error) machines.value = (results[4].data ?? []) as Machine[]
  if (!results[5].error) openOrders.value = (results[5].data ?? []) as unknown as OpenWorkOrderRow[]
  if (!results[6].error) upcomingPm.value = (results[6].data ?? []) as unknown as OpenWorkOrderRow[]
  if (!results[7].error) pareto.value = (results[7].data ?? []) as Pareto[]
  if (!results[8].error) mttr.value = (results[8].data ?? []) as Mttr[]
  if (!results[9].error) {
    latestDate.value = (results[9].data?.[0] as { production_date?: string } | undefined)?.production_date ?? ''
  }
  if (!results[10].error) {
    completedMonthRows.value = (results[10].data ?? []) as unknown as typeof completedMonthRows.value
  }

  error.value = [...new Set(errors)].join(' · ')
  updatedAt.value = new Date()
  now.value = Date.now()
  loading.value = false
  refreshing.value = false
}

onMounted(() => {
  void refresh()
  timer = setInterval(() => {
    now.value = Date.now()
  }, 30000)
  if (supabase) {
    channel = supabase
      .channel('web-dashboard-live')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'machines' }, () => liveRefresh.request())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'downtime_logs' }, () => liveRefresh.request())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'work_orders' }, () => liveRefresh.request())
      .subscribe((status) => {
        connected.value = status === 'SUBSCRIBED'
      })
  }
})

onUnmounted(() => {
  if (timer) clearInterval(timer)
  liveRefresh.dispose()
  if (supabase && channel) void supabase.removeChannel(channel)
})
</script>

<template>
  <section class="min-w-0 space-y-5 overflow-x-hidden" :dir="locale.direction">
    <header class="rise-in relative isolate overflow-hidden rounded-[26px] bg-brand-navy px-5 py-6 text-white shadow-[0_20px_55px_-28px_rgba(10,37,64,.6)] md:px-8 md:py-7">
      <div class="pointer-events-none absolute inset-x-0 top-0 h-[3px] cable-flow"></div>
      <div class="pointer-events-none absolute -left-12 -top-24 -z-10 h-80 w-80 rounded-full border border-accent-50/10"></div>
      <div class="pointer-events-none absolute bottom-[-120px] right-[35%] -z-10 h-64 w-64 rounded-full bg-brand/25 blur-3xl"></div>
      <div class="flex flex-wrap items-end justify-between gap-4">
        <div class="min-w-0">
          <div class="mb-2 flex items-center gap-2 text-xs font-bold text-accent-light">
            <LayoutDashboard :size="16" /> {{ t('eyebrow') }}
          </div>
          <h1 class="text-2xl font-extrabold md:text-3xl">{{ t('title') }}</h1>
          <p class="mt-2 max-w-2xl text-sm leading-6 text-white/60">{{ t('subtitle') }}</p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <span class="flex items-center gap-2 rounded-xl border border-white/10 bg-white/[.08] px-3 py-2 text-xs">
            <i class="h-2 w-2 rounded-full" :class="connected ? 'bg-emerald-300 soft-pulse' : 'bg-red-300'"></i>
            {{ connected ? t('connected') : t('disconnected') }}
          </span>
          <button
            class="inline-flex items-center gap-2 rounded-xl bg-brand px-3.5 py-2 text-xs font-extrabold text-white shadow-lg shadow-brand-navy/25 transition hover:-translate-y-0.5 hover:bg-brand-dark disabled:opacity-60"
            :disabled="refreshing || loading"
            @click="refresh"
          >
            <RefreshCw :size="14" :class="refreshing ? 'animate-spin' : ''" />
            {{ refreshing ? t('refreshing') : t('refresh') }}
          </button>
        </div>
      </div>
      <p class="mt-4 flex flex-wrap items-center gap-x-2 gap-y-1 text-[10px] text-white/40">
        {{ t('lastSync') }}
        {{ updatedAt ? updatedAt.toLocaleTimeString(locale.locale === 'ar' ? 'ar-EG' : 'en-US', { hour: '2-digit', minute: '2-digit', timeZone: 'Africa/Cairo' }) : '—' }}
        <span v-if="latestDate">· {{ t('productionThrough') }} {{ dateLabel(latestDate) }}</span>
        <span v-if="dataLagDays !== null && dataLagDays >= 1" class="rounded-md bg-amber-300/15 px-2 py-0.5 font-bold text-amber-200">
          {{ t('stalePrefix') }} {{ number(dataLagDays) }} {{ t('days') }}
        </span>
      </p>
    </header>

    <div v-if="error" class="flex items-start gap-3 rounded-2xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900" role="status">
      <TriangleAlert :size="18" class="mt-0.5 shrink-0" />
      <div class="min-w-0">
        <p class="font-bold">{{ t('sourceError') }}</p>
        <p class="mt-1 break-words text-xs leading-5">{{ error }}</p>
      </div>
    </div>

    <div v-if="loading" class="space-y-4" role="status" :aria-label="t('loading')">
      <div class="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <div v-for="i in 4" :key="i" class="skeleton h-[84px] rounded-2xl"></div>
      </div>
      <div class="skeleton h-52 rounded-2xl"></div>
      <div class="grid gap-4 xl:grid-cols-[1.5fr_1fr]">
        <div class="skeleton h-64 rounded-2xl"></div>
        <div class="skeleton h-64 rounded-2xl"></div>
      </div>
    </div>

    <template v-else>
      <!-- 1. 4 KPI cards -->
      <KpiRow :kpis="effectiveKpis" data-tour="kpis" />

      <!-- 2. Repeat-failure alert banner (only renders when >= 1 alert) -->
      <RepeatFailureAlerts :alerts="scopedRepeatFailures" />

      <!-- 3. Reliability row (MTBF / MTTR per department + best/worst machine) -->
      <ReliabilityCard :departments="scopedDeptReliability" :machines="scopedMachineReliability" data-tour="reliability" />

      <!-- 4. Machine status strip -->
      <MachineStatusStrip :machines="scopedMachines" />

      <!-- 5. Open WOs table + Upcoming PM -->
      <div class="grid gap-4 xl:grid-cols-[1.5fr_1fr]">
        <OpenWorkOrdersTable :orders="scopedOpenOrders" :now-ms="now" />
        <UpcomingPmList :items="scopedUpcomingPm.slice(0, 10)" />
      </div>

      <!-- 6. Existing Top 5 downtime causes + MTTR by department -->
      <div class="grid gap-4 xl:grid-cols-2">
        <article class="chart-card rise-in min-w-0">
          <h2 class="font-extrabold text-brand-navy">{{ t('pareto') }}</h2>
          <p class="mt-1 text-xs text-slate-400">{{ t('paretoSubtitle') }}</p>
          <p v-if="!topCauses.length" class="grid h-40 place-items-center text-sm text-slate-400">{{ t('noPareto') }}</p>
          <ol v-else class="mt-4 space-y-3.5">
            <li v-for="(row, i) in topCauses" :key="row.category">
              <div class="mb-1 flex items-center justify-between gap-3 text-xs">
                <span class="flex min-w-0 items-center gap-2">
                  <b class="grid h-5 w-5 shrink-0 place-items-center rounded-md text-[10px]" :class="i === 0 ? 'bg-red-50 text-red-600' : 'bg-slate-100 text-slate-500'">{{ i + 1 }}</b>
                  <span class="truncate font-semibold text-slate-700">{{ downtimeCategoryLabel(row.category, locale.locale) }}</span>
                </span>
                <span class="shrink-0 tabular-nums text-slate-500">
                  <b class="text-slate-800">{{ durationLabel(row.minutes) }}</b> · {{ number(row.events) }} {{ t('events') }}
                </span>
              </div>
              <div class="h-2 overflow-hidden rounded-full bg-slate-100">
                <span class="block h-full rounded-full bg-gradient-to-r from-accent to-orange-300 transition-all duration-700" :style="{ width: `${(row.minutes / maxCause) * 100}%` }"></span>
              </div>
            </li>
          </ol>
        </article>

        <article class="chart-card rise-in min-w-0">
          <h2 class="font-extrabold text-brand-navy">{{ t('mttrByDept') }}</h2>
          <p class="mt-1 text-xs text-slate-400">{{ t('mttrByDeptSubtitle') }}</p>
          <p v-if="!mttrRows.length" class="grid h-40 place-items-center text-sm text-slate-400">{{ t('noMttrData') }}</p>
          <ul v-else class="mt-4 space-y-3.5">
            <li v-for="row in mttrRows" :key="row.department">
              <div class="mb-1 flex items-center justify-between gap-3 text-xs">
                <span class="truncate font-semibold text-slate-700">
                  {{ departmentLabel(row.department, locale.locale) }}
                  <span
                    v-if="deptScope.isOtherDept(row.department)"
                    class="ms-1.5 rounded-full bg-amber-100 px-2 py-0.5 text-[10px] font-bold text-amber-800"
                  >
                    {{ locale.t('deptScope.otherDeptBadge') }}
                  </span>
                </span>
                <span class="shrink-0 tabular-nums text-slate-500">
                  <b class="text-slate-800">{{ durationLabel(Number(row.mttr_minutes)) }}</b> · {{ number(row.closed_count) }} {{ t('closedCount') }}
                </span>
              </div>
              <div class="h-2 overflow-hidden rounded-full bg-slate-100">
                <span class="block h-full rounded-full bg-gradient-to-r from-violet-500 to-violet-300 transition-all duration-700" :style="{ width: `${(Number(row.mttr_minutes) / maxMttr) * 100}%` }"></span>
              </div>
            </li>
          </ul>
        </article>
      </div>

      <footer class="px-1 pb-2 text-[10px] text-slate-400">{{ t('dataSource') }}</footer>
    </template>
  </section>
</template>
