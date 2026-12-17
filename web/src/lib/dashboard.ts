import type { Locale } from '../stores/locale'
import { computePresetRange } from './breakdownReport'

/** One bar of the downtime Pareto chart. */
export interface ParetoRow {
  label: string
  minutes: number
  events: number
}

export interface DashboardKpis {
  open_count: number
  overdue_count: number
  pm_this_week: number
  completed_this_month: number
  assets_in_downtime: number
}

export interface MachineReliabilityRow {
  machine_id: string
  code: string
  name: string
  department: string
  failures: number
  downtime_minutes: number
  mtbf_hours: number | null
  mttr_minutes: number | null
}

export interface DepartmentReliabilityRow {
  department: string
  machine_count: number
  failures: number
  downtime_minutes: number
  mtbf_hours: number | null
  mttr_minutes: number | null
}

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
  title: string
  status: string
  priority: string | null
  due_at: string | null
  created_at: string
  type?: string | null
  machine: { code: string; name: string; department: string } | null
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

// Global Constraints machine status sets:
// Running: running, idle
// Maintenance strip bucket: underRepair, preventiveMaintenance
// Stopped/Down: downtimeMaintenance, downtimeProcess, down, offline
const RUNNING_STATUSES = new Set(['running', 'idle'])
const MAINTENANCE_STATUSES = new Set(['underRepair', 'preventiveMaintenance'])

export function statusBuckets(machines: readonly { status: string }[]): {
  running: number
  maintenance: number
  stopped: number
  total: number
} {
  let running = 0
  let maintenance = 0
  let stopped = 0
  for (const m of machines) {
    if (RUNNING_STATUSES.has(m.status)) {
      running++
    } else if (MAINTENANCE_STATUSES.has(m.status)) {
      maintenance++
    } else {
      stopped++
    }
  }
  return { running, maintenance, stopped, total: machines.length }
}

export function formatMtbfHours(hours: number | null | undefined, locale: Locale): string {
  if (hours === null || hours === undefined || Number.isNaN(Number(hours))) return '—'
  const val = Number(hours).toFixed(1)
  return locale === 'ar' ? `${val} ساعة` : `${val} h`
}

export function formatMttrMinutes(minutes: number | null | undefined, locale: Locale): string {
  if (minutes === null || minutes === undefined || Number.isNaN(Number(minutes))) return '—'
  const val = Math.round(Number(minutes))
  return locale === 'ar' ? `${val} دقيقة` : `${val} min`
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
