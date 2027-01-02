import { supabase } from '../api/supabase'
import { fmtDuration, fmtNumber } from './machineReportStats'
import { cairoMidnightUtc, computePresetRange, dateInputsToRange } from './breakdownReport'
import { shiftAndDay, type Shift } from './shifts'
import { statusLabel } from './workOrders'

export type StopKind = 'mechanical' | 'electrical' | 'mechanical_electrical' | 'internal' | 'unspecified'

/** One breakdown or internal stop, with the hours it took inside the chosen period. */
export type StopEvent = {
  event_id: string
  work_order_id: string | null
  /** DT01-012; null for internal stops. */
  work_order_code: string | null
  machine_id: string
  code: string
  name: string
  department: string
  kind: StopKind
  title: string
  cause: string
  action_taken: string
  technician: string
  status: string
  started_at: string
  ended_at: string | null
  hours: number
  /** Set on internal stops known by shift and length only: their clock times are not real. */
  shift?: Shift | null
  shift_day?: string | null
  /** Who reported or logged it. */
  reporter?: string | null
  /** Who repaired it, and in the same order the hours of each; null where nobody recorded when he worked. */
  people?: string[]
  people_hours?: (number | null)[]
  helpers?: string[]
  repair_started_at?: string | null
  /** Hours of work on it inside the period: without the wait for a part or for somebody to take it. */
  repair_hours?: number | null
  /** When the fault was repaired for good; only on its last stop. Empty on one after which the machine ran in part, or the work came back. */
  repaired_at?: string | null
}

export const STOP_KINDS: readonly { key: StopKind; ar: string; en: string }[] = [
  { key: 'mechanical', ar: 'ميكانيكا', en: 'Mechanical' },
  { key: 'electrical', ar: 'كهرباء', en: 'Electrical' },
  { key: 'mechanical_electrical', ar: 'ميكانيكا وكهرباء', en: 'Mechanical + electrical' },
  { key: 'internal', ar: 'توقفات داخلية', en: 'Internal stops' },
  { key: 'unspecified', ar: 'النوع مش متحدد', en: 'Type not set' },
]
/** Whom the database shows internal stops: engineers and managers all of them, production its own departments'.
 *  For anybody else a zero would be untrue, so the pages leave them out. */
export const seesInternalStops = (role: string, ownDepartment = true) => ['ADMIN', 'PLANT_MANAGER', 'MAINTENANCE_ENGINEER'].includes(role.toUpperCase())
  || (ownDepartment && ['PRODUCTION_ENGINEER', 'PRODUCTION_SUPERVISOR', 'OPERATOR'].includes(role.toUpperCase()))
export const kindLabel = (kind: StopKind, locale: 'ar' | 'en') => STOP_KINDS.find((k) => k.key === kind)![locale]

/** The server stops at this many rows; the page says so instead of hiding it. */
export const EVENT_LIMIT = 1000

const hoursOrNull = (hours: unknown) => (hours === null || hours === undefined ? null : Math.max(0, Number(hours) || 0))

/** Every stop of the period; of one machine when it is given. `before`: only those that began by then, in the server's own words.
 *  `repairs`: also the faults whose repair was finished in the period while the machine had been running in part since before it. */
export async function fetchStopEvents(from: Date, to: Date, machineId?: string, before?: string, repairs = false): Promise<StopEvent[]> {
  if (!supabase) throw new Error('Supabase is not configured')
  const { data, error } = await supabase.rpc('rpc_stop_events', { p_from: from.toISOString(), p_to: to.toISOString(), ...(machineId ? { p_machine_id: machineId } : {}), ...(before ? { p_before: before } : {}), ...(repairs ? { p_repairs: true } : {}) })
  if (error) throw new Error(error.message)
  return ((data ?? []) as StopEvent[]).map((row) => ({ ...row, hours: Math.max(0, Number(row.hours) || 0), repair_hours: hoursOrNull(row.repair_hours), people_hours: (row.people_hours ?? []).map(hoursOrNull) }))
}

/** The report asks again for what did not fit, up to this many stops. */
export const REPORT_LIMIT = 5000

/** Every stop of the period, however many times the server has to be asked. `more`: there were even more than that. */
export async function fetchReportStops(from: Date, to: Date): Promise<{ events: StopEvent[]; more: boolean }> {
  const found = new Map<string, StopEvent>()
  let more = false
  // The newest come first, so what did not fit began no later than the last one that came.
  for (let before: string | undefined; ;) {
    const rows = await fetchStopEvents(from, to, undefined, before, true)
    const known = found.size
    for (const row of rows) found.set(row.event_id, found.get(row.event_id) ?? row)
    if (rows.length < EVENT_LIMIT) break
    more = found.size > REPORT_LIMIT || found.size === known
    if (more) break
    before = rows.at(-1)!.started_at
  }
  return { events: more ? [...found.values()].slice(0, REPORT_LIMIT) : [...found.values()], more }
}

/** Hours a set of stops took. Two stops of one machine at the same time count once. */
export function mergedHours(events: readonly StopEvent[], from: Date, to: Date): number {
  const byMachine = new Map<string, [number, number][]>()
  const end = Math.min(to.getTime(), Date.now())
  for (const e of events) {
    const span: [number, number] = [Math.max(Date.parse(e.started_at), from.getTime()), Math.min(e.ended_at ? Date.parse(e.ended_at) : end, end)]
    if (span[1] <= span[0]) continue
    const own = byMachine.get(e.machine_id)
    if (own) own.push(span)
    else byMachine.set(e.machine_id, [span])
  }
  let total = 0
  for (const spans of byMachine.values()) {
    let reached = -Infinity
    for (const [start, stop] of spans.sort((a, b) => a[0] - b[0])) {
      total += Math.max(0, stop - Math.max(start, reached))
      reached = Math.max(reached, stop)
    }
  }
  return total / 3_600_000
}

export type PeriodKey = 'daily' | 'weekly' | 'monthly' | 'lastMonth' | 'custom'
export type Period = { from: Date; to: Date; fromDate: string; toDate: string }

export function periodRange(key: Exclude<PeriodKey, 'custom'>, now = new Date()): Period {
  if (key !== 'lastMonth') return computePresetRange(key, now)
  const [year, month] = computePresetRange('monthly', now).fromDate.split('-').map(Number) as [number, number]
  const first = new Date(Date.UTC(year, month - 2, 1, 12))
  const last = new Date(Date.UTC(year, month - 1, 0, 12))
  return {
    from: cairoMidnightUtc(first.getUTCFullYear(), first.getUTCMonth() + 1, 1),
    to: cairoMidnightUtc(year, month, 1),
    fromDate: first.toISOString().slice(0, 10),
    toDate: last.toISOString().slice(0, 10),
  }
}

export function customRange(fromDate: string, toDate: string): Period | null {
  const range = dateInputsToRange(fromDate, toDate)
  return range ? { ...range, fromDate, toDate } : null
}

export const eventStatus = (event: StopEvent, locale: 'ar' | 'en') =>
  (event.work_order_id ? statusLabel(event.status, locale) : event.ended_at ? (locale === 'ar' ? 'انتهى' : 'Ended') : (locale === 'ar' ? 'لسه واقفة' : 'Still stopped'))

/** The shift of a stop that was logged without clock times, or null. */
export const shiftText = (event: Pick<StopEvent, 'shift' | 'shift_day'>, locale: 'ar' | 'en') =>
  (event.shift && event.shift_day ? shiftAndDay(event.shift, event.shift_day, locale) : null)

export type Cell = string | number
export type ReportSheet = { name: string; rows: Cell[][] }

/** An internal stop keeps its own category in `cause`; a breakdown keeps what maintenance wrote. */
export function causeText(event: StopEvent, locale: 'ar' | 'en'): string {
  if (event.kind !== 'internal') return event.cause
  return event.cause && event.cause !== 'internal' ? kindLabel(event.cause as StopKind, locale) : ''
}

export async function downloadExcel(sheets: readonly ReportSheet[], fileName: string, rtl: boolean) {
  const XLSX = await import('xlsx')
  const book = XLSX.utils.book_new()
  book.Workbook = { Views: [{ RTL: rtl }] }
  for (const sheet of sheets) {
    const ws = XLSX.utils.aoa_to_sheet(sheet.rows)
    const columns = Math.max(...sheet.rows.map((row) => row.length))
    ws['!cols'] = Array.from({ length: columns }, (_, i) => ({ wch: Math.min(45, Math.max(10, ...sheet.rows.map((row) => String(row[i] ?? '').length + 2))) }))
    XLSX.utils.book_append_sheet(book, ws, sheet.name)
  }
  XLSX.writeFile(book, fileName)
}

/** Hands the browser a file to save. */
export function saveFile(data: Uint8Array, type: string, fileName: string) {
  const url = URL.createObjectURL(new Blob([data as BlobPart], { type }))
  const link = Object.assign(document.createElement('a'), { href: url, download: fileName })
  document.body.append(link)
  link.click()
  link.remove()
  setTimeout(() => URL.revokeObjectURL(url), 60_000)
}

export const hoursText = (hours: number, locale: 'ar' | 'en') => (hours > 0 ? fmtDuration(hours, locale) : `${fmtNumber(0)} ${locale === 'ar' ? 'ساعة' : 'h'}`)
