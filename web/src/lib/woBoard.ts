// Board / Calendar logic for the work-orders page. Pure functions only, so the
// rules about which moves are allowed live in one tested place and both the
// drag-and-drop and the "Move to…" menu use them.

export const BOARD_COLUMNS = ['open', 'assigned', 'inProgress', 'pendingParts', 'completed', 'verified', 'verifiedClosed'] as const
export type BoardStatus = (typeof BOARD_COLUMNS)[number]

/** What the web UI does when a card lands in another column. */
export type BoardDropAction = 'assign' | 'close' | 'reject' | null

export type BoardContext = {
  /** Current user may assign technicians (WORK_ORDER_ASSIGN_ROLES). */
  canAssign: boolean
  /** Current user is a reviewing role (WORK_ORDER_CLOSE_ROLES). */
  isSupervisor: boolean
  /** Current user is the technician assigned to this WO (cannot review own work). */
  isAssignee: boolean
}

/**
 * Only the transitions the web is allowed to drive:
 *   open → assigned                      = assign (technician picker)
 *   completed | verified → verifiedClosed = approve & close
 *   completed | verified → inProgress     = reject back to the technician
 * Starting, completing and test-run confirmation happen on the mobile app.
 */
export function boardDropAction(from: string, to: string, ctx: BoardContext): BoardDropAction {
  if (from === to) return null
  if (from === 'open' && to === 'assigned') return ctx.canAssign ? 'assign' : null
  const reviewable = from === 'completed' || from === 'verified'
  if (reviewable && ctx.isSupervisor && !ctx.isAssignee) {
    if (to === 'verifiedClosed') return 'close'
    if (to === 'inProgress') return 'reject'
  }
  return null
}

/** Columns a card may be moved to, in board order (used by the "نقل إلى…" menu). */
export function allowedTargets(from: string, ctx: BoardContext): BoardStatus[] {
  return BOARD_COLUMNS.filter((to) => boardDropAction(from, to, ctx) !== null)
}

const cairoDay = new Intl.DateTimeFormat('en-CA', { timeZone: 'Africa/Cairo', year: 'numeric', month: '2-digit', day: '2-digit' })

/** YYYY-MM-DD of an instant in the Africa/Cairo calendar (handles Egypt DST). */
export function cairoDateKey(instant: Date): string {
  return cairoDay.format(instant)
}

export type CalendarCell<T> = { date: string; day: number; inMonth: boolean; items: T[] }

function pad(n: number) { return String(n).padStart(2, '0') }

/**
 * 6×7 month grid, weeks starting on Saturday (Egyptian work week), with each
 * work order placed on its due date in Cairo time. WOs without `due_at` are
 * left out. `month` is 1–12.
 */
export function calendarMonthGrid<T extends { due_at: string | null }>(year: number, month: number, wos: readonly T[]): CalendarCell<T>[] {
  const byDay = new Map<string, T[]>()
  for (const wo of wos) {
    if (!wo.due_at) continue
    const key = cairoDateKey(new Date(wo.due_at))
    const list = byDay.get(key)
    if (list) list.push(wo); else byDay.set(key, [wo])
  }

  // Calendar arithmetic on plain dates (UTC noon avoids any DST edge).
  const first = new Date(Date.UTC(year, month - 1, 1, 12))
  const leading = (first.getUTCDay() + 1) % 7 // Sat=0 … Fri=6
  const start = new Date(first.getTime() - leading * 86_400_000)

  const cells: CalendarCell<T>[] = []
  for (let i = 0; i < 42; i++) {
    const d = new Date(start.getTime() + i * 86_400_000)
    const date = `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`
    cells.push({ date, day: d.getUTCDate(), inMonth: d.getUTCMonth() === month - 1, items: byDay.get(date) ?? [] })
  }
  return cells
}

export type WoView = 'list' | 'table' | 'board' | 'calendar'
const VIEW_KEY = 'cmms-wo-view'
const VIEWS: readonly WoView[] = ['list', 'table', 'board', 'calendar']

export function loadWoView(): WoView {
  try {
    const saved = globalThis.localStorage?.getItem(VIEW_KEY)
    return VIEWS.includes(saved as WoView) ? (saved as WoView) : 'table'
  } catch { return 'table' }
}

export function saveWoView(view: WoView) {
  try { globalThis.localStorage?.setItem(VIEW_KEY, view) } catch { /* private mode: keep default */ }
}

/** Overdue = due date passed and the WO is still open (same rule as mobile). */
export function isOverdue(wo: { due_at: string | null; status: string }, now = new Date()): boolean {
  return Boolean(wo.due_at) && new Date(wo.due_at as string) < now && ['open', 'assigned', 'inProgress', 'pendingParts'].includes(wo.status)
}
