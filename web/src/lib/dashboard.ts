import { computePresetRange } from './breakdownReport'

export interface RepeatFailureRow {
  machine_id: string
  code: string
  name: string
  department: string
  failure_code: string
  failure_name_ar: string
  occurrences: number
  last_at: string
}

export interface OpenWorkOrderRow {
  id: string
  code: string
  title: string
  status: string
  priority: string | null
  due_at: string | null
  created_at: string
  type?: string | null
  breakdown_type?: string | null
  machine: { code: string; name: string; department: string } | null
}

/** Where a work order stands, in the words every page uses: new → being worked on → waiting to be closed → closed. */
export type WorkStage = 'new' | 'active' | 'waiting' | 'closed'
const STAGE_OF: Record<string, WorkStage> = {
  open: 'new',
  assigned: 'active',
  inProgress: 'active',
  pendingParts: 'active',
  completed: 'waiting',
  verified: 'waiting',
}
export const workStage = (status: string): WorkStage => STAGE_OF[status] ?? 'closed'

/** The machine groups shown on the dashboard and used as filters on the plant floor. */
export type MachineGroup = 'running' | 'partial' | 'idle' | 'down' | 'repair'
const GROUP_OF: Record<string, MachineGroup> = {
  running: 'running',
  partial: 'partial',
  downtimeProcess: 'down',
  downtimeMaintenance: 'down',
  down: 'down',
  underRepair: 'repair',
}
export const machineGroup = (status: string): MachineGroup => GROUP_OF[status] ?? 'idle'

export function countMachineGroups(machines: readonly { status: string }[]): Record<MachineGroup, number> {
  const counts = { running: 0, partial: 0, idle: 0, down: 0, repair: 0 }
  for (const m of machines) counts[machineGroup(m.status)] += 1
  return counts
}

const OPEN_STATUS_SET = new Set(['open', 'assigned', 'inProgress', 'pendingParts'])

const PRIORITY_RANK: Record<string, number> = {
  critical: 0,
  high: 1,
  medium: 2,
  low: 3,
}

const STATUS_RANK: Record<string, number> = {
  open: 0,
  assigned: 1,
  inProgress: 2,
  pendingParts: 3,
}

export function isOrderOverdue(wo: Pick<OpenWorkOrderRow, 'status' | 'due_at'>, nowMs = Date.now()): boolean {
  if (!OPEN_STATUS_SET.has(wo.status) || !wo.due_at) return false
  const dueMs = Date.parse(wo.due_at)
  if (Number.isNaN(dueMs)) return false
  return dueMs < nowMs
}

export function sortOpenWorkOrders<T extends OpenWorkOrderRow>(orders: readonly T[], nowMs = Date.now()): T[] {
  return [...orders].sort((a, b) => {
    const pA = PRIORITY_RANK[(a.priority ?? 'medium').toLowerCase()] ?? 2
    const pB = PRIORITY_RANK[(b.priority ?? 'medium').toLowerCase()] ?? 2
    if (pA !== pB) return pA - pB

    const ovA = isOrderOverdue(a, nowMs) ? 0 : 1
    const ovB = isOrderOverdue(b, nowMs) ? 0 : 1
    if (ovA !== ovB) return ovA - ovB

    const sA = STATUS_RANK[a.status] ?? 9
    const sB = STATUS_RANK[b.status] ?? 9
    if (sA !== sB) return sA - sB

    const dA = a.due_at ? Date.parse(a.due_at) : Number.POSITIVE_INFINITY
    const dB = b.due_at ? Date.parse(b.due_at) : Number.POSITIVE_INFINITY
    if (dA !== dB) return dA - dB

    return a.created_at.localeCompare(b.created_at)
  })
}

const PM_DONE_STATUSES = new Set(['completed', 'verified', 'verifiedClosed'])

/**
 * Counts open preventive work orders due within the current Saturday–Friday
 * Africa/Cairo week, matching `v_dashboard_kpis.pm_this_week`.
 */
export function countPmThisWeek(
  orders: readonly Pick<OpenWorkOrderRow, 'status' | 'due_at' | 'type'>[],
  now = new Date(),
): number {
  const { from, to } = computePresetRange('weekly', now)
  const fromMs = from.getTime()
  const toMs = to.getTime()
  let count = 0
  for (const order of orders) {
    if (order.type && order.type !== 'preventive') continue
    if (PM_DONE_STATUSES.has(order.status)) continue
    if (!order.due_at) continue
    const dueMs = Date.parse(order.due_at)
    if (!Number.isNaN(dueMs) && dueMs >= fromMs && dueMs < toMs) {
      count += 1
    }
  }
  return count
}
