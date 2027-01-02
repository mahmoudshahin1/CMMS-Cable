// The report as an Excel file: a summary, one sheet for each type of stop, and one line per machine.
import { hadStop, runningPercent, splitOf, stoppedHours } from './machineReportStats'
import type { MachineReportRow } from './machineReports'
import { lastDayOf, shiftName, type ShiftTimes } from './shifts'
import { causeText, eventStatus, mergedHours, type Cell, type Period, type ReportSheet, type StopEvent } from './stopReport'
import { internalCauses, internalShifts, shiftOf, type InternalView, type StopSection } from './stopSections'

export function reportSheets(input: {
  /** The types to write: all of them, or the one chosen on the page. */
  sections: readonly StopSection[]
  machines: readonly MachineReportRow[]
  period: Period
  /** Department or machine, and the type when only one was chosen. */
  scope: string
  locale: 'ar' | 'en'
  shifts: ShiftTimes
  /** What this person is not shown of the internal stops, in words; empty when they see them all. */
  note: string
  /** Whether they are shown the internal stops of a department. */
  seesInternal: (department: string) => boolean
  /** In words, when older stops were left out; otherwise empty. */
  limit: string
  departmentName: (code: string) => string
}): ReportSheet[] {
  const { sections, period, locale, shifts, departmentName } = input
  const tx = (ar: string, en: string) => (locale === 'ar' ? ar : en)
  const round = (hours: number) => Math.round(hours * 100) / 100
  const hoursOf = (events: readonly StopEvent[]) => round(mergedHours(events, period.from, period.to))
  const when = (iso: string | null) => (iso ? new Date(iso).toLocaleString('sv-SE', { timeZone: 'Africa/Cairo', dateStyle: 'short', timeStyle: 'short' }) : '')
  const events = sections.flatMap((s) => s.events)
  const internalEvents = events.filter((e) => e.kind === 'internal')
  const total = input.machines.reduce((sum, m) => { const s = splitOf(m); return { running: sum.running + s.running, breakdown: sum.breakdown + s.breakdown, other: sum.other + s.other } }, { running: 0, breakdown: 0, other: 0 })

  const limitRow: Cell[][] = input.limit ? [[tx('تنبيه', 'Note'), input.limit]] : []
  const noteRow: Cell[][] = input.note ? [[tx('التوقفات الداخلية', 'Internal stops'), input.note]] : []

  const block = (title: string, groups: readonly { label: string; count: number; hours: number }[]): Cell[][] => (groups.length
    ? [[], [title, tx('العدد', 'Count'), tx('الساعات', 'Hours')], ...groups.map((g) => [g.label, g.count, round(g.hours)])] : [])
  const summary: ReportSheet = {
    name: tx('الملخص', 'Summary'),
    rows: [
      [tx('الفترة', 'Period'), `${period.fromDate} → ${period.toDate}`],
      [tx('التقرير عن', 'Report for'), input.scope],
      [tx('عدد الماكينات', 'Machines'), input.machines.length],
      [tx('نسبة التشغيل %', 'Running %'), runningPercent(total)],
      ...noteRow,
      ...limitRow,
      [],
      [tx('النوع', 'Type'), tx('العدد', 'Count'), tx('الساعات', 'Hours')],
      ...sections.map((s) => [s[locale], s.events.length, round(s.hours)]),
      ...(sections.length > 1 ? [[tx('الإجمالي', 'Total'), events.length, hoursOf(events)], [overlapNote(locale)]] : []),
      ...block(tx('التوقفات الداخلية حسب السبب', 'Internal stops by cause'), internalCauses(internalEvents, period, locale)),
      ...block(tx('التوقفات الداخلية حسب الوردية', 'Internal stops by shift'), internalShifts(internalEvents, period, shifts, locale)),
    ],
  }

  const place = (e: StopEvent) => [e.code, e.name, departmentName(e.department)]
  const placeHead = [tx('الماكينة', 'Machine'), tx('اسم الماكينة', 'Machine name'), tx('القسم', 'Department')]
  const hoursHead = tx('الساعات في الفترة', 'Hours in period')
  const typeSheet = (s: StopSection): ReportSheet => ({
    name: s[locale],
    rows: [
      [s[locale]], [tx('العدد', 'Count'), s.events.length], [tx('الساعات', 'Hours'), round(s.hours)], ...limitRow, ...(s.kind === 'internal' ? noteRow : []), [],
      ...(s.kind === 'internal'
        ? [
            [...placeHead, tx('السبب', 'Cause'), tx('الوردية', 'Shift'), tx('يوم الوردية', 'Shift day'), tx('البداية', 'Start'), tx('النهاية', 'End'), hoursHead, tx('الحالة', 'Status')],
            ...s.events.map((e) => {
              const shift = shiftOf(e, shifts)
              const old = causeText(e, locale)
              // Logged by shift and length: its clock times are not real, so they are left empty.
              return [...place(e), [e.title.trim(), old && `(${old})`].filter(Boolean).join(' '), shiftName(shift, locale), e.shift ? e.shift_day ?? '' : lastDayOf(shift, shifts, new Date(e.started_at)),
                e.shift ? '' : when(e.started_at), e.shift ? '' : when(e.ended_at), e.hours, eventStatus(e, locale)]
            }),
          ]
        : [
            [tx('كود الأمر', 'Order'), tx('البداية', 'Start'), tx('النهاية', 'End'), ...placeHead, tx('العطل', 'Problem'), tx('السبب', 'Cause'), tx('اللي اتعمل', 'Work done'), tx('الفني', 'Technician'), hoursHead, tx('الحالة', 'Status')],
            ...s.events.map((e) => [e.work_order_code ?? '', when(e.started_at), when(e.ended_at), ...place(e), e.title, e.cause, e.action_taken, e.technician, e.hours, eventStatus(e, locale)]),
          ]),
    ],
  })

  const one = sections.length === 1
  const machines = input.machines.filter((m) => events.some((e) => e.machine_id === m.machine_id) || (!one && hadStop(m)))
    .sort((a, b) => stoppedHours(splitOf(b)) - stoppedHours(splitOf(a)))
  const byMachine: ReportSheet = {
    name: tx('حسب الماكينة', 'By machine'),
    rows: [
      [...placeHead, tx('تشغيل %', 'Running %'), ...sections.flatMap((s) => [`${s[locale]}: ${tx('العدد', 'count')}`, `${s[locale]}: ${tx('الساعات', 'hours')}`]), ...(one ? [] : [tx('ساعات الوقوف كلها', 'All stopped hours')])],
      ...machines.map((m) => [m.code, m.name, departmentName(m.department), runningPercent(splitOf(m)),
        // Stops that are there but not shown to this person are left empty, not written as zero.
        ...sections.flatMap((s): Cell[] => { const own = s.events.filter((e) => e.machine_id === m.machine_id); return own.length || s.kind !== 'internal' || input.seesInternal(m.department) ? [own.length, hoursOf(own)] : ['', ''] }),
        ...(one ? [] : [round(stoppedHours(splitOf(m)))])]),
      ...(limitRow.length || noteRow.length ? [[], ...limitRow, ...noteRow] : []),
    ],
  }
  return [summary, ...sections.map(typeSheet), byMachine]
}

/** What this person is not shown of the internal stops; empty when they see them all. `present`: some are in the report. */
export function internalNote(view: InternalView, present: boolean, locale: 'ar' | 'en'): string {
  if (view === 'all') return ''
  const [ar, en] = view === 'some'
    ? ['التوقفات الداخلية ظاهرة لأقسامك بس، فنسبة التشغيل في باقي الأقسام محسوبة من غيرها.', 'Internal stops are shown for your departments only, so the running share of the others leaves them out.']
    : present
      ? ['حسابك بيشوف جزء بس من التوقفات الداخلية، ونسبة التشغيل محسوبة من غير الباقي.', 'Your account is shown only some of the internal stops; the running share leaves out the rest.']
      : ['التوقفات الداخلية مش ظاهرة لحسابك، فنسبة التشغيل محسوبة من غيرها.', 'Internal stops are not shown to your account, so the running share leaves them out.']
  return locale === 'ar' ? ar : en
}
/** For when the period has more stops than were asked for. */
export const limitNote = (count: number, locale: 'ar' | 'en') => (locale === 'ar'
  ? `التقرير فيه آخر ${count} توقف بس، فالأعداد والساعات ناقصة. اختار فترة أقصر عشان تشوف الكل.`
  : `The report holds only the latest ${count} stops, so its counts and hours are short. Choose a shorter period to see all of them.`)
export const overlapNote = (locale: 'ar' | 'en') => (locale === 'ar'
  ? 'لو الماكينة عليها توقفين في نفس الوقت، الإجمالي بيحسب الساعة مرة واحدة.'
  : 'When a machine had two stops at the same time, the total counts the hour once.')
