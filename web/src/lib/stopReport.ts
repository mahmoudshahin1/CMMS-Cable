import { supabase } from '../api/supabase'
import { fmtDuration, fmtNumber, hadStop, runningPercent, splitOf, stoppedHours } from './machineReportStats'
import type { MachineReportRow } from './machineReports'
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

/** Every stop of the period; of one machine when it is given. */
export async function fetchStopEvents(from: Date, to: Date, machineId?: string): Promise<StopEvent[]> {
  if (!supabase) throw new Error('Supabase is not configured')
  const { data, error } = await supabase.rpc('rpc_stop_events', { p_from: from.toISOString(), p_to: to.toISOString(), ...(machineId ? { p_machine_id: machineId } : {}) })
  if (error) throw new Error(error.message)
  return ((data ?? []) as StopEvent[]).map((row) => ({ ...row, hours: Math.max(0, Number(row.hours) || 0) }))
}

/** Hours a set of stops took. Two stops of one machine at the same time count once. */
export function mergedHours(events: readonly StopEvent[], from: Date, to: Date): number {
  const byMachine = new Map<string, [number, number][]>()
  const end = Math.min(to.getTime(), Date.now())
  for (const e of events) {
    const span: [number, number] = [Math.max(Date.parse(e.started_at), from.getTime()), Math.min(e.ended_at ? Date.parse(e.ended_at) : end, end)]
    if (span[1] > span[0]) byMachine.set(e.machine_id, [...(byMachine.get(e.machine_id) ?? []), span])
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

type Cell = string | number
export type ReportSheet = { name: string; rows: Cell[][] }

/** The Excel file: a summary, every stop, and one line per machine. */
export function reportSheets(input: {
  events: readonly StopEvent[]
  machines: readonly MachineReportRow[]
  period: Period
  scope: string
  locale: 'ar' | 'en'
  departmentName: (code: string) => string
}): ReportSheet[] {
  const { events, machines, period, locale } = input
  const tx = (ar: string, en: string) => (locale === 'ar' ? ar : en)
  const round = (hours: number) => Math.round(hours * 100) / 100
  const when = (iso: string | null) => (iso ? new Date(iso).toLocaleString('sv-SE', { timeZone: 'Africa/Cairo', dateStyle: 'short', timeStyle: 'short' }) : '')
  const total = machines.reduce((sum, m) => { const s = splitOf(m); return { running: sum.running + s.running, breakdown: sum.breakdown + s.breakdown, other: sum.other + s.other } }, { running: 0, breakdown: 0, other: 0 })
  return [
    {
      name: tx('الملخص', 'Summary'),
      rows: [
        [tx('الفترة', 'Period'), `${period.fromDate} → ${period.toDate}`],
        [tx('القسم / الماكينة', 'Department / machine'), input.scope],
        [tx('عدد الماكينات', 'Machines'), machines.length],
        [tx('نسبة التشغيل %', 'Running %'), runningPercent(total)],
        [],
        [tx('النوع', 'Type'), tx('العدد', 'Count'), tx('الساعات', 'Hours')],
        ...STOP_KINDS.map((kind) => {
          const own = events.filter((e) => e.kind === kind.key)
          return [kind[locale], own.length, round(mergedHours(own, period.from, period.to))]
        }),
        [tx('الإجمالي', 'Total'), events.length, round(mergedHours(events, period.from, period.to))],
      ],
    },
    {
      name: tx('التفاصيل', 'Details'),
      rows: [
        [tx('كود الأمر', 'Order'), tx('البداية', 'Start'), tx('النهاية', 'End'), tx('الماكينة', 'Machine'), tx('اسم الماكينة', 'Machine name'), tx('القسم', 'Department'), tx('النوع', 'Type'), tx('العطل', 'Problem'), tx('السبب', 'Cause'), tx('اللي اتعمل', 'Work done'), tx('الفني', 'Technician'), tx('الساعات في الفترة', 'Hours in period'), tx('الحالة', 'Status')],
        ...events.map((e) => [e.work_order_code ?? '', shiftText(e, locale) ?? when(e.started_at), shiftText(e, locale) ? '' : when(e.ended_at), e.code, e.name, input.departmentName(e.department), kindLabel(e.kind, locale), e.title, causeText(e, locale), e.action_taken, e.technician, e.hours, eventStatus(e, locale)]),
      ],
    },
    {
      name: tx('حسب الماكينة', 'By machine'),
      rows: [
        [tx('الماكينة', 'Machine'), tx('اسم الماكينة', 'Machine name'), tx('القسم', 'Department'), tx('تشغيل %', 'Running %'), tx('ساعات الأعطال', 'Breakdown hours'), tx('ساعات التوقف الداخلي', 'Internal stop hours'), tx('عدد البلاغات', 'Breakdowns'), tx('ميكانيكا', 'Mechanical'), tx('كهرباء', 'Electrical'), tx('الاتنين', 'Both')],
        ...[...machines].filter((m) => hadStop(m) || m.breakdown_count > 0).sort((a, b) => stoppedHours(splitOf(b)) - stoppedHours(splitOf(a)))
          .map((m) => { const s = splitOf(m); return [m.code, m.name, input.departmentName(m.department), runningPercent(s), round(s.breakdown), round(s.other), m.breakdown_count, m.mechanical_count, m.electrical_count, m.both_count] }),
      ],
    },
  ]
}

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

export const hoursText = (hours: number, locale: 'ar' | 'en') => (hours > 0 ? fmtDuration(hours, locale) : `${fmtNumber(0)} ${locale === 'ar' ? 'ساعة' : 'h'}`)
