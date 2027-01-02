<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { Maximize2, Minimize2 } from 'lucide-vue-next'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { liveChannel, supabase } from '../api/supabase'
import { useLocaleStore } from '../stores/locale'
import { departmentLabel, shortId, TRIAL_MACHINE } from '../lib/workOrders'
import { startDepartmentSync, stopDepartmentSync } from '../lib/departmentSync'
import { markActivity } from '../lib/idle'
import { createLiveRefresh } from '../lib/liveRefresh'
import { buildTvRows, TV_WINDOW_HOURS, type TvColor, type TvWorkOrder } from '../lib/tvCards'

// Maintenance-hall TV: one row per production line, colour-coded cards,
// updates itself (realtime + 60 s safety poll), no interaction needed.
const locale = useLocaleStore()
const t = locale.t
const logoUrl = `${import.meta.env.BASE_URL}energya-logo.png`

const workOrders = ref<TvWorkOrder[]>([])
const departments = ref<string[]>()
const now = ref(new Date())
const lastUpdated = ref<Date | null>(null)
const connected = ref(false)
const error = ref('')
const isFullscreen = ref(false)

const rows = computed(() => buildTvRows(workOrders.value, now.value, departments.value))
const intl = computed(() => (locale.locale === 'ar' ? 'ar-EG' : 'en-GB'))
const clock = computed(() => new Intl.DateTimeFormat(intl.value, { hour: '2-digit', minute: '2-digit', hourCycle: 'h23', timeZone: 'Africa/Cairo' }).format(now.value))
const dateLine = computed(() => new Intl.DateTimeFormat(intl.value, { weekday: 'long', day: 'numeric', month: 'long', timeZone: 'Africa/Cairo' }).format(now.value))
const updatedLine = computed(() => lastUpdated.value
  ? new Intl.DateTimeFormat(intl.value, { hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23', timeZone: 'Africa/Cairo' }).format(lastUpdated.value)
  : '—')

const colorClass: Record<TvColor, string> = {
  red: 'border-red-400 bg-red-600/90 text-white',
  grey: 'border-slate-400 bg-slate-600/80 text-white',
  green: 'border-emerald-300 bg-emerald-600/90 text-white',
  black: 'border-slate-500 bg-black text-white',
}
const legend = computed(() => [
  { color: 'red' as const, label: t('tv.legendRed') },
  { color: 'grey' as const, label: t('tv.legendGrey') },
  { color: 'green' as const, label: t('tv.legendGreen') },
  { color: 'black' as const, label: t('tv.legendBlack') },
])

function elapsed(fromIso: string) {
  const mins = Math.max(0, Math.round((now.value.getTime() - new Date(fromIso).getTime()) / 60_000))
  const h = Math.floor(mins / 60)
  const m = mins % 60
  return locale.locale === 'ar' ? (h ? `${h} س ${m} د` : `${m} د`) : (h ? `${h}h ${m}m` : `${m}m`)
}
function cardTimeIso(wo: TvWorkOrder, color: TvColor) {
  if (color === 'red') return wo.created_at
  if (color === 'black') return wo.due_at as string
  return wo.completed_at as string
}

type Row = {
  id: string; title: string; type: string; status: string; created_at: string; completed_at: string | null; due_at: string | null
  machine: { code: string; department: string } | { code: string; department: string }[] | null
}

async function load() {
  if (!supabase) { error.value = t('workOrders.supabaseMissing'); return }
  try {
    const since = new Date(Date.now() - TV_WINDOW_HOURS * 3_600_000).toISOString()
    const { data, error: qErr } = await supabase
      .from('work_orders')
      .select('id, title, type, status, created_at, completed_at, due_at, machine:machines!work_orders_machine_id_fkey(code, department)')
      .neq('machine_id', TRIAL_MACHINE)
      .or(`status.in.(open,assigned,inProgress,pendingParts),completed_at.gte.${since}`)
      .order('created_at', { ascending: false })
      .limit(1000)
    if (qErr) throw qErr
    const list = (data ?? []) as unknown as Row[]
    const pmIds = list.filter((r) => r.type === 'preventive').map((r) => r.id)
    let exceptions = new Set<string>()
    if (pmIds.length) {
      const { data: ex } = await supabase.from('pm_readings').select('work_order_id').eq('is_exception', true).in('work_order_id', pmIds)
      exceptions = new Set((ex ?? []).map((r: { work_order_id: string }) => r.work_order_id))
    }
    workOrders.value = list.map((r) => {
      const machine = Array.isArray(r.machine) ? r.machine[0] : r.machine
      return {
        id: r.id, title: r.title, type: r.type, status: r.status, created_at: r.created_at, completed_at: r.completed_at, due_at: r.due_at,
        department: machine?.department ?? '', machineCode: machine?.code ?? shortId(r.id), hasPmException: exceptions.has(r.id),
      }
    })
    lastUpdated.value = new Date()
    error.value = ''
  } catch (cause) {
    error.value = cause instanceof Error ? cause.message : t('tv.loadError')
  }
}

const liveRefresh = createLiveRefresh(load)
let channel: RealtimeChannel | null = null
let pollTimer: ReturnType<typeof setInterval> | null = null
let clockTimer: ReturnType<typeof setInterval> | null = null

async function toggleFullscreen() {
  try {
    if (document.fullscreenElement) await document.exitFullscreen()
    else await document.documentElement.requestFullscreen()
  } catch { /* browser refused (e.g. not user-initiated) */ }
}
function onFullscreenChange() { isFullscreen.value = Boolean(document.fullscreenElement) }

onMounted(() => {
  void load()
  void startDepartmentSync()
  // The rows are the departments this account may see.
  void supabase?.from('machines').select('department').then(({ data }) => { if (data?.length) departments.value = [...new Set((data as { department: string }[]).map((m) => m.department))] })
  clockTimer = setInterval(() => { now.value = new Date(); markActivity() }, 15_000) // nobody touches this screen: it must not sign out
  pollTimer = setInterval(() => liveRefresh.request(), 60_000)
  document.addEventListener('fullscreenchange', onFullscreenChange)
  if (supabase) {
    channel = liveChannel('web-tv')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'work_orders' }, () => liveRefresh.request())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'machines' }, () => liveRefresh.request())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'pm_readings' }, () => liveRefresh.request())
      .subscribe((status) => { connected.value = status === 'SUBSCRIBED' })
  }
})
onUnmounted(() => {
  stopDepartmentSync()
  liveRefresh.dispose()
  if (pollTimer) clearInterval(pollTimer)
  if (clockTimer) clearInterval(clockTimer)
  document.removeEventListener('fullscreenchange', onFullscreenChange)
  if (supabase && channel) void supabase.removeChannel(channel)
})
</script>

<template>
  <div class="tv-screen flex min-h-screen flex-col bg-[#060b18] text-white" :dir="locale.direction" :lang="locale.locale">
    <header class="flex flex-wrap items-center gap-x-6 gap-y-3 border-b border-white/10 px-4 py-4 md:px-8">
      <img :src="logoUrl" alt="Energya Cables" class="h-12 rounded-lg bg-white px-3 py-1.5" />
      <div class="min-w-0">
        <h1 class="text-[30px] font-extrabold leading-tight">{{ t('tv.title') }}</h1>
        <p class="text-lg text-white/60">{{ dateLine }}</p>
      </div>
      <ul class="ms-auto hidden items-center gap-4 text-base xl:flex" :aria-label="t('tv.legend')">
        <li v-for="item in legend" :key="item.color" class="flex items-center gap-2"><span class="h-4 w-4 rounded border" :class="colorClass[item.color]"></span>{{ item.label }}</li>
      </ul>
      <div class="text-end">
        <p class="font-mono text-[40px] font-extrabold leading-none tabular-nums" dir="ltr">{{ clock }}</p>
        <p class="mt-1 text-sm text-white/55">{{ t('tv.updated') }}: <span dir="ltr">{{ updatedLine }}</span></p>
      </div>
      <span v-if="!connected" class="rounded-full bg-amber-400/20 px-3 py-1 text-sm font-bold text-amber-200" role="status">{{ t('tv.reconnecting') }}</span>
      <button type="button" class="grid h-12 w-12 place-items-center rounded-xl border border-white/15 hover:bg-white/10" :aria-label="t('tv.fullscreen')" :title="t('tv.fullscreen')" @click="toggleFullscreen">
        <Minimize2 v-if="isFullscreen" :size="22" /><Maximize2 v-else :size="22" />
      </button>
    </header>

    <p v-if="error" class="mx-8 mt-4 rounded-lg bg-red-500/20 p-3 text-lg text-red-100" role="alert">{{ error }}</p>

    <main class="flex flex-1 flex-col gap-2 overflow-y-auto px-6 py-3">
      <section v-for="row in rows" :key="row.department" class="flex min-h-[112px] flex-1 flex-col items-stretch gap-3 rounded-2xl md:flex-row border border-white/10 bg-white/[0.03] p-2.5" :data-tv-row="row.department">
        <div class="flex shrink-0 flex-col justify-center rounded-xl bg-white/[0.06] px-4 py-2 md:w-56">
          <h2 class="text-[28px] font-extrabold leading-tight">{{ departmentLabel(row.department, locale.locale) }}</h2>
          <p class="mt-1 text-base text-white/70">{{ t('tv.open') }}: <b class="text-white">{{ row.openCount }}</b> · {{ t('tv.breakdownsToday') }}: <b class="text-red-300">{{ row.breakdownsToday }}</b></p>
        </div>
        <div class="grid min-w-0 flex-1 grid-cols-1 gap-2.5 sm:grid-cols-2 lg:grid-cols-4 2xl:grid-cols-8">
          <article v-for="card in row.cards" :key="card.wo.id" class="flex min-w-0 flex-col justify-between rounded-xl border-2 px-3 py-2" :class="colorClass[card.color]">
            <div class="flex items-baseline justify-between gap-2">
              <span class="font-mono text-xl font-extrabold" dir="ltr">{{ card.wo.machineCode }}</span>
              <span class="text-base font-bold opacity-90">{{ elapsed(cardTimeIso(card.wo, card.color)) }}</span>
            </div>
            <p class="line-clamp-2 text-lg font-semibold leading-snug" dir="auto">{{ card.wo.title }}</p>
          </article>
          <p v-if="!row.cards.length" class="col-span-full self-center text-lg text-white/35">{{ t('tv.allClear') }}</p>
        </div>
        <span v-if="row.hiddenCount" class="self-center whitespace-nowrap rounded-full bg-white/10 px-3 py-1 text-base font-bold">+{{ row.hiddenCount }}</span>
      </section>
    </main>
  </div>
</template>
