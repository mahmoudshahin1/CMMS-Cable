export type ReportPreset = 'daily' | 'weekly' | 'monthly' | 'custom'

export type BreakdownReport = {
  total_breakdowns: number
  mttr_minutes: number | null
  by_category: { category: string; count: number }[]
  by_department: { department: string; count: number; downtime_minutes: number }[]
  by_department_category: { department: string; category: string; count: number }[]
  top_failure_codes: { code: string; name_ar: string; name_en: string; category: string; count: number }[]
  top_spare_parts: { part_code: string; part_name: string; quantity: number; cost: number }[]
}

const cairoPartsFmt = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Africa/Cairo',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
  hour12: false,
})

function cairoDateParts(date: Date): { year: number; month: number; day: number; hour: number; minute: number; second: number } {
  const map = Object.fromEntries(cairoPartsFmt.formatToParts(date).map((p) => [p.type, p.value]))
  return {
    year: Number(map.year),
    month: Number(map.month),
    day: Number(map.day),
    hour: Number(map.hour === '24' ? '0' : map.hour),
    minute: Number(map.minute),
    second: Number(map.second),
  }
}

/** Converts a Cairo wall-clock YYYY-MM-DD 00:00:00 to an exact UTC Date (handles Egypt DST). */
export function cairoMidnightUtc(year: number, month: number, day: number): Date {
  const guess = Date.UTC(year, month - 1, day, 0, 0, 0)
  const p = cairoDateParts(new Date(guess))
  const shown = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second)
  return new Date(guess + (guess - shown))
}

function pad2(n: number) {
  return String(n).padStart(2, '0')
}

export function formatCairoDateInput(date: Date): string {
  const p = cairoDateParts(date)
  return `${p.year}-${pad2(p.month)}-${pad2(p.day)}`
}

export function computePresetRange(preset: Exclude<ReportPreset, 'custom'>, now = new Date()): { from: Date; to: Date; fromDate: string; toDate: string } {
  const p = cairoDateParts(now)
  const todayStart = cairoMidnightUtc(p.year, p.month, p.day)
  const tomorrow = new Date(Date.UTC(p.year, p.month - 1, p.day + 1, 12))
  const tmrP = { year: tomorrow.getUTCFullYear(), month: tomorrow.getUTCMonth() + 1, day: tomorrow.getUTCDate() }
  const todayEnd = cairoMidnightUtc(tmrP.year, tmrP.month, tmrP.day)

  if (preset === 'daily') {
    const dayStr = `${p.year}-${pad2(p.month)}-${pad2(p.day)}`
    return { from: todayStart, to: todayEnd, fromDate: dayStr, toDate: dayStr }
  }

  if (preset === 'weekly') {
    // Saturday–Friday Egyptian work week
    const dow = new Date(Date.UTC(p.year, p.month - 1, p.day, 12)).getUTCDay() // Sun=0..Sat=6
    const offsetFromSat = (dow + 1) % 7
    const satNoon = new Date(Date.UTC(p.year, p.month - 1, p.day - offsetFromSat, 12))
    const friNoon = new Date(satNoon.getTime() + 6 * 86_400_000)
    const afterFriNoon = new Date(satNoon.getTime() + 7 * 86_400_000)
    const from = cairoMidnightUtc(satNoon.getUTCFullYear(), satNoon.getUTCMonth() + 1, satNoon.getUTCDate())
    const to = cairoMidnightUtc(afterFriNoon.getUTCFullYear(), afterFriNoon.getUTCMonth() + 1, afterFriNoon.getUTCDate())
    return {
      from,
      to,
      fromDate: `${satNoon.getUTCFullYear()}-${pad2(satNoon.getUTCMonth() + 1)}-${pad2(satNoon.getUTCDate())}`,
      toDate: `${friNoon.getUTCFullYear()}-${pad2(friNoon.getUTCMonth() + 1)}-${pad2(friNoon.getUTCDate())}`,
    }
  }

  // monthly
  const monthStart = cairoMidnightUtc(p.year, p.month, 1)
  const nextMonthNoon = new Date(Date.UTC(p.year, p.month, 1, 12))
  const lastDayNoon = new Date(nextMonthNoon.getTime() - 86_400_000)
  const monthEnd = cairoMidnightUtc(nextMonthNoon.getUTCFullYear(), nextMonthNoon.getUTCMonth() + 1, nextMonthNoon.getUTCDate())
  return {
    from: monthStart,
    to: monthEnd,
    fromDate: `${p.year}-${pad2(p.month)}-01`,
    toDate: `${lastDayNoon.getUTCFullYear()}-${pad2(lastDayNoon.getUTCMonth() + 1)}-${pad2(lastDayNoon.getUTCDate())}`,
  }
}

export function dateInputsToRange(fromDate: string, toDate: string): { from: Date; to: Date } | null {
  const m1 = /^(\d{4})-(\d{2})-(\d{2})$/.exec(fromDate)
  const m2 = /^(\d{4})-(\d{2})-(\d{2})$/.exec(toDate)
  if (!m1 || !m2) return null
  const from = cairoMidnightUtc(Number(m1[1]), Number(m1[2]), Number(m1[3]))
  const toPlusOne = new Date(Date.UTC(Number(m2[1]), Number(m2[2]) - 1, Number(m2[3]) + 1, 12))
  const to = cairoMidnightUtc(toPlusOne.getUTCFullYear(), toPlusOne.getUTCMonth() + 1, toPlusOne.getUTCDate())
  if (from >= to) return null
  return { from, to }
}

export type ExcelSheetData = {
  name: string
  rows: Record<string, string | number | null>[]
}

export function reportToExcelSheets(
  report: BreakdownReport,
  labels: {
    categoryName: (cat: string) => string
    departmentName: (dept: string) => string
    locale: 'ar' | 'en'
  },
): ExcelSheetData[] {
  return [
    {
      name: 'Summary',
      rows: [
        { metric: 'total_breakdowns', value: report.total_breakdowns },
        { metric: 'mttr_minutes', value: report.mttr_minutes },
      ],
    },
    {
      name: 'By Category',
      rows: report.by_category.map((r) => ({
        category: r.category,
        label: labels.categoryName(r.category),
        count: r.count,
      })),
    },
    {
      name: 'By Department',
      rows: report.by_department.map((r) => ({
        department: r.department,
        label: labels.departmentName(r.department),
        count: r.count,
        downtime_minutes: r.downtime_minutes,
      })),
    },
    {
      name: 'Dept x Category',
      rows: report.by_department_category.map((r) => ({
        department: labels.departmentName(r.department),
        category: labels.categoryName(r.category),
        count: r.count,
      })),
    },
    {
      name: 'Top Failure Codes',
      rows: report.top_failure_codes.map((r) => ({
        code: r.code,
        name: labels.locale === 'ar' ? r.name_ar : r.name_en,
        category: labels.categoryName(r.category),
        count: r.count,
      })),
    },
    {
      name: 'Top Spare Parts',
      rows: report.top_spare_parts.map((r) => ({
        part_code: r.part_code,
        part_name: r.part_name,
        quantity: Number(r.quantity),
        cost: Number(r.cost),
      })),
    },
  ]
}
