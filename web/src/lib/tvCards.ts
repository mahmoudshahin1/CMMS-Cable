// Rules for the maintenance-hall TV screen (/tv). Pure and unit-tested.
import { cairoDateKey, isOverdue } from './woBoard'

/** Finished jobs stay on the screen this long. */
export const TV_WINDOW_HOURS = 12
export const TV_MAX_CARDS = 8
/** Production-line rows, in plant flow order. */
export const TV_DEPARTMENT_ORDER = ['drawing', 'stranding', 'ccv', 'extrusion', 'screening', 'assembly', 'tapeArmour'] as const

export type TvColor = 'red' | 'grey' | 'green' | 'black'

export type TvWorkOrder = {
  id: string
  title: string
  type: string
  status: string
  department: string
  machineCode: string
  created_at: string
  completed_at: string | null
  due_at: string | null
  /** Preventive WO has at least one out-of-limit / failed checklist reading. */
  hasPmException: boolean
}

const ACTIVE = ['open', 'assigned', 'inProgress', 'pendingParts']
const FINISHED = ['completed', 'verified', 'verifiedClosed']

/**
 * - red   = active breakdown/corrective (shown however old: it is the current state)
 * - grey  = job finished in the last 12 h (non-PM, or PM with exceptions)
 * - green = PM finished in the last 12 h with no exceptions
 * - black = PM past its due date and still open
 * - null  = not shown
 */
export function tvCardColor(wo: TvWorkOrder, now: Date): TvColor | null {
  const isPm = wo.type === 'preventive'
  if (!isPm && ACTIVE.includes(wo.status) && (wo.type === 'breakdown' || wo.type === 'corrective')) return 'red'
  if (isPm && isOverdue(wo, now)) return 'black'
  if (FINISHED.includes(wo.status) && wo.completed_at) {
    const age = now.getTime() - new Date(wo.completed_at).getTime()
    if (age >= 0 && age <= TV_WINDOW_HOURS * 3_600_000) return isPm && !wo.hasPmException ? 'green' : 'grey'
  }
  return null
}

/** The moment a card is sorted by (newest first). */
function cardTime(wo: TvWorkOrder, color: TvColor): number {
  if (color === 'black') return new Date(wo.due_at as string).getTime()
  if (color === 'red') return new Date(wo.created_at).getTime()
  return new Date(wo.completed_at as string).getTime()
}

export type TvCard = { wo: TvWorkOrder; color: TvColor; at: number }
export type TvRow = { department: string; openCount: number; breakdownsToday: number; cards: TvCard[]; hiddenCount: number }

export function buildTvRows(wos: readonly TvWorkOrder[], now: Date, departments?: readonly string[]): TvRow[] {
  const today = cairoDateKey(now)
  const order: readonly string[] = TV_DEPARTMENT_ORDER
  const known = departments ? [...order.filter((d) => departments.includes(d)), ...departments.filter((d) => !order.includes(d)).sort()] : order
  // The lines of the first plant in flow order, then every other department that has something to show.
  const others = [...new Set(wos.map((wo) => wo.department))].filter((d) => d && !known.includes(d)).sort()
  return [...known, ...others].map((department) => {
    const inDept = wos.filter((wo) => wo.department === department)
    const cards = inDept
      .map((wo) => { const color = tvCardColor(wo, now); return color ? { wo, color, at: cardTime(wo, color) } : null })
      .filter((card): card is TvCard => card !== null)
      .sort((a, b) => b.at - a.at)
    return {
      department,
      openCount: inDept.filter((wo) => ACTIVE.includes(wo.status)).length,
      breakdownsToday: inDept.filter((wo) => wo.type === 'breakdown' && cairoDateKey(new Date(wo.created_at)) === today).length,
      cards: cards.slice(0, TV_MAX_CARDS),
      hiddenCount: Math.max(0, cards.length - TV_MAX_CARDS),
    }
  })
}
