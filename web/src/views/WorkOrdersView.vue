<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { AlarmClock, CalendarDays, Camera, Check, CircleCheck, Columns3, Download, LayoutList, Layers, MessageSquare, Plus, Search, SlidersHorizontal, Table2, TriangleAlert, Wrench, X } from 'lucide-vue-next'
import StatTile from '../components/StatTile.vue'
import WoCard, { type BoardWorkOrder } from '../components/wo/WoCard.vue'
import WoBoard from '../components/wo/WoBoard.vue'
import WoCalendar from '../components/wo/WoCalendar.vue'
import { useAuthStore } from '../stores/auth'
import { useDeptScopeStore } from '../stores/deptScope'
import { useConfigStore } from '../stores/config'
import { allowedTargets, boardDropAction, loadWoView, saveWoView, type BoardStatus, type WoView } from '../lib/woBoard'
import { liveChannel, supabase } from '../api/supabase'
import {
  assignWorkOrder,
  closeWorkOrder,
  fetchTechnicians,
  rejectCompletion,
  canReview,
  type Technician,
  departmentLabel,
  formatDateTime,
  priorityInfo,
  relativeTime,
  shortId,
  statusClass,
  statusLabel,
  typeLabel,
  workOrderPriorities,
  workOrderStatuses,
  workOrderTypes,
  TRIAL_MACHINE,
} from '../lib/workOrders'
import { holdLabel, partialLabel } from '../lib/field'
import { friendlyError } from '../lib/adminUi'
import { fetchNames } from '../lib/people'
import { isOrderOverdue, workStage } from '../lib/dashboard'
import { useLocaleStore } from '../stores/locale'
import { createLiveRefresh } from '../lib/liveRefresh'

type Machine = { code: string; name: string; department: string }
type WorkOrder = {
  id: string
  code: string
  title: string
  description: string | null
  machine_id: string
  type: string
  breakdown_type: string | null
  status: string
  priority: string
  reported_by: string | null
  assigned_to_technician_id: string | null
  started_at: string | null
  acknowledged_at: string | null
  due_at: string | null
  hold_reason: string | null
  running_percent: number | null
  version: number
  created_at: string
  updated_at: string
  machine: Machine | Machine[] | null
}

// Cap the payload so the page stays fast as the table grows over the years.
const ROW_LIMIT = 500
const runsInPart = (row: WorkOrder) => (['open', 'assigned', 'inProgress', 'pendingParts'].includes(row.status) ? row.running_percent : null)
const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const config = useConfigStore()
const deptScope = useDeptScopeStore()
const locale = useLocaleStore()
const t = locale.t
const rows = ref<WorkOrder[]>([])
const people = ref<Record<string, string>>({})
const engagement = ref<Record<string, { photo_count: number; comment_count: number }>>({})
const error = ref('')
const loading = ref(true)
const refreshing = ref(false)
// Links from other pages open the list already filtered: /work-orders?type=breakdown&quick=new
const fromLink = (key: string) => (typeof route.query[key] === 'string' ? (route.query[key] as string) : '')
const departmentFilter = ref(fromLink('dept'))
const statusFilter = ref(fromLink('status'))
const priorityFilter = ref(fromLink('priority'))
const typeFilter = ref(fromLink('type'))
const specialtyFilter = ref(fromLink('specialty'))
const technicianFilter = ref(fromLink('tech'))
const showFilters = ref(false)
const departmentKeys = computed(() => [...new Set(scopedRows.value.map((row) => machineOf(row)?.department).filter((d): d is string => Boolean(d)))].sort())

// ---- views: list / table / board / calendar (Map deferred per plan) ----
const view = ref<WoView>(loadWoView())
function setView(next: WoView) { view.value = next; saveWoView(next) }
const views = computed(() => [
  { key: 'list' as const, label: t('woViews.list'), icon: LayoutList },
  { key: 'table' as const, label: t('woViews.table'), icon: Table2 },
  { key: 'board' as const, label: t('woViews.board'), icon: Columns3 },
  { key: 'calendar' as const, label: t('woViews.calendar'), icon: CalendarDays },
])

const boardRows = computed<BoardWorkOrder[]>(() => filteredRows.value.map((row) => ({
  id: row.id,
  title: row.title,
  code: row.code,
  status: row.status,
  priority: row.priority,
  type: row.type,
  trades: row.breakdown_type ? [row.breakdown_type] : [],
  due_at: row.due_at,
  machineCode: machineOf(row)?.code ?? shortId(row.machine_id),
  assigneeName: row.assigned_to_technician_id ? technicianName(row.assigned_to_technician_id) : null,
  photos: engagement.value[row.id]?.photo_count ?? 0,
  comments: engagement.value[row.id]?.comment_count ?? 0,
  hold: row.status === 'pendingParts' ? row.hold_reason : null,
  percent: runsInPart(row),
})))

function boardContext(woId: string) {
  const row = rows.value.find((r) => r.id === woId)
  const dept = row ? machineOf(row)?.department : undefined
  if (!deptScope.canActOnDept(dept)) {
    return { canAssign: false, isSupervisor: false, isAssignee: false }
  }
  return {
    canAssign: config.can('order_assign') && config.technicianAssign,
    isSupervisor: Boolean(row) && !openTracks.value.has(woId) && canReview(row, auth.user?.id, auth.role, deptScope.userDepts, dept ?? null,
      { allowed: config.can('order_close'), mustDiffer: config.orderFlow.reviewer_must_differ, testRun: ['breakdown', 'corrective'].includes(row!.type) ? config.orderFlow.test_run : 'optional' }),
    isAssignee: config.orderFlow.reviewer_must_differ && Boolean(auth.user?.id && row?.assigned_to_technician_id === auth.user.id),
  }
}
const targetsFor = (wo: BoardWorkOrder): BoardStatus[] => allowedTargets(wo.status, boardContext(wo.id))

// ---- board actions (same RPCs as the work-order detail page) ----
const notice = ref('')
const actionError = ref('')
const actionLoading = ref(false)
const pending = ref<{ row: WorkOrder; action: 'assign' | 'close' | 'reject' } | null>(null)
const technicians = ref<Technician[]>([])
const selectedTechnician = ref('')
const rejectReason = ref('')

async function onMove(id: string, to: BoardStatus) {
  const row = rows.value.find((r) => r.id === id)
  if (!row) return
  actionError.value = ''
  const action = boardDropAction(row.status, to, boardContext(id))
  if (!action) { notice.value = t('woViews.notAllowed'); return }
  notice.value = ''
  pending.value = { row, action }
  if (action === 'assign') {
    selectedTechnician.value = row.assigned_to_technician_id ?? ''
    try { technicians.value = await fetchTechnicians(config.workerRoles) } catch (cause) { actionError.value = friendlyError(cause, locale.locale === 'ar') }
  }
  if (action === 'reject') rejectReason.value = ''
}

async function confirmPending() {
  const current = pending.value
  if (!current) return
  if (current.action === 'assign' && !selectedTechnician.value) return
  if (current.action === 'reject' && !rejectReason.value.trim()) return
  actionLoading.value = true
  actionError.value = ''
  try {
    if (current.action === 'assign') {
      await assignWorkOrder(current.row, selectedTechnician.value)
      notice.value = t('workOrders.assignedSuccess')
    } else if (current.action === 'close') {
      await closeWorkOrder(current.row, '')
      notice.value = t('workOrders.closedSuccess')
    } else {
      await rejectCompletion(current.row, rejectReason.value)
      notice.value = t('workOrders.rejectedSuccess')
    }
    pending.value = null
    await refresh()
  } catch (cause) {
    const e = cause as { message?: string; code?: string } | null
    if (/version mismatch|conflict|40001/i.test(`${e?.message ?? ''} ${e?.code ?? ''}`)) { pending.value = null; notice.value = t('workOrders.conflict'); await refresh() }
    else actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally {
    actionLoading.value = false
  }
}

const liveRefresh = createLiveRefresh(refresh)
let channel: ReturnType<NonNullable<typeof supabase>['channel']> | null = null

const scopedRows = computed(() => deptScope.filterItems(rows.value, (row) => machineOf(row)?.department))

const technicianOptions = computed(() => {
  const ids = [...new Set(scopedRows.value.map((row) => row.assigned_to_technician_id).filter((id): id is string => Boolean(id)))].sort()
  return ids.map((id) => ({ id, name: people.value[id] || shortId(id) }))
})

const activeFilterCount = computed(() => [departmentFilter.value, statusFilter.value, priorityFilter.value, typeFilter.value, specialtyFilter.value, technicianFilter.value, quick.value === 'open'].filter(Boolean).length)

const baseRows = computed(() => scopedRows.value.filter((row) => {
  const machine = machineOf(row)
  const matchesSpecialty = !specialtyFilter.value
    || (specialtyFilter.value === 'mechanical' && (row.breakdown_type === 'mechanical' || row.breakdown_type === 'mechanical_electrical'))
    || (specialtyFilter.value === 'electrical' && (row.breakdown_type === 'electrical' || row.breakdown_type === 'mechanical_electrical'))
    || (specialtyFilter.value === 'mechanical_electrical' && row.breakdown_type === 'mechanical_electrical')
  return (!departmentFilter.value || machine?.department === departmentFilter.value)
    && (!statusFilter.value || row.status === statusFilter.value)
    && (!priorityFilter.value || row.priority === priorityFilter.value)
    && (!typeFilter.value || row.type === typeFilter.value)
    && matchesSpecialty
    && (!technicianFilter.value || row.assigned_to_technician_id === technicianFilter.value)
    && matchesSearch(row)
}))
const filteredRows = computed(() => baseRows.value.filter((row) => matchesQuick(row, quick.value)))

const truncated = computed(() => rows.value.length >= ROW_LIMIT)
type Quick = 'all' | 'open' | 'new' | 'active' | 'waiting' | 'overdue'
const QUICK: readonly Quick[] = ['all', 'open', 'new', 'active', 'waiting', 'overdue']
const quick = ref<Quick>(QUICK.find((key) => key === fromLink('quick')) ?? 'all')
const search = ref(fromLink('q'))
// The address keeps the filters, so Back returns to the same list.
watch([departmentFilter, statusFilter, priorityFilter, typeFilter, specialtyFilter, technicianFilter, quick, search], () => {
  const all = { dept: departmentFilter.value, status: statusFilter.value, priority: priorityFilter.value, type: typeFilter.value, specialty: specialtyFilter.value, tech: technicianFilter.value, quick: quick.value === 'all' ? '' : quick.value, q: search.value.trim() }
  const query = new URLSearchParams(Object.entries(all).filter(([, v]) => v)).toString()
  window.history.replaceState(window.history.state, '', `${window.location.pathname}${query ? `?${query}` : ''}`)
})
// The tiles count what the other filters leave, so a tile always matches the list it opens.
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const countOf = (key: Quick) => baseRows.value.filter((row) => matchesQuick(row, key)).length
const tiles = computed(() => [
  { key: 'all', label: tx('الكل', 'All'), value: baseRows.value.length, tone: 'brand', icon: Layers },
  { key: 'new', label: tx('جديدة', 'New'), value: countOf('new'), tone: 'red', icon: TriangleAlert },
  { key: 'active', label: tx('شغالين عليها', 'Being worked on'), value: countOf('active'), tone: 'amber', icon: Wrench },
  { key: 'waiting', label: tx('خلصت ومستنية تتقفل', 'Done, waiting to be closed'), value: countOf('waiting'), tone: 'emerald', icon: CircleCheck },
  { key: 'overdue', label: tx('متأخرة', 'Overdue'), value: countOf('overdue'), tone: 'red', icon: AlarmClock },
] as const)
function matchesQuick(row: WorkOrder, key: Quick) {
  if (key === 'all') return true
  if (key === 'overdue') return isOrderOverdue(row)
  const stage = workStage(row.status)
  return key === 'open' ? stage === 'new' || stage === 'active' : stage === key
}
function matchesSearch(row: WorkOrder) {
  const query = search.value.trim().toLowerCase()
  if (!query) return true
  const machine = machineOf(row)
  return [row.title, row.code, machine?.code, machine?.name].some((value) => value?.toLowerCase().includes(query))
}

function machineOf(row: WorkOrder): Machine | null {
  if (Array.isArray(row.machine)) return row.machine[0] ?? null
  return row.machine
}

function technicianName(id: string | null): string {
  if (!id) return t('workOrders.unassigned')
  return people.value[id] || `${t('workOrders.techPrefix')}${shortId(id)}`
}

function openWorkOrder(id: string) {
  void router.push(`/work-orders/${id}`)
}

async function loadProfiles(workOrders: WorkOrder[]) {
  if (!supabase) return
  people.value = await fetchNames(workOrders.map((row) => row.assigned_to_technician_id))
}

/** Orders of two trades where one half is still open: they cannot be closed yet. */
const openTracks = ref(new Set<string>())
async function loadTracks() {
  if (!supabase) return
  const { data } = await supabase.from('work_order_specialty_tracks').select('work_order_id, status')
  const all = (data ?? []) as { work_order_id: string; status: string }[]
  const count: Record<string, number> = {}
  for (const r of all) count[r.work_order_id] = (count[r.work_order_id] ?? 0) + 1
  openTracks.value = new Set(all.filter((r) => r.status !== 'completed' && count[r.work_order_id]! > 1).map((r) => r.work_order_id))
}

async function loadEngagement(workOrders: WorkOrder[]) {
  if (!supabase || !workOrders.length) {
    engagement.value = {}
    return
  }
  const ids = workOrders.map((row) => row.id)
  const { data } = await supabase
    .from('v_work_order_engagement')
    .select('work_order_id, photo_count, comment_count')
    .in('work_order_id', ids)
  engagement.value = Object.fromEntries(
    ((data ?? []) as { work_order_id: string; photo_count: number; comment_count: number }[]).map((row) => [
      row.work_order_id,
      { photo_count: row.photo_count, comment_count: row.comment_count },
    ]),
  )
}

async function refresh() {
  if (!supabase) {
    error.value = t('workOrders.supabaseMissing')
    loading.value = false
    return
  }

  refreshing.value = !loading.value
  try {
    const { data, error: queryError } = await supabase
      .from('work_orders')
      .select('id, code, title, description, machine_id, type, breakdown_type, status, priority, reported_by, assigned_to_technician_id, started_at, acknowledged_at, due_at, hold_reason, running_percent, version, created_at, updated_at, machine:machines!work_orders_machine_id_fkey(code, name, department)')
      .order('created_at', { ascending: false })
      .limit(ROW_LIMIT)

    if (queryError) throw queryError
    const workOrders = (data ?? []) as unknown as WorkOrder[]
    rows.value = workOrders
    error.value = ''
    await Promise.all([loadProfiles(workOrders), loadEngagement(workOrders), loadTracks()])
  } catch (cause) {
    error.value = friendlyError(cause, locale.locale === 'ar')
  } finally {
    loading.value = false
    refreshing.value = false
  }
}

// Cells that start with = + - @ would be run as formulas by Excel, so they are prefixed with an apostrophe.
function csvCell(value: string) {
  const safe = /^[=+\-@\t\r]/.test(value) ? `'${value}` : value
  return `"${safe.replaceAll('"', '""')}"`
}
function exportCsv() {
  const head = [t('workOrders.id'), t('workOrders.heading'), t('workOrders.machine'), t('workOrders.department'), t('workOrders.assignee'), t('workOrders.type'), t('workOrders.status'), t('workOrders.priority'), t('workOrders.created')]
  const body = filteredRows.value.filter((row) => row.machine_id !== TRIAL_MACHINE).map((row) => {
    const machine = machineOf(row)
    return [row.code, row.title, machine?.code ?? shortId(row.machine_id), departmentLabel(machine?.department, locale.locale), technicianName(row.assigned_to_technician_id), typeLabel(row.type, locale.locale), statusLabel(row.status, locale.locale), priorityInfo(row.priority, locale.locale).label, formatDateTime(row.created_at, locale.locale)]
  })
  const text = '\uFEFF' + [head, ...body].map((line) => line.map((cell) => csvCell(String(cell))).join(',')).join('\r\n')
  const url = URL.createObjectURL(new Blob([text], { type: 'text/csv;charset=utf-8' }))
  const link = document.createElement('a')
  link.href = url
  link.download = `work-orders-${new Date().toISOString().slice(0, 10)}.csv`
  link.click()
  URL.revokeObjectURL(url)
}

const canCreateWorkOrder = computed(() => config.can('order_create'))

function clearFilters() {
  quick.value = 'all'
  search.value = ''
  departmentFilter.value = ''
  statusFilter.value = ''
  priorityFilter.value = ''
  typeFilter.value = ''
  specialtyFilter.value = ''
  technicianFilter.value = ''
}

onMounted(() => {
  void refresh()
  if (supabase) {
    channel = liveChannel('web-work-orders')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'work_orders' }, () => liveRefresh.request())
      .subscribe()
  }
})

onUnmounted(() => { liveRefresh.dispose();
  if (supabase && channel) void supabase.removeChannel(channel)
})
</script>

<template>
  <section :dir="locale.direction">
    <div class="page-head">
      <div>
        <h1>{{ t('workOrders.title') }}</h1>
        <p class="sub">{{ t('workOrders.subtitle') }}</p>
      </div>
      <div class="flex items-center gap-3">
        <p v-if="refreshing" class="flex items-center gap-1.5 text-xs text-slate-500" role="status"><i class="h-1.5 w-1.5 animate-pulse rounded-full bg-brand"></i>{{ t('workOrders.refresh') }}</p>
        <RouterLink
          v-if="canCreateWorkOrder"
          to="/work-orders/new"
          data-testid="wo-create-btn"
          class="btn-primary"
        >
          <Plus :size="15" />
          {{ t('workOrders.createBtn') }}
        </RouterLink>
      </div>
    </div>

    <p v-if="loading" class="rounded-xl border bg-white p-6 text-slate-500" role="status">{{ t('workOrders.loading') }}</p>
    <p v-else-if="error && !rows.length" class="rounded-lg bg-accent-50 p-4 text-accent-dark" role="alert">{{ error }}</p>
    <template v-else>
      <!-- summary tiles double as quick filters -->
      <div class="mb-5 grid grid-cols-2 gap-3 sm:grid-cols-3 xl:grid-cols-5">
        <StatTile v-for="tile in tiles" :key="tile.key" interactive :active="quick === tile.key" :label="tile.label" :value="tile.value" :tone="tile.tone" :icon="tile.icon" @select="quick = quick === tile.key ? 'all' : tile.key" />
      </div>
      <div class="mb-5 flex flex-wrap items-center gap-3">
        <label class="relative block min-w-0 flex-1 sm:max-w-sm">
          <Search :size="15" class="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-slate-400" />
          <input v-model="search" type="search" class="form-control !min-h-10 !ps-9 !text-sm" :placeholder="t('workOrders.searchPlaceholder')" :aria-label="t('workOrders.searchPlaceholder')" />
        </label>
        <div class="ms-auto inline-flex rounded-xl border border-slate-200 bg-white p-1" role="tablist" :aria-label="t('woViews.viewsLabel')">
          <button
            v-for="item in views"
            :key="item.key"
            type="button"
            role="tab"
            :aria-selected="view === item.key"
            :data-view="item.key"
            class="inline-flex items-center gap-1.5 rounded-lg px-2.5 py-1.5 text-xs font-bold transition"
            :class="view === item.key ? 'bg-brand text-white shadow-sm' : 'text-slate-600 hover:bg-slate-100'"
            @click="setView(item.key)"
          ><component :is="item.icon" :size="14" /><span class="hidden sm:inline">{{ item.label }}</span></button>
        </div>
        <button type="button" class="chip disabled:opacity-50" :disabled="!filteredRows.length" @click="exportCsv"><Download :size="14" />{{ t('workOrders.exportCsv') }}<b>{{ filteredRows.length }}</b></button>
      </div>


      <!-- filter toolbar -->
      <div class="surface-card mb-5 overflow-hidden">
        <button class="flex w-full items-center justify-between gap-3 p-4 text-sm font-bold text-brand-navy" @click="showFilters = !showFilters">
          <span class="flex items-center gap-2"><SlidersHorizontal :size="16" class="text-brand" />{{ t('workOrders.filters') }}<span v-if="activeFilterCount" class="grid h-5 w-5 place-items-center rounded-full bg-accent text-[10px] font-extrabold text-white">{{ activeFilterCount }}</span></span>
          <span class="text-xs font-semibold text-slate-400">{{ showFilters ? t('workOrders.hide') : t('workOrders.show') }}</span>
        </button>
        <div v-show="showFilters" class="grid gap-3 border-t border-slate-100 p-4 sm:grid-cols-2 xl:grid-cols-6">
          <label class="grid gap-1 text-sm font-semibold text-slate-700">
            {{ t('workOrders.department') }}
            <select v-model="departmentFilter" class="rounded-lg border border-slate-300 bg-white px-3 py-2 font-normal focus:border-brand focus:outline-none">
              <option value="">{{ t('workOrders.allDepartments') }}</option>
              <option v-for="value in departmentKeys" :key="value" :value="value">{{ departmentLabel(value, locale.locale) }}</option>
            </select>
          </label>
          <label class="grid gap-1 text-sm font-semibold text-slate-700">
            {{ t('workOrders.status') }}
            <select v-model="statusFilter" class="rounded-lg border border-slate-300 bg-white px-3 py-2 font-normal focus:border-brand focus:outline-none">
              <option value="">{{ t('workOrders.allStatuses') }}</option>
              <option v-for="status in workOrderStatuses" :key="status.value" :value="status.value">{{ statusLabel(status.value, locale.locale) }}</option>
            </select>
          </label>
          <label class="grid gap-1 text-sm font-semibold text-slate-700">
            {{ t('workOrders.priority') }}
            <select v-model="priorityFilter" class="rounded-lg border border-slate-300 bg-white px-3 py-2 font-normal focus:border-brand focus:outline-none">
              <option value="">{{ t('workOrders.allPriorities') }}</option>
              <option v-for="priority in workOrderPriorities" :key="priority.value" :value="priority.value">{{ priorityInfo(priority.value, locale.locale).label }}</option>
            </select>
          </label>
          <label class="grid gap-1 text-sm font-semibold text-slate-700">
            {{ t('workOrders.type') }}
            <select v-model="typeFilter" class="rounded-lg border border-slate-300 bg-white px-3 py-2 font-normal focus:border-brand focus:outline-none">
              <option value="">{{ t('workOrders.allTypes') }}</option>
              <option v-for="type in workOrderTypes" :key="type.value" :value="type.value">{{ typeLabel(type.value, locale.locale) }}</option>
            </select>
          </label>
          <label class="grid gap-1 text-sm font-semibold text-slate-700">
            {{ t('workOrders.breakdownTypeLabel') }}
            <select v-model="specialtyFilter" data-testid="filter-specialty" class="rounded-lg border border-slate-300 bg-white px-3 py-2 font-normal focus:border-brand focus:outline-none">
              <option value="">{{ t('workOrders.allSpecialties') }}</option>
              <option value="mechanical">{{ t('workOrders.breakdownTypes.mechanical') }}</option>
              <option value="electrical">{{ t('workOrders.breakdownTypes.electrical') }}</option>
              <option value="mechanical_electrical">{{ t('workOrders.breakdownTypes.mechanical_electrical') }}</option>
            </select>
          </label>
          <label class="grid gap-1 text-sm font-semibold text-slate-700">
            {{ t('workOrders.technician') }}
            <select v-model="technicianFilter" class="rounded-lg border border-slate-300 bg-white px-3 py-2 font-normal focus:border-brand focus:outline-none">
              <option value="">{{ t('workOrders.allTechnicians') }}</option>
              <option v-for="technician in technicianOptions" :key="technician.id" :value="technician.id">{{ technician.name }}</option>
            </select>
          </label>
          <button v-if="activeFilterCount" class="inline-flex items-center gap-1.5 self-end text-xs font-bold text-accent-dark hover:underline sm:col-span-2 xl:col-span-5" @click="clearFilters"><X :size="13" />{{ t('workOrders.clear') }}</button>
        </div>
      </div>

      <p v-if="error" class="mb-4 rounded-lg bg-amber-50 p-3 text-sm text-amber-800" role="status">{{ t('workOrders.refreshError') }} {{ error }}</p>

      <p v-if="notice" class="mb-4 rounded-lg bg-sky-50 p-3 text-sm text-sky-800" role="status">{{ notice }}</p>

      <div v-if="!scopedRows.length" class="rounded-xl border border-dashed bg-white p-8 text-center text-slate-500">
        {{ t('workOrders.empty') }}
      </div>
      <div v-else-if="!filteredRows.length" class="rounded-xl border border-dashed bg-white p-8 text-center">
        <p class="text-slate-600">{{ t('workOrders.noMatch') }}</p>
        <button class="mt-3 rounded-lg px-3 py-2 text-sm font-semibold text-brand-dark hover:bg-brand-50" @click="clearFilters">{{ t('workOrders.clear') }}</button>
      </div>
      <WoBoard v-else-if="view === 'board'" :rows="boardRows" :targets-for="targetsFor" @open="openWorkOrder" @move="onMove" />
      <WoCalendar v-else-if="view === 'calendar'" :rows="boardRows" :targets-for="targetsFor" @open="openWorkOrder" @move="onMove" />
      <div v-else-if="view === 'list'" class="grid gap-2 sm:grid-cols-2 xl:grid-cols-3">
        <WoCard v-for="wo in boardRows" :key="wo.id" :wo="wo" :targets="targetsFor(wo)" @open="openWorkOrder" @move="onMove" />
      </div>
      <div v-else class="table-scroll overflow-x-auto rounded-xl border bg-white shadow-sm">
        <table class="w-full min-w-[960px] text-start text-sm">
          <thead class="bg-slate-50 text-slate-600">
            <tr>
              <th class="p-3 font-semibold">{{ t('workOrders.id') }}</th>
              <th class="p-3 font-semibold">{{ t('workOrders.heading') }}</th>
              <th class="p-3 font-semibold">{{ t('workOrders.machine') }}</th>
              <th class="p-3 font-semibold">{{ t('workOrders.department') }}</th>
              <th class="p-3 font-semibold">{{ t('workOrders.assignee') }}</th>
              <th class="p-3 font-semibold">{{ t('workOrders.type') }}</th>
              <th class="p-3 font-semibold">{{ t('workOrders.status') }}</th>
              <th class="p-3 font-semibold">{{ t('workOrders.priority') }}</th>
              <th class="p-3 font-semibold">{{ t('workOrders.created') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="(row, ri) in filteredRows"
              :key="row.id"
              class="group cursor-pointer border-t border-s-2 border-s-transparent transition duration-150 hover:border-s-accent hover:bg-brand-50/50 focus:bg-brand-50/50 focus:outline-none"
              :style="{ '--rise-delay': `${Math.min(ri, 14) * 28}ms` }"
              tabindex="0"
              :aria-label="`${t('workOrders.openAria')} ${row.code}: ${row.title}`"
              @click="openWorkOrder(row.id)"
              @keydown.enter="openWorkOrder(row.id)"
            >
              <td class="p-3"><span class="code-plate">{{ row.code }}</span></td>
              <td class="max-w-64 p-3 font-semibold text-slate-800">
                <div class="flex items-center gap-2">
                  <span class="min-w-0 truncate">{{ row.title }}</span>
                  <span
                    v-if="(engagement[row.id]?.photo_count ?? 0) > 0"
                    class="inline-flex shrink-0 items-center gap-0.5 rounded-full bg-sky-50 px-1.5 py-0.5 text-[11px] font-semibold text-sky-700"
                    :title="t('workOrders.photos')"
                  >
                    <Camera :size="12" />{{ engagement[row.id]?.photo_count }}
                  </span>
                  <span
                    v-if="(engagement[row.id]?.comment_count ?? 0) > 0"
                    class="inline-flex shrink-0 items-center gap-0.5 rounded-full bg-indigo-50 px-1.5 py-0.5 text-[11px] font-semibold text-indigo-700"
                    :title="t('workOrders.comments')"
                  >
                    <MessageSquare :size="12" />{{ engagement[row.id]?.comment_count }}
                  </span>
                </div>
              </td>
              <td class="p-3">{{ machineOf(row)?.code ?? shortId(row.machine_id) }}</td>
              <td class="p-3">{{ departmentLabel(machineOf(row)?.department, locale.locale) }} <span v-if="deptScope.isOtherDept(machineOf(row)?.department)" class="ms-1 rounded-full bg-amber-100 px-2 py-0.5 text-[10px] font-bold text-amber-800">{{ t('deptScope.otherDeptBadge') }}</span></td>
              <td class="p-3">{{ technicianName(row.assigned_to_technician_id) }}</td>
              <td class="p-3">{{ typeLabel(row.type, locale.locale) }}</td>
              <td class="p-3">
                <div class="flex flex-wrap items-center gap-1.5">
                  <span class="rounded-full px-2.5 py-1 text-xs font-semibold" :class="statusClass(row.status)">{{ (row.status === 'pendingParts' && holdLabel(row.hold_reason, locale.locale)) || statusLabel(row.status, locale.locale) }}</span>
                  <span v-if="runsInPart(row)" class="ms-1 rounded-full bg-cyan-700 px-2.5 py-1 text-xs font-bold text-white">{{ partialLabel(runsInPart(row)!, locale.locale) }}</span>
                  <span
                    v-if="row.acknowledged_at"
                    class="inline-flex items-center gap-1 rounded-full bg-emerald-50 px-2 py-0.5 text-[11px] font-semibold text-emerald-700"
                    :title="formatDateTime(row.acknowledged_at, locale.locale)"
                  >
                    <Check :size="12" :stroke-width="3" /> {{ locale.locale === 'ar' ? 'استُلم' : 'Seen' }}
                    {{ new Date(row.acknowledged_at).toLocaleTimeString(locale.locale === 'ar' ? 'ar-EG' : 'en-GB', { hour: '2-digit', minute: '2-digit', hour12: false }) }}
                  </span>
                </div>
              </td>
              <td class="p-3"><span class="inline-flex items-center gap-1 rounded-full px-2.5 py-1 text-xs font-semibold" :class="priorityInfo(row.priority, locale.locale).className"><i v-if="row.priority === 'critical'" class="h-1.5 w-1.5 rounded-full bg-current"></i>{{ priorityInfo(row.priority, locale.locale).label }}</span></td>
              <td class="p-3 text-slate-600" :title="formatDateTime(row.created_at, locale.locale)">{{ relativeTime(row.created_at, locale.locale) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <p v-if="truncated" class="mt-3 rounded-lg bg-amber-50 p-2.5 text-xs text-amber-800">{{ t('workOrders.truncated').replace('{n}', String(ROW_LIMIT)) }}</p>
      <p v-if="rows.length" class="mt-3 text-xs text-slate-500">{{ t('workOrders.count') }} {{ filteredRows.length }} {{ t('workOrders.of') }} {{ rows.length }} {{ t('workOrders.orders') }}</p>
    </template>

    <div v-if="pending" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="pending = null">
      <section role="dialog" aria-modal="true" aria-labelledby="board-action-title" class="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl">
        <h2 id="board-action-title" class="mb-1 text-lg font-bold">
          {{ pending.action === 'assign' ? t('workOrders.assignTitle') : pending.action === 'close' ? t('workOrders.closeTitle') : t('workOrders.rejectTitle') }}
        </h2>
        <p class="mb-4 text-sm text-slate-500" dir="auto">{{ pending.row.code }} · {{ pending.row.title }}</p>
        <label v-if="pending.action === 'assign'" class="block text-sm font-medium">
          {{ t('workOrders.technician') }}
          <select v-model="selectedTechnician" class="mt-2 block w-full rounded-lg border-slate-300">
            <option value="" disabled>—</option>
            <option v-for="tech in technicians" :key="tech.id" :value="tech.id">{{ tech.full_name }}<template v-if="tech.specialty"> · {{ tech.specialty }}</template></option>
          </select>
        </label>
        <p v-else-if="pending.action === 'close'" class="text-sm text-slate-700">{{ t('woViews.closeConfirm') }}</p>
        <textarea v-else v-model="rejectReason" rows="4" maxlength="2000" class="block w-full rounded-lg border-slate-300" :placeholder="t('workOrders.rejectPlaceholder')" />
        <p v-if="actionError" class="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ actionError }}</p>
        <div class="mt-6 flex justify-end gap-2">
          <button class="rounded-lg border px-4 py-2 text-sm" @click="pending = null">{{ t('workOrders.cancel') }}</button>
          <button
            :disabled="actionLoading || (pending.action === 'assign' && !selectedTechnician) || (pending.action === 'reject' && !rejectReason.trim())"
            class="rounded-lg px-4 py-2 text-sm font-semibold text-white disabled:opacity-50"
            :class="pending.action === 'reject' ? 'bg-red-700' : pending.action === 'close' ? 'bg-emerald-700' : 'bg-brand'"
            @click="confirmPending"
          >{{ pending.action === 'assign' ? t('workOrders.confirmAssign') : pending.action === 'close' ? t('workOrders.approveAndClose') : t('workOrders.confirmReject') }}</button>
        </div>
      </section>
    </div>
  </section>
</template>
