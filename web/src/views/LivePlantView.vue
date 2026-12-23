<script setup lang="ts">
import { onMounted, onUnmounted, computed, ref, watch } from 'vue'
import { RouterLink, useRoute } from 'vue-router'
import { Radio, Search, TriangleAlert, WifiOff, X } from 'lucide-vue-next'
import IsoIcon from '../components/IsoIcon.vue'
import { isoForDepartment, MACHINE_TONE, machineCard } from '../lib/isoLookup'
import StatusBadge from '../components/StatusBadge.vue'
import { useDeptScopeStore } from '../stores/deptScope'
import { useLiveMonitoringStore, type Machine } from '../stores/liveMonitoring'
import { useLocaleStore } from '../stores/locale'
import { useFactoryStore } from '../stores/factory'
import { liveDepartmentNames } from '../lib/departmentSync'
import { supabase } from '../api/supabase'
import { relativeTime } from '../lib/workOrders'
import { countMachineGroups, machineGroup, type MachineGroup } from '../lib/dashboard'

const deptScope = useDeptScopeStore()
const factory = useFactoryStore()
const live = useLiveMonitoringStore()
const locale = useLocaleStore()
const t = locale.t
// Power's original department order first; any other department (e.g. Telecom's tel_*)
// comes from the live factory_departments list, so new departments show up without a release.
const legacyDepartments = computed<Record<string, string>>(() => ({ drawing: t('downtime.departments.drawing'), ccv: t('downtime.departments.ccv'), stranding: t('downtime.departments.stranding'), tapeArmour: t('downtime.departments.tapeArmour'), armouring: t('downtime.departments.armouring'), extrusion: t('downtime.departments.extrusion'), assembly: t('downtime.departments.assembly'), screening: t('downtime.departments.screening'), rewinding: t('downtime.departments.rewinding') }))
const departments = computed<Record<string, string>>(() => {
  const out: Record<string, string> = {}
  const label = (code: string) => {
    const live = liveDepartmentNames[code]
    return (live && (locale.locale === 'ar' ? live.ar : live.en)) || legacyDepartments.value[code] || code
  }
  // liveDepartmentNames is already limited by RLS to the user's factories; before it loads,
  // fall back to the legacy list so the page is never empty.
  const known = Object.keys(liveDepartmentNames)
  for (const code of Object.keys(legacyDepartments.value)) if (!known.length || known.includes(code)) out[code] = label(code)
  for (const code of known) if (!(code in out)) out[code] = label(code)
  for (const m of live.machines) if (m.department && !(m.department in out)) out[m.department] = label(m.department)
  return out
})
const now = ref(Date.now())
type StatusFilter = 'all' | MachineGroup
// The dashboard links here with the filter already chosen: /plant-floor?status=down&dept=ccv
const route = useRoute()
const linked = String(route.query.status ?? '')
const statusFilter = ref<StatusFilter>((['running', 'partial', 'idle', 'down', 'repair'] as const).find((key) => key === linked) ?? 'all')
const deptFilter = ref(String(route.query.dept ?? ''))
const search = ref('')
const filtering = computed(() => statusFilter.value !== 'all' || Boolean(deptFilter.value) || Boolean(search.value.trim()))
const scopedMachines = computed(() => deptScope.filterItems(live.machines, (m) => m.department).filter((m) => !deptFilter.value || m.department === deptFilter.value))
const counts = computed(() => ({ all: scopedMachines.value.length, ...countMachineGroups(scopedMachines.value) }))
// Since when each stopped machine has had an open breakdown report.
const stoppedSince = ref<Record<string, string>>({})
watch(() => live.machines, async () => {
  if (!supabase) return
  const { data } = await supabase.from('work_orders').select('machine_id, created_at, down_since, partial_since').eq('type', 'breakdown').in('status', ['open', 'assigned', 'inProgress', 'pendingParts']).order('created_at', { ascending: false }).limit(500)
  // What the card says began then: running in part, the last stop, or the report itself.
  stoppedSince.value = Object.fromEntries((data ?? []).map((o) => [o.machine_id, o.partial_since ?? o.down_since ?? o.created_at]))
}, { immediate: true })
// What needs somebody comes first: breakdowns, stops, repairs, then the running ones.
const URGENCY = ['downtimeMaintenance', 'downtimeProcess', 'underRepair', 'partial', 'idle', 'preventiveMaintenance', 'running', 'offline']
const filterChips = computed(() => [
  { key: 'all' as const, label: t('plant.filterAll'), dot: 'bg-slate-400' },
  { key: 'running' as const, label: t('plant.filterRunning'), dot: 'bg-status-running' },
  { key: 'partial' as const, label: locale.locale === 'ar' ? 'شغالة جزئي' : 'In part', dot: 'bg-cyan-700' },
  { key: 'idle' as const, label: t('plant.filterIdle'), dot: 'bg-status-idle' },
  { key: 'down' as const, label: t('plant.filterDown'), dot: 'bg-status-downMaintenance' },
  { key: 'repair' as const, label: t('plant.filterRepair'), dot: 'bg-status-underRepair' },
])
function matches(machine: Machine) {
  if (statusFilter.value !== 'all' && machineGroup(machine.status) !== statusFilter.value) return false
  const query = search.value.trim().toLowerCase()
  return !query || machine.code.toLowerCase().includes(query) || (machine.name ?? '').toLowerCase().includes(query)
}
const grouped = computed(() => {
  let offset = 0
  return Object.entries(departments.value)
    .filter(([key]) => factory.matchesDept(key) && (!deptFilter.value || key === deptFilter.value))
    .filter(([key]) => !deptScope.isScoped || deptScope.showOther || !deptScope.userDepts.length || deptScope.userDepts.includes(key))
    .sort(([a], [b]) => Number(deptScope.isOtherDept(a)) - Number(deptScope.isOtherDept(b)))
    .map(([key, name]) => {
      // A supervisor's own machines (user_machine_assignments) come first in their department.
      const machines = scopedMachines.value
        .filter((m) => m.department === key && matches(m))
        .sort((a, b) => Number(factory.isAssigned(b.id)) - Number(factory.isAssigned(a.id)) || URGENCY.indexOf(a.status) - URGENCY.indexOf(b.status) || a.code.localeCompare(b.code, 'en', { numeric: true }))
      const group = { key, name, isOther: deptScope.isOtherDept(key), machines, offset, running: machines.filter((m) => m.status === 'running').length }
      offset += machines.length
      return group
    })
    .filter((group) => group.machines.length || !filtering.value)
})
const matchCount = computed(() => grouped.value.reduce((sum, group) => sum + group.machines.length, 0))
// Machines that need someone's attention right now, longest-down first.
const attention = computed(() => scopedMachines.value
  .filter((m) => ['down', 'repair'].includes(machineGroup(m.status)))
  .sort((a, b) => (b.active_downtime_minutes ?? 0) - (a.active_downtime_minutes ?? 0)))
const totalDown = computed(() => counts.value.down + counts.value.repair)

let timer: ReturnType<typeof setInterval> | null = null
onMounted(() => { void live.subscribe(); timer = setInterval(() => { now.value = Date.now() }, 30000) })
onUnmounted(() => { if (timer) clearInterval(timer); void live.unsubscribe() })
</script>

<template>
  <div :dir="locale.direction">
    <!-- hero -->
    <header class="page-head">
      <div>
        <h1>{{ t('plant.title') }}</h1>
        <p class="sub">{{ t('plant.subtitle') }}</p>
      </div>
      <div class="flex flex-wrap items-end gap-5 md:gap-7">
        <div>
          <p class="text-3xl font-extrabold leading-none tabular-nums text-emerald-700">{{ counts.running }}<span class="mx-1 text-base font-semibold text-slate-400">/ {{ scopedMachines.length }}</span></p>
          <p class="mt-1 text-xs text-slate-500">{{ locale.locale === 'ar' ? 'ماكينة تعمل الآن' : 'machines running now' }}</p>
        </div>
        <div>
          <p class="text-3xl font-extrabold leading-none tabular-nums" :class="totalDown ? 'text-red-700' : 'text-slate-400'">{{ totalDown }}</p>
          <p class="mt-1 text-xs text-slate-500">{{ locale.locale === 'ar' ? 'متوقفة / قيد الإصلاح' : 'down / in repair' }}</p>
        </div>
        <span class="inline-flex items-center gap-2 rounded-full px-3 py-1.5 text-xs font-semibold" :class="live.connected ? 'bg-emerald-50 text-emerald-700' : 'bg-red-50 text-red-700'">
          <Radio v-if="live.connected" :size="13" />
          <WifiOff v-else :size="13" />
          {{ live.connected ? t('plant.connected') : t('plant.disconnected') }}
        </span>
        <RouterLink to="/machines/qr-print" class="btn-outline">{{ t('qrPrint.printAllBtn') }}</RouterLink>
      </div>
    </header>

    <!-- needs attention -->
    <div v-if="attention.length && !live.loading" class="mb-5 flex flex-wrap items-center gap-2 rounded-xl border border-red-200 bg-red-50 p-3">
      <span class="inline-flex items-center gap-1.5 pe-1 text-xs font-extrabold text-red-700"><TriangleAlert :size="15" />{{ t('plant.needsAttention') }}</span>
      <RouterLink v-for="m in attention.slice(0, 8)" :key="m.id" :to="`/machines/${encodeURIComponent(m.code || m.id)}`" class="inline-flex items-center gap-1.5 rounded-full border border-red-200 bg-white px-2.5 py-1 text-xs font-bold text-red-800 transition-colors hover:border-red-400">
        <i class="h-1.5 w-1.5 rounded-full" :class="m.status === 'underRepair' ? 'bg-status-underRepair' : 'bg-status-downMaintenance'"></i>{{ m.code }}
      </RouterLink>
      <span v-if="attention.length > 8" class="text-xs font-semibold text-red-700">{{ t('plant.more').replace('{n}', String(attention.length - 8)) }}</span>
    </div>

    <!-- filters -->
    <div v-if="!live.loading && scopedMachines.length" class="mb-6 flex flex-wrap items-center justify-between gap-3">
      <div class="flex flex-wrap gap-2" role="group">
        <button v-for="chip in filterChips" :key="chip.key" type="button" class="chip" :class="{ 'is-on': statusFilter === chip.key }" :aria-pressed="statusFilter === chip.key" @click="statusFilter = chip.key">
          <i class="h-2 w-2 rounded-full" :class="chip.dot"></i>{{ chip.label }}<b>{{ counts[chip.key] }}</b>
        </button>
      </div>
      <button v-if="deptFilter" type="button" class="chip is-on" @click="deptFilter = ''">{{ departments[deptFilter] ?? deptFilter }}<X :size="13" /></button>
      <label class="relative block w-full sm:w-64">
        <Search :size="15" class="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-slate-400" />
        <input v-model="search" type="search" class="form-control !min-h-10 !ps-9 !text-sm" :placeholder="t('plant.searchPlaceholder')" :aria-label="t('plant.searchPlaceholder')" />
      </label>
    </div>

    <p v-if="live.error" class="rounded-lg bg-accent-50 p-4 text-accent-dark">{{ live.error }}</p>
    <div v-else-if="live.loading" class="grid grid-cols-2 gap-4 sm:grid-cols-3 xl:grid-cols-5">
      <div v-for="i in 10" :key="i" class="skeleton h-28 rounded-2xl"></div>
    </div>

    <div v-else-if="filtering && !matchCount" class="rounded-2xl border border-dashed bg-white p-10 text-center text-slate-500">
      {{ t('plant.noMatch') }}
      <button type="button" class="mt-3 inline-flex items-center gap-1.5 rounded-lg px-3 py-2 text-sm font-bold text-brand-dark hover:bg-brand-50" @click="statusFilter = 'all'; deptFilter = ''; search = ''"><X :size="14" />{{ t('workOrders.clear') }}</button>
    </div>
    <div v-else class="space-y-9">
      <section v-for="group in grouped" :key="group.key" class="dept-section">
        <div class="mb-3 flex items-center justify-between gap-3 border-b border-slate-200 pb-2">
          <h2 class="flex items-center gap-2.5 text-lg font-extrabold text-brand-navy">{{ group.name }}<span v-if="group.isOther" class="rounded-full bg-amber-100 px-2.5 py-0.5 text-[11px] font-bold text-amber-800">{{ t('deptScope.otherDeptBadge') }}</span></h2>
          <div class="flex items-center gap-2.5">
            <span class="text-xs font-bold tabular-nums text-slate-600">{{ group.running }}/{{ group.machines.length }} {{ locale.locale === 'ar' ? 'تعمل' : 'running' }}</span>
            <div class="h-1.5 w-24 overflow-hidden rounded-full bg-slate-100">
              <span class="meter-fill block h-full rounded-full bg-emerald-500" :style="{ width: `${group.machines.length ? (group.running / group.machines.length) * 100 : 0}%` }"></span>
            </div>
          </div>
        </div>

        <div v-if="!group.machines.length" class="rounded-xl border border-dashed p-5 text-sm text-slate-500">{{ t('plant.noData') }}</div>
        <div v-else class="grid grid-cols-2 gap-4 sm:grid-cols-3 xl:grid-cols-5">
          <RouterLink
            v-for="machine in group.machines" :key="machine.id" :to="`/machines/${encodeURIComponent(machine.code || machine.id)}`"
            class="machine-card p-4 outline-none"
            :data-status="machine.status" :style="machineCard(machine.status)"
          >
            <div class="flex items-start justify-between gap-2">
              <div class="min-w-0">
                <span class="code-plate text-sm">{{ machine.code }}</span>
                <p class="mt-1.5 line-clamp-2 text-xs font-semibold text-slate-700">{{ machine.name }}</p>
              </div>
              <IsoIcon :name="isoForDepartment(machine.department)" :tone="MACHINE_TONE(machine.status)" :size="56" />
            </div>
            <div class="mt-2 flex flex-wrap items-center gap-2">
              <StatusBadge :status="machine.status" solid class="!px-2.5 !py-0.5" />
              <span v-if="stoppedSince[machine.id]" class="text-xs font-bold text-slate-700">{{ relativeTime(stoppedSince[machine.id], locale.locale) }}</span>
            </div>
            <template v-if="machine.active_downtime_id">
              <p class="mt-2 line-clamp-1 text-xs font-bold text-red-700">{{ machine.active_downtime_reason || (locale.locale === 'ar' ? 'توقف نشط' : 'Active downtime') }}</p>
              <p v-if="machine.active_downtime_started_at" class="mt-0.5 text-xs font-semibold tabular-nums text-slate-600">{{ locale.locale === 'ar' ? 'متوقفة منذ' : 'down for' }} <b class="text-slate-900">{{ Math.max(0, Math.floor((now - new Date(machine.active_downtime_started_at).getTime()) / 60000)) }}</b> {{ locale.locale === 'ar' ? 'دقيقة' : 'min' }}</p>
            </template>
          </RouterLink>
        </div>
      </section>
    </div>
  </div>
</template>
