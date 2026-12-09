<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import { CalendarDays, Camera, CircleCheck, ClipboardList, Columns3, Download, Flame, LayoutList, Layers, MessageSquare, Plus, Search, SlidersHorizontal, Table2, X } from 'lucide-vue-next'
import StatTile from '../components/StatTile.vue'
import WoCard, { type BoardWorkOrder } from '../components/wo/WoCard.vue'
import WoBoard from '../components/wo/WoBoard.vue'
import WoCalendar from '../components/wo/WoCalendar.vue'
import { useAuthStore } from '../stores/auth'
import { useDeptScopeStore } from '../stores/deptScope'
import { WORK_ORDER_ASSIGN_ROLES, WORK_ORDER_CLOSE_ROLES } from '../lib/roles'
import { allowedTargets, boardDropAction, loadWoView, saveWoView, type BoardStatus, type WoView } from '../lib/woBoard'
import { supabase } from '../api/supabase'
import {
  FAILURE_CATEGORIES,
  assignWorkOrder,
  closeWorkOrder,
  createWorkOrder,
  fetchTechnicians,
  rejectCompletion,
  type Technician,
  departmentLabel,
  departmentLabels,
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
} from '../lib/workOrders'
import { useLocaleStore } from '../stores/locale'
import { createLiveRefresh } from '../lib/liveRefresh'

type Machine = { code: string; name: string; department: string }
type WorkOrder = {
  id: string
  title: string
  description: string | null
  machine_id: string
  type: string
  status: string
  priority: string
  reported_by: string | null
  assigned_to_technician_id: string | null
  started_at: string | null
  due_at: string | null
  version: number
  created_at: string
  updated_at: string
  machine: Machine | Machine[] | null
}

// Cap the payload so the page stays fast as the table grows over the years.
const ROW_LIMIT = 500
const router = useRouter()
const auth = useAuthStore()
const deptScope = useDeptScopeStore()
const locale = useLocaleStore()
const t = locale.t
const rows = ref<WorkOrder[]>([])
const people = ref<Record<string, string>>({})
const engagement = ref<Record<string, { photo_count: number; comment_count: number }>>({})
const error = ref('')
const loading = ref(true)
const refreshing = ref(false)
const departmentFilter = ref('')
const statusFilter = ref('')
const priorityFilter = ref('')
const typeFilter = ref('')
const technicianFilter = ref('')
const showFilters = ref(false)
const departmentKeys = Object.keys(departmentLabels)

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
  status: row.status,
  priority: row.priority,
  due_at: row.due_at,
  machineCode: machineOf(row)?.code ?? shortId(row.machine_id),
  assigneeName: row.assigned_to_technician_id ? technicianName(row.assigned_to_technician_id) : null,
  photos: engagement.value[row.id]?.photo_count ?? 0,
  comments: engagement.value[row.id]?.comment_count ?? 0,
})))

function boardContext(woId: string) {
  const row = rows.value.find((r) => r.id === woId)
  const dept = row ? machineOf(row)?.department : undefined
  if (!deptScope.canActOnDept(dept)) {
    return { canAssign: false, isSupervisor: false, isAssignee: false }
  }
  const role = auth.role.toUpperCase()
  return {
    canAssign: (WORK_ORDER_ASSIGN_ROLES as readonly string[]).includes(role),
    isSupervisor: (WORK_ORDER_CLOSE_ROLES as readonly string[]).includes(role),
    isAssignee: Boolean(auth.user?.id && row?.assigned_to_technician_id === auth.user.id),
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
    try { technicians.value = await fetchTechnicians() } catch (cause) { actionError.value = cause instanceof Error ? cause.message : t('workOrders.loadTechsError') }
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
    const message = cause instanceof Error ? cause.message : ''
    if (/version mismatch|conflict|40001/i.test(message)) { pending.value = null; notice.value = t('workOrders.conflict'); await refresh() }
    else actionError.value = message || t(current.action === 'assign' ? 'workOrders.assignError' : current.action === 'close' ? 'workOrders.closeError' : 'workOrders.rejectError')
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

const activeFilterCount = computed(() => [departmentFilter.value, statusFilter.value, priorityFilter.value, typeFilter.value, technicianFilter.value].filter(Boolean).length)

const filteredRows = computed(() => scopedRows.value.filter((row) => {
  const machine = machineOf(row)
  return (!departmentFilter.value || machine?.department === departmentFilter.value)
    && (!statusFilter.value || row.status === statusFilter.value)
    && (!priorityFilter.value || row.priority === priorityFilter.value)
    && (!typeFilter.value || row.type === typeFilter.value)
    && (!technicianFilter.value || row.assigned_to_technician_id === technicianFilter.value)
    && matchesQuick(row) && matchesSearch(row)
}))

const truncated = computed(() => rows.value.length >= ROW_LIMIT)
type Quick = 'all' | 'open' | 'critical' | 'closedToday'
const quick = ref<Quick>('all')
const search = ref('')
const isOpen = (row: WorkOrder) => ['open', 'assigned', 'inProgress', 'pendingParts'].includes(row.status)
const isCriticalOpen = (row: WorkOrder) => row.priority === 'critical' && !['verified', 'verifiedClosed'].includes(row.status)
const isClosedToday = (row: WorkOrder, since: Date) => ['completed', 'verified', 'verifiedClosed'].includes(row.status) && new Date(row.updated_at) >= since
function startOfToday() { const day = new Date(); day.setHours(0, 0, 0, 0); return day }
const openCount = computed(() => scopedRows.value.filter(isOpen).length)
const criticalCount = computed(() => scopedRows.value.filter(isCriticalOpen).length)
const completedTodayCount = computed(() => { const since = startOfToday(); return scopedRows.value.filter((row) => isClosedToday(row, since)).length })
const tiles = computed(() => [
  { key: 'all', label: t('workOrders.tileAll'), value: scopedRows.value.length, tone: 'brand', icon: Layers },
  { key: 'open', label: t('workOrders.openOrders'), value: openCount.value, tone: 'amber', icon: ClipboardList },
  { key: 'critical', label: t('workOrders.criticalOpen'), value: criticalCount.value, tone: 'red', icon: Flame },
  { key: 'closedToday', label: t('workOrders.closedToday'), value: completedTodayCount.value, tone: 'emerald', icon: CircleCheck },
] as const)
function matchesQuick(row: WorkOrder) {
  if (quick.value === 'open') return isOpen(row)
  if (quick.value === 'critical') return isCriticalOpen(row)
  if (quick.value === 'closedToday') return isClosedToday(row, startOfToday())
  return true
}
function matchesSearch(row: WorkOrder) {
  const query = search.value.trim().toLowerCase()
  if (!query) return true
  const machine = machineOf(row)
  return [row.title, row.id, machine?.code, machine?.name].some((value) => value?.toLowerCase().includes(query))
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
  const ids = [...new Set(workOrders.map((row) => row.assigned_to_technician_id).filter((id): id is string => Boolean(id)))]
  if (!ids.length) {
    people.value = {}
    return
  }

  const { data } = await supabase.from('user_profiles').select('id, full_name').in('id', ids)
  people.value = Object.fromEntries((data ?? []).map((profile) => [profile.id, profile.full_name]))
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
      .select('id, title, description, machine_id, type, status, priority, reported_by, assigned_to_technician_id, started_at, due_at, version, created_at, updated_at, machine:machines!work_orders_machine_id_fkey(code, name, department)')
      .order('created_at', { ascending: false })
      .limit(ROW_LIMIT)

    if (queryError) throw queryError
    const workOrders = (data ?? []) as unknown as WorkOrder[]
    rows.value = workOrders
    error.value = ''
    await Promise.all([loadProfiles(workOrders), loadEngagement(workOrders)])
  } catch (cause) {
    error.value = cause instanceof Error ? cause.message : t('workOrders.loadListError')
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
  const body = filteredRows.value.map((row) => {
    const machine = machineOf(row)
    return [shortId(row.id), row.title, machine?.code ?? shortId(row.machine_id), departmentLabel(machine?.department, locale.locale), technicianName(row.assigned_to_technician_id), typeLabel(row.type, locale.locale), statusLabel(row.status, locale.locale), priorityInfo(row.priority, locale.locale).label, formatDateTime(row.created_at, locale.locale)]
  })
  const text = '\uFEFF' + [head, ...body].map((line) => line.map((cell) => csvCell(String(cell))).join(',')).join('\r\n')
  const url = URL.createObjectURL(new Blob([text], { type: 'text/csv;charset=utf-8' }))
  const link = document.createElement('a')
  link.href = url
  link.download = `work-orders-${new Date().toISOString().slice(0, 10)}.csv`
  link.click()
  URL.revokeObjectURL(url)
}

const showCreateModal = ref(false)
const createTitle = ref('')
const createDescription = ref('')
const createMachineId = ref('')
const createType = ref('breakdown')
const createPriority = ref('high')
const createCategories = ref<string[]>([])
const createError = ref('')
const createSubmitting = ref(false)
const allMachines = ref<{ id: string; code: string; name: string; department: string }[]>([])

const canCreateWorkOrder = computed(() =>
  ['OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER', 'PLANT_MANAGER', 'ADMIN'].includes(
    auth.role.toUpperCase(),
  ),
)

const creatableMachines = computed(() =>
  allMachines.value.filter((m) => deptScope.canActOnDept(m.department)),
)

async function openCreateModal() {
  createError.value = ''
  createTitle.value = ''
  createDescription.value = ''
  createType.value = 'breakdown'
  createPriority.value = 'high'
  createCategories.value = []
  if (!allMachines.value.length && supabase) {
    const { data } = await supabase.from('machines').select('id, code, name, department').order('code')
    allMachines.value = (data ?? []) as { id: string; code: string; name: string; department: string }[]
  }
  createMachineId.value = creatableMachines.value[0]?.id ?? ''
  showCreateModal.value = true
}

function toggleCreateCategory(cat: string) {
  createCategories.value = createCategories.value.includes(cat)
    ? createCategories.value.filter((c) => c !== cat)
    : [...createCategories.value, cat]
}

async function submitCreateWorkOrder() {
  createError.value = ''
  if (!createMachineId.value) { createError.value = t('workOrders.machineRequired'); return }
  if (!createTitle.value.trim()) { createError.value = t('workOrders.titleRequired'); return }
  if (createType.value === 'breakdown' && deptScope.isScoped && !createCategories.value.length) {
    createError.value = t('workOrders.categoriesRequired')
    return
  }
  createSubmitting.value = true
  try {
    const newId = await createWorkOrder({
      title: createTitle.value,
      description: createDescription.value,
      machineId: createMachineId.value,
      type: createType.value,
      priority: createPriority.value,
      failureCategories: createType.value === 'breakdown' ? createCategories.value : [],
    })
    showCreateModal.value = false
    await refresh()
    await router.push(`/work-orders/${newId}`)
  } catch (e) {
    createError.value = e instanceof Error ? e.message : String(e)
  } finally {
    createSubmitting.value = false
  }
}

function clearFilters() {
  quick.value = 'all'
  search.value = ''
  departmentFilter.value = ''
  statusFilter.value = ''
  priorityFilter.value = ''
  typeFilter.value = ''
  technicianFilter.value = ''
}

onMounted(() => {
  void refresh()
  if (supabase) {
    channel = supabase
      .channel('web-work-orders')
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
    <div class="mb-5 flex flex-wrap items-end justify-between gap-3">
      <div>
        <h1 class="mb-1 text-2xl font-bold text-brand-navy">{{ t('workOrders.title') }}</h1>
        <p class="text-sm text-slate-500">{{ t('workOrders.subtitle') }}</p>
      </div>
      <div class="flex items-center gap-3">
        <p v-if="refreshing" class="flex items-center gap-1.5 text-xs text-slate-500" role="status"><i class="h-1.5 w-1.5 animate-pulse rounded-full bg-brand"></i>{{ t('workOrders.refresh') }}</p>
        <button
          v-if="canCreateWorkOrder"
          type="button"
          data-testid="wo-create-btn"
          class="inline-flex items-center gap-1.5 rounded-xl bg-brand px-4 py-2 text-xs font-extrabold text-white shadow-sm hover:bg-brand-dark"
          @click="openCreateModal"
        >
          <Plus :size="15" />
          {{ t('workOrders.createBtn') }}
        </button>
      </div>
    </div>

    <p v-if="loading" class="rounded-xl border bg-white p-6 text-slate-500" role="status">{{ t('workOrders.loading') }}</p>
    <p v-else-if="error && !rows.length" class="rounded-lg bg-accent-50 p-4 text-accent-dark" role="alert">{{ error }}</p>
    <template v-else>
      <!-- summary tiles double as quick filters -->
      <div class="mb-5 grid grid-cols-2 gap-3 lg:grid-cols-4">
        <StatTile v-for="(tile, i) in tiles" :key="tile.key" interactive :active="quick === tile.key" :label="tile.label" :value="tile.value" :tone="tile.tone" :icon="tile.icon" :style="{ '--d': `${i * 60}ms` }" @select="quick = quick === tile.key ? 'all' : tile.key" />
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
        <div v-show="showFilters" class="grid gap-3 border-t border-slate-100 p-4 sm:grid-cols-2 xl:grid-cols-5">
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
              :aria-label="`${t('workOrders.openAria')} ${shortId(row.id)}: ${row.title}`"
              @click="openWorkOrder(row.id)"
              @keydown.enter="openWorkOrder(row.id)"
            >
              <td class="p-3 font-mono text-xs text-brand-dark">#{{ shortId(row.id) }}</td>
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
              <td class="p-3"><span class="rounded-full px-2.5 py-1 text-xs font-semibold" :class="statusClass(row.status)">{{ statusLabel(row.status, locale.locale) }}</span></td>
              <td class="p-3"><span class="inline-flex items-center gap-1 rounded-full px-2.5 py-1 text-xs font-semibold" :class="priorityInfo(row.priority, locale.locale).className"><i v-if="row.priority === 'critical'" class="h-1.5 w-1.5 animate-pulse rounded-full bg-current"></i>{{ priorityInfo(row.priority, locale.locale).label }}</span></td>
              <td class="p-3 text-slate-600" :title="formatDateTime(row.created_at, locale.locale)">{{ relativeTime(row.created_at, locale.locale) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <p v-if="truncated" class="mt-3 rounded-lg bg-amber-50 p-2.5 text-xs text-amber-800">{{ t('workOrders.truncated').replace('{n}', String(ROW_LIMIT)) }}</p>
      <p v-if="rows.length" class="mt-3 text-xs text-slate-500">{{ t('workOrders.count') }} {{ filteredRows.length }} {{ t('workOrders.of') }} {{ rows.length }} {{ t('workOrders.orders') }}</p>
    </template>

    <div v-if="pending" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="pending = null">
      <section role="dialog" aria-modal="true" aria-labelledby="board-action-title" class="enter w-full max-w-md rounded-2xl bg-white p-6 shadow-xl">
        <h2 id="board-action-title" class="mb-1 text-lg font-bold">
          {{ pending.action === 'assign' ? t('workOrders.assignTitle') : pending.action === 'close' ? t('workOrders.closeTitle') : t('workOrders.rejectTitle') }}
        </h2>
        <p class="mb-4 text-sm text-slate-500" dir="auto">#{{ shortId(pending.row.id) }} · {{ pending.row.title }}</p>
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

    <div v-if="showCreateModal" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="showCreateModal = false">
      <form role="dialog" aria-modal="true" class="enter max-h-[90vh] w-full max-w-lg overflow-y-auto rounded-2xl bg-white p-6 shadow-xl" @submit.prevent="submitCreateWorkOrder">
        <h2 class="mb-4 text-lg font-bold text-brand-navy">{{ t('workOrders.createTitle') }}</h2>
        <div class="grid gap-3">
          <label class="grid gap-1 text-sm font-semibold text-slate-700">
            {{ t('workOrders.machine') }}
            <select v-model="createMachineId" required class="rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm font-normal">
              <option v-for="m in creatableMachines" :key="m.id" :value="m.id">{{ m.code }} — {{ m.name }} ({{ departmentLabel(m.department, locale.locale) }})</option>
            </select>
          </label>
          <div class="grid grid-cols-2 gap-3">
            <label class="grid gap-1 text-sm font-semibold text-slate-700">
              {{ t('workOrders.type') }}
              <select v-model="createType" class="rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm font-normal">
                <option v-for="tp in workOrderTypes" :key="tp.value" :value="tp.value">{{ typeLabel(tp.value, locale.locale) }}</option>
              </select>
            </label>
            <label class="grid gap-1 text-sm font-semibold text-slate-700">
              {{ t('workOrders.priority') }}
              <select v-model="createPriority" class="rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm font-normal">
                <option v-for="pr in workOrderPriorities" :key="pr.value" :value="pr.value">{{ priorityInfo(pr.value, locale.locale).label }}</option>
              </select>
            </label>
          </div>
          <div v-if="createType === 'breakdown'" class="grid gap-1.5 text-sm font-semibold text-slate-700">
            <span>{{ t('workOrders.failureCategories') }} <span v-if="deptScope.isScoped" class="text-red-600">*</span></span>
            <div class="flex flex-wrap gap-2">
              <button
                v-for="cat in FAILURE_CATEGORIES"
                :key="cat"
                type="button"
                class="rounded-full border px-3 py-1 text-xs font-bold transition"
                :class="createCategories.includes(cat) ? 'border-brand bg-brand text-white' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-50'"
                @click="toggleCreateCategory(cat)"
              >
                {{ t(`workOrders.categories.${cat}`) }}
              </button>
            </div>
          </div>
          <label class="grid gap-1 text-sm font-semibold text-slate-700">
            {{ t('workOrders.heading') }}
            <input v-model="createTitle" required maxlength="160" class="rounded-lg border border-slate-300 px-3 py-2 text-sm font-normal" :placeholder="t('workOrders.titlePlaceholder')" />
          </label>
          <label class="grid gap-1 text-sm font-semibold text-slate-700">
            {{ t('workOrders.descriptionLabel') }}
            <textarea v-model="createDescription" rows="3" maxlength="2000" class="rounded-lg border border-slate-300 px-3 py-2 text-sm font-normal" :placeholder="t('workOrders.descriptionPlaceholder')" />
          </label>
        </div>
        <p v-if="createError" class="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ createError }}</p>
        <div class="mt-5 flex justify-end gap-2">
          <button type="button" class="rounded-lg border px-4 py-2 text-sm" @click="showCreateModal = false">{{ t('workOrders.cancel') }}</button>
          <button type="submit" :disabled="createSubmitting" class="rounded-lg bg-brand px-4 py-2 text-sm font-semibold text-white disabled:opacity-50">
            {{ createSubmitting ? t('workOrders.creating') : t('workOrders.submitCreate') }}
          </button>
        </div>
      </form>
    </div>
  </section>
</template>
