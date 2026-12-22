import type { MachineReportRow, StopDay } from './machineReports'

/** How a stretch of clock time was spent. "other" is internal and process stops outside breakdowns. */
export type HoursSplit = { running: number; breakdown: number; other: number }

export type ReportSummary = HoursSplit & {
  machines: number
  calendar: number
  breakdowns: number
  mechanical: number
  electrical: number
  both: number
  unspecified: number
  /** Machines that are not running or idle right now. */
  stoppedNow: number
  /** Average hours from report to finished repair, or null when no repair ended in the period. */
  repairHours: number | null
  /** Average running hours per breakdown, or null when there was no breakdown. */
  hoursBetween: number | null
}

const RUNNING_STATUSES = new Set(['running', 'idle'])
export const isStoppedNow = (row: Pick<MachineReportRow, 'status'>) => !RUNNING_STATUSES.has(row.status)

export function splitOf(row: Pick<MachineReportRow, 'calendar_hours' | 'running_hours' | 'downtime_hours'>): HoursSplit {
  // The hours arrive rounded; what the rounding leaves over is not a stop.
  const rest = row.calendar_hours - row.running_hours - row.downtime_hours
  return { running: row.running_hours, breakdown: row.downtime_hours, other: rest < 0.05 ? 0 : rest }
}

export const stoppedHours = (split: HoursSplit) => split.breakdown + split.other
/** Anything under six minutes is noise, not a stop worth listing. */
export const hadStop = (row: MachineReportRow) => stoppedHours(splitOf(row)) >= 0.1

/** Running share in percent. Never rounds up to 100 while any time was lost. */
export function runningPercent(split: HoursSplit): number {
  const total = split.running + stoppedHours(split)
  if (total <= 0) return 0
  const pct = Math.round((split.running / total) * 100)
  return pct === 100 && stoppedHours(split) >= 0.1 ? 99 : pct
}

export function summarize(rows: readonly MachineReportRow[]): ReportSummary {
  const sum = (pick: (row: MachineReportRow) => number) => rows.reduce((total, row) => total + pick(row), 0)
  const running = sum((r) => r.running_hours)
  const breakdowns = sum((r) => r.breakdown_count)
  const mechanical = sum((r) => r.mechanical_count)
  const electrical = sum((r) => r.electrical_count)
  const both = sum((r) => r.both_count)
  const finished = sum((r) => r.finished_count)
  return {
    machines: rows.length,
    calendar: sum((r) => r.calendar_hours),
    running,
    breakdown: sum((r) => r.downtime_hours),
    other: sum((r) => splitOf(r).other),
    breakdowns, mechanical, electrical, both,
    unspecified: Math.max(0, breakdowns - mechanical - electrical - both),
    stoppedNow: rows.filter(isStoppedNow).length,
    repairHours: finished > 0 ? sum((r) => r.finished_hours) / finished : null,
    hoursBetween: breakdowns > 0 ? running / breakdowns : null,
  }
}

/** Machines that lost time, the most stopped first. */
export const stoppedMachines = (rows: readonly MachineReportRow[]) => rows.filter(hadStop)
  .sort((a, b) => stoppedHours(splitOf(b)) - stoppedHours(splitOf(a)) || a.code.localeCompare(b.code))

/** Stopped right now although nothing in the period explains it: their hours cannot be counted. */
export const unexplainedStops = (rows: readonly MachineReportRow[]) => rows.filter((r) => isStoppedNow(r) && !hadStop(r))

/** One entry per calendar day from `fromDay` to `toDay`, with zero for days without stops. */
export function fillDays(rows: readonly StopDay[], fromDay: string, toDay: string): { day: string; breakdown: number; other: number }[] {
  const byDay = new Map<string, { breakdown: number; other: number }>()
  for (const row of rows) {
    const day = byDay.get(row.day) ?? { breakdown: 0, other: 0 }
    byDay.set(row.day, { breakdown: day.breakdown + row.breakdown_hours, other: day.other + row.other_hours })
  }
  const days: { day: string; breakdown: number; other: number }[] = []
  for (const cursor = new Date(`${fromDay}T00:00:00Z`); cursor <= new Date(`${toDay}T00:00:00Z`); cursor.setUTCDate(cursor.getUTCDate() + 1)) {
    const day = cursor.toISOString().slice(0, 10)
    days.push({ day, ...(byDay.get(day) ?? { breakdown: 0, other: 0 }) })
  }
  return days
}

/** "YYYY-MM-DD" of a moment in the browser's own time zone. */
export const dayKey = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`

/** 12.4 / 338 / 1,204 — one decimal only while it matters. */
export const fmtNumber = (value: number) => value.toLocaleString('en', { maximumFractionDigits: value < 100 ? 1 : 0 })

/** A length of time in the unit a person would use: minutes, hours or days. */
export function fmtDuration(hours: number, locale: 'ar' | 'en'): string {
  const ar = locale === 'ar'
  if (hours < 1) return `${Math.max(1, Math.round(hours * 60))} ${ar ? 'دقيقة' : 'min'}`
  if (hours < 72) return `${fmtNumber(hours)} ${ar ? 'ساعة' : 'h'}`
  return `${fmtNumber(hours / 24)} ${ar ? 'يوم' : 'days'}`
}
