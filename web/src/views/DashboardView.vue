<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { RouterLink } from 'vue-router'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { ClipboardList, Hourglass, LayoutDashboard, Octagon, RefreshCw, Siren, Timer, TriangleAlert, UserX, Wrench, Zap } from 'lucide-vue-next'
import StatTile from '../components/StatTile.vue'
import { supabase } from '../api/supabase'
import { departmentLabel, priorityInfo, statusClass, statusLabel } from '../lib/workOrders'
import { downtimeCategoryLabel } from '../lib/downtime'
import { createLiveRefresh } from '../lib/liveRefresh'
import { useLocaleStore } from '../stores/locale'
import type { Machine } from '../stores/liveMonitoring'

type Pareto = { department: string; category: string; event_count: number; total_minutes: number }
type Mttr = { department: string; closed_count: number; mttr_minutes: number | null }
type Funnel = { status: string; count: number }
type DowntimeSpan = { id: string; started_at: string; ended_at: string | null }
type AttentionOrder = {
  id: string; title: string; status: string; priority: string | null; assigned_to_technician_id: string | null; created_at: string
  machine: { code: string; name: string; department: string } | null
}

const OPEN_STATUSES = ['open', 'assigned', 'inProgress', 'pendingParts']
const ATTENTION_LIMIT = 10

const locale = useLocaleStore()
const t = (key: string) => locale.t(`dashboard.${key}`)
const machines = ref<Machine[]>([])
const funnel = ref<Funnel[]>([])
const pareto = ref<Pareto[]>([])
const mttr = ref<Mttr[]>([])
const spans = ref<DowntimeSpan[]>([])
const orders = ref<AttentionOrder[]>([])
const assetsInDowntime = ref<number>(0)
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

const number = (value: number | string | null | undefined, digits = 0) => value === null || value === undefined ? '—' : Number(value).toLocaleString(locale.locale === 'ar' ? 'ar-EG' : 'en-US', { maximumFractionDigits: digits })
const dateLabel = (value: string) => new Intl.DateTimeFormat(locale.locale === 'ar' ? 'ar-EG' : 'en-GB', { day: 'numeric', month: 'short', timeZone: 'Africa/Cairo' }).format(new Date(`${value}T12:00:00Z`))
const fill = (text: string, n: number | string) => text.replace('{n}', String(n))
const durationLabel = (minutes: number) => minutes < 60 ? `${number(minutes)} ${t('minute')}` : `${number(minutes / 60, 1)} ${t('hour')}`

const counts = computed(() => ({
  total: machines.value.length,
  running: machines.value.filter((m) => m.status === 'running').length,
  stopped: machines.value.filter((m) => m.status === 'downtimeProcess' || m.status === 'downtimeMaintenance').length,
  repair: machines.value.filter((m) => m.status === 'underRepair').length,
}))
const openFunnel = computed(() => funnel.value.filter((row) => OPEN_STATUSES.includes(row.status) && Number(row.count) > 0).sort((a, b) => OPEN_STATUSES.indexOf(a.status) - OPEN_STATUSES.indexOf(b.status)))
const openOrders = computed(() => openFunnel.value.reduce((sum, row) => sum + Number(row.count), 0))
// Today = since local midnight, the same rule the Downtime Log tiles use.
const downtimeToday = computed(() => {
  const day = new Date(now.value); day.setHours(0, 0, 0, 0)
  const since = day.getTime()
  let minutes = 0
  for (const span of spans.value) {
    const start = new Date(span.started_at).getTime()
    const end = span.ended_at ? new Date(span.ended_at).getTime() : now.value
    const overlap = Math.min(end, now.value) - Math.max(start, since)
    if (overlap > 0) minutes += overlap / 60000
  }
  return Math.round(minutes)
})
const mttrRows = computed(() => mttr.value.filter((row) => row.mttr_minutes !== null && Number(row.mttr_minutes) > 0 && Number(row.closed_count) > 0).sort((a, b) => Number(b.mttr_minutes) - Number(a.mttr_minutes)))
const averageMttr = computed(() => {
  const count = mttrRows.value.reduce((sum, row) => sum + Number(row.closed_count), 0)
  return count ? mttrRows.value.reduce((sum, row) => sum + Number(row.mttr_minutes) * Number(row.closed_count), 0) / count : null
})
const maxMttr = computed(() => Math.max(1, ...mttrRows.value.map((row) => Number(row.mttr_minutes))))
const topCauses = computed(() => {
  const groups = new Map<string, { minutes: number; events: number }>()
  for (const row of pareto.value) {
    const current = groups.get(row.category) ?? { minutes: 0, events: 0 }
    current.minutes += Number(row.total_minutes) || 0
    current.events += Number(row.event_count) || 0
    groups.set(row.category, current)
  }
  return [...groups.entries()].map(([category, values]) => ({ category, ...values })).sort((a, b) => b.minutes - a.minutes).slice(0, 5)
})
const maxCause = computed(() => Math.max(1, ...topCauses.value.map((row) => row.minutes)))
const dataLagDays = computed(() => latestDate.value ? Math.max(0, Math.floor((Date.now() - new Date(`${latestDate.value}T12:00:00Z`).getTime()) / 86400000)) : null)

type AttentionItem = { key: string; to: string; kind: 'stop' | 'order'; title: string; subtitle: string; badge: string; badgeClass: string; minutes: number; critical: boolean }
const attention = computed<AttentionItem[]>(() => {
  const stops: AttentionItem[] = machines.value.filter((m) => m.active_downtime_id).map((m): AttentionItem => {
    const minutes = m.active_downtime_started_at ? Math.max(0, Math.floor((now.value - new Date(m.active_downtime_started_at).getTime()) / 60000)) : Number(m.active_downtime_minutes ?? 0)
    return {
      key: `stop-${m.id}`, to: `/machines/${encodeURIComponent(m.code || m.id)}`, kind: 'stop',
      title: `${m.code} · ${m.active_downtime_reason || downtimeCategoryLabel(m.active_downtime_category, locale.locale)}`,
      subtitle: `${departmentLabel(m.department, locale.locale)} · ${fill(t('downFor'), durationLabel(minutes))}`,
      badge: t('activeStop'), badgeClass: 'bg-red-100 text-red-800', minutes, critical: true,
    }
  }).sort((a, b) => b.minutes - a.minutes)
  const rank = (o: AttentionOrder) => (o.priority === 'critical' ? 0 : 1) + (o.assigned_to_technician_id ? 1 : 0)
  const workOrders: AttentionItem[] = [...orders.value].sort((a, b) => rank(a) - rank(b) || a.created_at.localeCompare(b.created_at)).map((o): AttentionItem => {
    const critical = o.priority === 'critical'
    return {
      key: `wo-${o.id}`, to: `/work-orders/${o.id}`, kind: 'order', title: o.title || o.id.slice(0, 8),
      subtitle: [o.machine?.code, statusLabel(o.status, locale.locale), o.assigned_to_technician_id ? '' : t('unassigned')].filter(Boolean).join(' · '),
      badge: critical ? priorityInfo('critical', locale.locale).label : t('unassigned'),
      badgeClass: critical ? priorityInfo('critical', locale.locale).className : 'bg-amber-100 text-amber-800', minutes: 0, critical,
    }
  })
  return [...stops, ...workOrders]
})

async function refresh() {
  if (!supabase) { error.value = t('supabaseError'); loading.value = false; return }
  refreshing.value = !loading.value
  const midnight = new Date(); midnight.setHours(0, 0, 0, 0)
  const results = await Promise.all([
    supabase.from('v_machine_status_live').select('*').order('code'),
    supabase.from('v_work_order_funnel').select('*'),
    supabase.from('v_downtime_pareto').select('*').order('total_minutes', { ascending: false }),
    supabase.from('v_mttr_by_department').select('*'),
    supabase.from('downtime_logs').select('id, started_at, ended_at').or(`ended_at.is.null,ended_at.gte.${midnight.toISOString()}`).limit(1000),
    supabase.from('work_orders')
      .select('id, title, status, priority, assigned_to_technician_id, created_at, machine:machines!work_orders_machine_id_fkey(code, name, department)')
      .in('status', OPEN_STATUSES)
      .or('assigned_to_technician_id.is.null,priority.eq.critical')
      .order('created_at', { ascending: true })
      .limit(100),
    supabase.from('v_line_availability_daily').select('production_date').order('production_date', { ascending: false }).limit(1),
    supabase.from('v_assets_in_downtime').select('id'),
  ])
  const errors = results.flatMap((result) => result.error ? [result.error.message] : [])
  if (!results[0].error) machines.value = (results[0].data ?? []) as Machine[]
  if (!results[1].error) funnel.value = (results[1].data ?? []) as Funnel[]
  if (!results[2].error) pareto.value = (results[2].data ?? []) as Pareto[]
  if (!results[3].error) mttr.value = (results[3].data ?? []) as Mttr[]
  if (!results[4].error) spans.value = (results[4].data ?? []) as DowntimeSpan[]
  if (!results[5].error) orders.value = (results[5].data ?? []) as unknown as AttentionOrder[]
  if (!results[6].error) latestDate.value = (results[6].data?.[0] as { production_date?: string } | undefined)?.production_date ?? ''
  if (!results[7].error) assetsInDowntime.value = (results[7].data ?? []).length
  error.value = [...new Set(errors)].join(' · ')
  updatedAt.value = new Date()
  now.value = Date.now()
  loading.value = false
  refreshing.value = false
}

onMounted(() => {
  void refresh()
  timer = setInterval(() => { now.value = Date.now() }, 30000)
  if (supabase) channel = supabase.channel('web-dashboard-live')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'machines' }, () => liveRefresh.request())
    .on('postgres_changes', { event: '*', schema: 'public', table: 'downtime_logs' }, () => liveRefresh.request())
    .on('postgres_changes', { event: '*', schema: 'public', table: 'work_orders' }, () => liveRefresh.request())
    .subscribe((status) => { connected.value = status === 'SUBSCRIBED' })
})
onUnmounted(() => { if (timer) clearInterval(timer); liveRefresh.dispose(); if (supabase && channel) void supabase.removeChannel(channel) })
</script>

<template>
  <section class="space-y-6" :dir="locale.direction">
    <header class="rise-in relative isolate overflow-hidden rounded-[26px] bg-brand-navy px-5 py-6 text-white shadow-[0_20px_55px_-28px_rgba(10,37,64,.6)] md:px-8 md:py-7">
      <div class="pointer-events-none absolute inset-x-0 top-0 h-[3px] cable-flow"></div>
      <div class="pointer-events-none absolute -left-12 -top-24 -z-10 h-80 w-80 rounded-full border border-accent-50/10"></div>
      <div class="pointer-events-none absolute bottom-[-120px] right-[35%] -z-10 h-64 w-64 rounded-full bg-brand/25 blur-3xl"></div>
      <div class="flex flex-wrap items-end justify-between gap-5">
        <div>
          <div class="mb-3 flex items-center gap-2 text-xs font-bold text-accent-light"><LayoutDashboard :size="16" /> {{ t('eyebrow') }}</div>
          <h1 class="text-2xl font-extrabold md:text-3xl">{{ t('title') }}</h1>
          <p class="mt-2 max-w-2xl text-sm leading-6 text-white/60">{{ t('subtitle') }}</p>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <span class="flex items-center gap-2 rounded-xl border border-white/10 bg-white/[.08] px-3 py-2 text-xs"><i class="h-2 w-2 rounded-full" :class="connected ? 'bg-emerald-300 soft-pulse' : 'bg-red-300'"></i>{{ connected ? t('connected') : t('disconnected') }}</span>
          <button class="inline-flex items-center gap-2 rounded-xl bg-brand px-3.5 py-2 text-xs font-extrabold text-white shadow-lg shadow-brand-navy/25 transition hover:-translate-y-0.5 hover:bg-brand-dark disabled:opacity-60" :disabled="refreshing || loading" @click="refresh"><RefreshCw :size="14" :class="refreshing ? 'animate-spin' : ''" />{{ refreshing ? t('refreshing') : t('refresh') }}</button>
        </div>
      </div>
      <p class="mt-5 flex flex-wrap items-center gap-x-2 gap-y-1 text-[10px] text-white/40">{{ t('lastSync') }} {{ updatedAt ? updatedAt.toLocaleTimeString(locale.locale === 'ar' ? 'ar-EG' : 'en-US', { hour: '2-digit', minute: '2-digit', timeZone: 'Africa/Cairo' }) : '—' }} <span v-if="latestDate">· {{ t('productionThrough') }} {{ dateLabel(latestDate) }}</span><span v-if="dataLagDays !== null && dataLagDays >= 1" class="rounded-md bg-amber-300/15 px-2 py-0.5 font-bold text-amber-200">{{ t('stalePrefix') }} {{ number(dataLagDays) }} {{ t('days') }}</span></p>
    </header>

    <div v-if="error" class="flex items-start gap-3 rounded-2xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900" role="status"><TriangleAlert :size="18" class="mt-0.5 shrink-0" /><div class="min-w-0"><p class="font-bold">{{ t('sourceError') }}</p><p class="mt-1 break-words text-xs leading-5">{{ error }}</p></div></div>

    <div v-if="loading" class="space-y-4" role="status" :aria-label="t('loading')">
      <div class="grid grid-cols-2 gap-3 md:grid-cols-4 xl:grid-cols-7"><div v-for="i in 7" :key="i" class="skeleton h-[74px] rounded-2xl"></div></div>
      <div class="grid gap-4 xl:grid-cols-[1.4fr_1fr]"><div class="skeleton h-72 rounded-2xl"></div><div class="skeleton h-72 rounded-2xl"></div></div>
    </div>

    <template v-else>
      <div class="grid grid-cols-2 gap-3 md:grid-cols-4 xl:grid-cols-7">
        <StatTile :label="t('running')" :value="number(counts.running)" :hint="fill(t('ofMachines'), number(counts.total))" tone="emerald" :icon="Zap" />
        <StatTile :label="t('assetsInDowntime')" :value="number(assetsInDowntime)" :hint="t('assetsInDowntimeHint')" tone="red" :icon="Siren" />
        <StatTile :label="t('stopped')" :value="number(counts.stopped)" tone="red" :icon="Octagon" />
        <StatTile :label="t('underRepair')" :value="number(counts.repair)" tone="violet" :icon="Wrench" />
        <StatTile :label="t('openOrders')" :value="number(openOrders)" tone="brand" :icon="ClipboardList" />
        <StatTile :label="t('downtimeToday')" :value="number(downtimeToday)" :hint="t('downtimeTodayHint')" tone="amber" :icon="Hourglass" />
        <StatTile :label="t('mttr')" :value="averageMttr === null ? '—' : durationLabel(averageMttr)" :hint="averageMttr === null ? t('noMttr') : t('mttrHint')" tone="violet" :icon="Timer" />
      </div>

      <div class="grid gap-4 xl:grid-cols-[1.4fr_1fr]">
        <article class="chart-card rise-in overflow-hidden !p-0">
          <div class="flex flex-wrap items-end justify-between gap-2 p-5 pb-3">
            <div><h2 class="flex items-center gap-2 font-extrabold text-brand-navy"><Siren :size="17" class="text-red-600" />{{ t('attention') }}<span v-if="attention.length" class="rounded-full bg-red-100 px-2 py-0.5 text-xs font-extrabold text-red-700">{{ number(attention.length) }}</span></h2><p class="mt-1 text-xs text-slate-400">{{ t('attentionSubtitle') }}</p></div>
            <div class="flex gap-2 text-[11px] font-bold"><RouterLink to="/plant-floor" class="rounded-lg px-2 py-1 text-brand-dark hover:bg-brand-50">{{ t('viewPlant') }}</RouterLink><RouterLink to="/work-orders" class="rounded-lg px-2 py-1 text-brand-dark hover:bg-brand-50">{{ t('viewAllOrders') }}</RouterLink></div>
          </div>
          <p v-if="!attention.length" class="border-t border-dashed p-8 text-center text-sm text-slate-400">{{ t('noAttention') }}</p>
          <ul v-else class="divide-y divide-slate-100 border-t border-slate-100">
            <li v-for="item in attention.slice(0, ATTENTION_LIMIT)" :key="item.key">
              <RouterLink :to="item.to" class="flex items-center gap-3 px-5 py-3 transition hover:bg-sky-50/70">
                <span class="grid h-9 w-9 shrink-0 place-items-center rounded-xl" :class="item.kind === 'stop' ? 'bg-red-50 text-red-600' : item.critical ? 'bg-orange-50 text-orange-600' : 'bg-amber-50 text-amber-600'">
                  <Octagon v-if="item.kind === 'stop'" :size="17" /><TriangleAlert v-else-if="item.critical" :size="17" /><UserX v-else :size="17" />
                </span>
                <span class="min-w-0 flex-1"><b class="block truncate text-sm text-brand-navy">{{ item.title }}</b><small class="mt-0.5 block truncate text-[11px] text-slate-500">{{ item.subtitle }}</small></span>
                <span class="shrink-0 rounded-full px-2.5 py-1 text-[10px] font-bold" :class="item.badgeClass">{{ item.badge }}</span>
              </RouterLink>
            </li>
          </ul>
          <p v-if="attention.length > ATTENTION_LIMIT" class="border-t border-slate-100 px-5 py-2.5 text-xs font-semibold text-slate-500">{{ fill(t('moreItems'), number(attention.length - ATTENTION_LIMIT)) }}</p>
        </article>

        <article class="chart-card rise-in">
          <h2 class="font-extrabold text-brand-navy">{{ t('ordersByStatus') }}</h2>
          <p v-if="!openFunnel.length" class="grid h-40 place-items-center text-sm text-slate-400">{{ t('noOpenOrders') }}</p>
          <ul v-else class="mt-4 space-y-3">
            <li v-for="row in openFunnel" :key="row.status" class="flex items-center gap-3">
              <span class="w-32 shrink-0"><span class="rounded-full px-2.5 py-1 text-[11px] font-bold" :class="statusClass(row.status)">{{ statusLabel(row.status, locale.locale) }}</span></span>
              <span class="h-2 min-w-0 flex-1 overflow-hidden rounded-full bg-slate-100"><span class="block h-full rounded-full bg-brand transition-all duration-700" :style="{ width: `${(Number(row.count) / Math.max(openOrders, 1)) * 100}%` }"></span></span>
              <b class="w-10 shrink-0 text-end text-sm tabular-nums text-brand-navy">{{ number(row.count) }}</b>
            </li>
          </ul>
        </article>
      </div>

      <div class="grid gap-4 xl:grid-cols-2">
        <article class="chart-card rise-in">
          <h2 class="font-extrabold text-brand-navy">{{ t('pareto') }}</h2><p class="mt-1 text-xs text-slate-400">{{ t('paretoSubtitle') }}</p>
          <p v-if="!topCauses.length" class="grid h-40 place-items-center text-sm text-slate-400">{{ t('noPareto') }}</p>
          <ol v-else class="mt-4 space-y-3.5">
            <li v-for="(row, i) in topCauses" :key="row.category">
              <div class="mb-1 flex items-center justify-between gap-3 text-xs"><span class="flex min-w-0 items-center gap-2"><b class="grid h-5 w-5 shrink-0 place-items-center rounded-md text-[10px]" :class="i === 0 ? 'bg-red-50 text-red-600' : 'bg-slate-100 text-slate-500'">{{ i + 1 }}</b><span class="truncate font-semibold text-slate-700">{{ downtimeCategoryLabel(row.category, locale.locale) }}</span></span><span class="shrink-0 tabular-nums text-slate-500"><b class="text-slate-800">{{ durationLabel(row.minutes) }}</b> · {{ number(row.events) }} {{ t('events') }}</span></div>
              <div class="h-2 overflow-hidden rounded-full bg-slate-100"><span class="block h-full rounded-full bg-gradient-to-r from-accent to-orange-300 transition-all duration-700" :style="{ width: `${(row.minutes / maxCause) * 100}%` }"></span></div>
            </li>
          </ol>
        </article>

        <article class="chart-card rise-in">
          <h2 class="font-extrabold text-brand-navy">{{ t('mttrByDept') }}</h2><p class="mt-1 text-xs text-slate-400">{{ t('mttrByDeptSubtitle') }}</p>
          <p v-if="!mttrRows.length" class="grid h-40 place-items-center text-sm text-slate-400">{{ t('noMttrData') }}</p>
          <ul v-else class="mt-4 space-y-3.5">
            <li v-for="row in mttrRows" :key="row.department">
              <div class="mb-1 flex items-center justify-between gap-3 text-xs"><span class="truncate font-semibold text-slate-700">{{ departmentLabel(row.department, locale.locale) }}</span><span class="shrink-0 tabular-nums text-slate-500"><b class="text-slate-800">{{ durationLabel(Number(row.mttr_minutes)) }}</b> · {{ number(row.closed_count) }} {{ t('closedCount') }}</span></div>
              <div class="h-2 overflow-hidden rounded-full bg-slate-100"><span class="block h-full rounded-full bg-gradient-to-r from-violet-500 to-violet-300 transition-all duration-700" :style="{ width: `${(Number(row.mttr_minutes) / maxMttr) * 100}%` }"></span></div>
            </li>
          </ul>
        </article>
      </div>

      <footer class="px-1 pb-2 text-[10px] text-slate-400">{{ t('dataSource') }}</footer>
    </template>
  </section>
</template>
