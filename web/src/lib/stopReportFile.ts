// What the files hold: the choices and the totals, one table for each type of stop, then by machine, shift, operator and
// maintenance person. Excel and PDF are both written from this, so they say the same.
import { KIND_STYLE } from '../components/reports/kindStyle'
import { hadStop, runningPercent, splitOf, stoppedHours } from './machineReportStats'
import type { MachineReportRow } from './machineReports'
import { makePdf, PdfFont, type PdfBlock, type PdfColumn } from './pdf'
import { overlapNote } from './reportNotes'
import { lastDayOf, shiftName } from './shifts'
import { choiceTitle, choicesInWords, crewText, fixedOn, personName, stopTotals, totalsColumns, totalsNote, type ChoiceContext, type Choices, type GroupKey } from './stopChoices'
import { causeText, eventStatus, hoursText, kindLabel, mergedHours, STOP_KINDS, type Cell, type Period, type ReportSheet, type StopEvent, type StopKind } from './stopReport'
import { internalCauses, internalShifts, shiftOf, stopCount, type StopSection } from './stopSections'

/** `paper`: how wide it is in the PDF; without it the column is in Excel only. `hours`: written as a duration on paper. */
type Column = { title: string; paper?: number; hours?: boolean; figure?: boolean; /** Not in Excel, where its parts have columns of their own. */ paperOnly?: boolean }
type Table = { name: string; columns: Column[]; rows: (Cell | null)[][]; total?: boolean; note?: string; /** The note is about the internal stops this person is not shown. */ about?: string }
export type ReportFile = {
  locale: 'ar' | 'en'
  title: string
  period: Pick<Period, 'fromDate' | 'toDate'>
  facts: [string, Cell][]
  notes: [string, string][]
  summary: Table[]
  kinds: (Table & { kind: StopKind; count: number; hours: number })[]
  groups: Table[]
}

export type ReportInput = {
  /** The types to write, each with the stops that were picked. */
  sections: readonly StopSection[]
  /** Every stop that could be picked from, for the tables that look past one of the choices. */
  all: readonly StopEvent[]
  choices: Choices
  context: ChoiceContext
  machineNames: Readonly<Record<string, string>>
  /** The machines of the chosen departments and machines. */
  machines: readonly MachineReportRow[]
  period: Period
  /** Department or machine, in words. */
  scope: string
  /** The choices go further than department, machine and type: the running share cannot be told. */
  narrowed: boolean
  /** What this person is not shown of the internal stops, in words; empty when they see them all. */
  note: string
  /** Whether they are shown the internal stops of a department. */
  seesInternal: (department: string) => boolean
  /** In words, when older stops were left out; otherwise empty. */
  limit: string
  departmentName: (code: string) => string
}

/** For Excel; on paper the hours are put in words from the whole number, as on the page. */
const round = (hours: number) => Math.round(hours * 100) / 100

export function reportFile(input: ReportInput): ReportFile {
  const { sections, period, context, choices, machineNames, departmentName, narrowed } = input
  const { locale, shifts } = context
  const tx = (ar: string, en: string) => (locale === 'ar' ? ar : en)
  const hoursOf = (events: readonly StopEvent[]) => mergedHours(events, period.from, period.to)
  const when = (iso: string | null | undefined) => (iso ? new Date(iso).toLocaleString('sv-SE', { timeZone: 'Africa/Cairo', dateStyle: 'short', timeStyle: 'short' }) : '')
  const events = sections.flatMap((s) => s.events)
  const internalEvents = events.filter((e) => e.kind === 'internal')
  const total = input.machines.reduce((sum, m) => { const s = splitOf(m); return { running: sum.running + s.running, breakdown: sum.breakdown + s.breakdown, other: sum.other + s.other } }, { running: 0, breakdown: 0, other: 0 })
  const count: Column = { title: tx('العدد', 'Count'), paper: 1, figure: true }
  const hours: Column = { title: tx('الساعات', 'Hours'), paper: 1.4, hours: true, figure: true }

  const block = (name: string, first: string, groups: readonly { label: string; count: number; hours: number }[]): Table[] => (groups.length
    ? [{ name, columns: [{ title: first, paper: 5 }, count, hours], rows: groups.map((g) => [g.label, g.count, g.hours]) }] : [])
  const many = sections.length > 1
  const summary: Table[] = [
    {
      name: tx('نوع التوقف', 'Type of stop'), columns: [{ title: tx('النوع', 'Type'), paper: 5 }, count, hours], total: many, note: many ? overlapNote(locale) : undefined,
      rows: [...sections.map((s): Cell[] => [s[locale], s.events.length, s.hours]), ...(many ? [[tx('الإجمالي', 'Total'), events.length, hoursOf(events)]] : [])],
    },
    ...block(tx('التوقفات الداخلية حسب السبب', 'Internal stops by cause'), tx('السبب', 'Cause'), internalCauses(internalEvents, period, locale)),
    ...block(tx('التوقفات الداخلية حسب الوردية', 'Internal stops by shift'), tx('الوردية', 'Shift'), internalShifts(internalEvents, period, shifts, locale)),
  ]

  const name = (id: string | null | undefined) => (id ? personName(id, context, '') : '')
  const named = (ids: readonly string[] | undefined) => (ids ?? []).map(name).join(tx('، ', ', '))
  const place = (e: StopEvent) => [e.code, e.name, departmentName(e.department)]
  const placeHead: Column[] = [{ title: tx('الماكينة', 'Machine'), paper: 6.2 }, { title: tx('اسم الماكينة', 'Machine name') }, { title: tx('القسم', 'Department'), paper: 8 }]
  const hidden = tx('التوقفات الداخلية', 'Internal stops')
  const inPeriod: Column = { title: tx('الساعات في الفترة', 'Hours in period'), paper: 6, hours: true, figure: true }
  const status: Column = { title: tx('الحالة', 'Status'), paper: 6.5 }
  const [start, end]: Column[] = [{ title: tx('البداية', 'Start'), paper: 7.6 }, { title: tx('النهاية', 'End'), paper: 7.6 }]
  // A fault that is here for its repair only: the machine stood before the period and ran in part since.
  const state = (e: StopEvent) => [eventStatus(e, locale), e.ended_at && Date.parse(e.ended_at) < period.from.getTime() ? tx('وقفت قبل الفترة', 'stood before the period') : ''].filter(Boolean).join(' · ')
  const kinds = sections.map((s) => {
    const shared = { name: s[locale], kind: s.kind, count: s.events.length, hours: s.hours }
    if (s.kind === 'internal') {
      return {
        ...shared, note: input.note, about: hidden,
        columns: [...placeHead, { title: tx('السبب', 'Cause'), paper: 18 }, { title: tx('الوردية', 'Shift'), paper: 8 }, { title: tx('يوم الوردية', 'Shift day'), paper: 7.6 }, start!, end!, { title: tx('سجّله', 'Logged by'), paper: 10 }, inPeriod, status],
        rows: s.events.map((e): Cell[] => {
          const shift = shiftOf(e, shifts)
          const old = causeText(e, locale)
          // Logged by shift and length: its clock times are not real, so they are left empty.
          return [...place(e), [e.title.trim(), old && `(${old})`].filter(Boolean).join(' '), shiftName(shift, locale), e.shift ? e.shift_day ?? '' : lastDayOf(shift, shifts, new Date(e.started_at)),
            e.shift ? '' : when(e.started_at), e.shift ? '' : when(e.ended_at), name(e.reporter), e.hours, state(e)]
        }),
      }
    }
    return {
      ...shared,
      columns: [
        { title: tx('كود الأمر', 'Order'), paper: 7.4 }, start!, end!, ...placeHead, { title: tx('العطل', 'Problem'), paper: 13 }, { title: tx('السبب', 'Cause'), paper: 11 }, { title: tx('اللي اتعمل', 'Work done'), paper: 12 },
        { title: tx('المشغّل (اللي بلّغ)', 'Operator (reported by)'), paper: 8 }, { title: tx('الصيانة', 'Maintenance') }, { title: tx('المساعدين', 'Helpers') }, { title: tx('الصيانة', 'Maintenance'), paper: 11, paperOnly: true },
        { title: tx('بداية الإصلاح', 'Repair start') }, { title: tx('نهاية الإصلاح', 'Repair end') }, { title: tx('ساعات الإصلاح', 'Repair hours'), paper: 6, hours: true, figure: true },
        { title: tx('وردية البداية', 'Shift it began on'), paper: 7 }, { title: tx('وردية نهاية الإصلاح', 'Shift that finished it') }, inPeriod, status,
      ],
      rows: s.events.map((e): (Cell | null)[] => {
        const fixed = fixedOn(e, context)
        return [e.work_order_code ?? '', when(e.started_at), when(e.ended_at), ...place(e), e.title, e.cause, e.action_taken, name(e.reporter), named(e.people) || e.technician, named(e.helpers), crewText(e, context) || e.technician,
          when(e.repair_started_at), e.people?.length ? when(e.repaired_at) : '', e.repair_hours ?? null, shiftName(shiftOf(e, shifts), locale), fixed ? shiftName(fixed, locale) : '', e.hours, state(e)]
      }),
    }
  })

  const one = sections.length === 1
  // With types picked, only their stops; without, every machine that lost time and its running share.
  const whole = !narrowed && !choices.kind.length
  const ofMachine = new Map(input.machines.map((m) => [m.machine_id, events.filter((e) => e.machine_id === m.machine_id)]))
  const lost = (m: MachineReportRow) => (whole && !one ? stoppedHours(splitOf(m)) : hoursOf(ofMachine.get(m.machine_id)!))
  const machines = input.machines.filter((m) => ofMachine.get(m.machine_id)!.length || (whole && !one && hadStop(m))).sort((a, b) => lost(b) - lost(a))
  const byMachine: Table = {
    name: tx('حسب الماكينة', 'By machine'), note: input.note, about: hidden,
    columns: [...placeHead.map((c) => ({ ...c, paper: c.paper ?? 12 })), ...(!whole ? [] : [{ title: tx('تشغيل %', 'Running %'), paper: 5, figure: true }]),
      ...sections.flatMap((s): Column[] => [{ title: `${s[locale]}: ${tx('العدد', 'count')}`, paper: 5, figure: true }, { title: `${s[locale]}: ${tx('الساعات', 'hours')}`, paper: 6, hours: true, figure: true }]),
      ...(one ? [] : [{ title: whole ? tx('ساعات الوقوف كلها', 'All stopped hours') : tx('ساعات اللي في التقرير', 'Hours of those in the report'), paper: 6, hours: true, figure: true }])],
    rows: machines.map((m) => [m.code, m.name, departmentName(m.department), ...(!whole ? [] : [runningPercent(splitOf(m))]),
      // Stops that are there but not shown to this person are left empty, not written as zero.
      ...sections.flatMap((s): (Cell | null)[] => { const own = ofMachine.get(m.machine_id)!.filter((e) => e.kind === s.kind); return own.length || s.kind !== 'internal' || input.seesInternal(m.department) ? [own.length, hoursOf(own)] : [null, null] }),
      ...(one ? [] : [lost(m)])]),
  }
  const byOthers = (['shift', 'reporter', 'person'] as const).map((by: GroupKey): Table => {
    const rows = stopTotals(input.all, choices, by, period, context, machineNames)
    const columns = totalsColumns(by, STOP_KINDS.map((k) => k.key).filter((k) => sections.some((s) => s.kind === k) || rows.some((r) => r.kinds[k])), locale, rows.some((r) => r.unknown))
    return {
      name: { shift: tx('حسب الوردية', 'By shift'), reporter: tx('حسب المشغّل', 'By operator'), person: tx('حسب شخص الصيانة', 'By maintenance person'), machine: '' }[by],
      columns: [{ title: by === 'shift' ? tx('الوردية', 'Shift') : choiceTitle(by, locale), paper: 14 }, ...columns.map((c) => ({ title: c.title, paper: 6, hours: c.hours, figure: true }))],
      rows: rows.map((r) => [r.label, ...columns.map((c) => { const v = c.value(r); return v === null ? '—' : v })]),
      note: totalsNote(by, locale),
    }
  }).filter((t) => t.rows.length)

  const words = choicesInWords(choices, context, machineNames).filter((c) => c.key !== 'dept' && c.key !== 'machine').map((c): [string, string] => [c.title, c.values.join(tx('، ', ', '))])
  return {
    locale, period, title: tx('تقرير التوقفات', 'Stop report'),
    facts: [
      [tx('الفترة', 'Period'), tx(`من ${period.fromDate} لحد ${period.toDate}`, `${period.fromDate} to ${period.toDate}`)], [tx('التقرير عن', 'Report for'), input.scope], ...words,
      ...(narrowed ? [] : [[tx('عدد الماكينات', 'Machines'), input.machines.length], [tx('نسبة التشغيل %', 'Running %'), runningPercent(total)]] as [string, Cell][]),
    ],
    notes: [...(input.note ? [[tx('التوقفات الداخلية', 'Internal stops'), input.note]] : []), ...(input.limit ? [[tx('تنبيه', 'Note'), input.limit]] : [])] as [string, string][],
    summary, kinds, groups: [byMachine, ...byOthers],
  }
}

/** One sheet for the summary, one for each type, one for each way of adding up. Numbers stay numbers. */
export function excelSheets(file: ReportFile): ReportSheet[] {
  const tx = (ar: string, en: string) => (file.locale === 'ar' ? ar : en)
  const heads = (t: Table) => t.columns.filter((c) => !c.paperOnly).map((c) => c.title)
  const cells = (t: Table) => t.rows.map((row) => row.filter((_, i) => !t.columns[i]!.paperOnly).map((c) => (typeof c === 'number' ? round(c) : c ?? '')))
  const noteRow = (t: Table): Cell[][] => (!t.note ? [] : t.about ? [[t.about, t.note]] : [[t.note]])
  const limit = file.notes.filter(([title]) => title === tx('تنبيه', 'Note'))
  return [
    { name: tx('الملخص', 'Summary'), rows: [...file.facts, ...file.notes, ...file.summary.flatMap((t) => [[], heads(t), ...cells(t), ...noteRow(t)])] },
    ...file.kinds.map((t) => ({
      name: t.name,
      rows: [[t.name], [tx('العدد', 'Count'), t.count], [tx('الساعات', 'Hours'), round(t.hours)], ...limit, ...noteRow(t), [], heads(t), ...cells(t)],
    })),
    ...file.groups.map((t) => ({
      name: t.name,
      rows: [heads(t), ...cells(t), ...(limit.length || t.note ? [[], ...limit, ...noteRow(t)] : [])],
    })),
  ]
}

/** The same on paper: the choices and the totals first, then every stop. */
export function pdfBlocks(file: ReportFile): PdfBlock[] {
  const { locale } = file
  const tx = (ar: string, en: string) => (locale === 'ar' ? ar : en)
  const table = (t: Table, share?: number): PdfBlock[] => {
    const shown = t.columns.map((c, i) => ({ ...c, i })).filter((c) => c.paper)
    return [{
      type: 'table', total: t.total, share, columns: shown.map((c): PdfColumn => ({ title: c.title, width: c.paper!, figure: c.figure })),
      rows: t.rows.map((row) => shown.map((c) => { const v = row[c.i]; return v === null || v === undefined ? '—' : c.hours && typeof v === 'number' ? hoursText(v, locale) : String(v) })),
    }]
  }
  const note = (text?: string): PdfBlock[] => (text ? [{ type: 'note', text }] : [])
  const none = tx('مفيش توقفات بالاختيارات دي.', 'No stops with these choices.')
  return [
    { type: 'title', text: file.title, sub: String(file.facts[0]![1]) },
    { type: 'facts', rows: [...file.facts.slice(1), ...file.notes].map(([t, v]) => [t, String(v)] as const) },
    ...file.summary.flatMap((t): PdfBlock[] => [{ type: 'heading', text: t.name }, ...table(t, 0.6), ...note(t.note)]),
    ...file.groups.filter((t) => t.rows.length).flatMap((t): PdfBlock[] => [{ type: 'heading', text: t.name }, ...note(t.note), ...table(t)]),
    ...file.kinds.flatMap((t): PdfBlock[] => [
      { type: 'heading', text: kindLabel(t.kind, locale), aside: `${stopCount(t.count, locale)} · ${hoursText(t.hours, locale)}`, color: KIND_STYLE[t.kind].color.slice(1) },
      ...note(t.note), ...(t.rows.length ? table(t) : note(none)),
    ]),
  ]
}

export async function pdfReport(file: ReportFile, fonts: { regular: Uint8Array; bold: Uint8Array }, made: Date): Promise<Uint8Array> {
  const ar = file.locale === 'ar'
  const stamp = made.toLocaleString('sv-SE', { timeZone: 'Africa/Cairo', dateStyle: 'short', timeStyle: 'short' })
  return makePdf({
    blocks: pdfBlocks(file), rtl: ar, title: `${file.title} ${file.period.fromDate} - ${file.period.toDate}`, foot: `${file.title} · ${ar ? 'اتعمل' : 'Made'} ${stamp}`,
    page: (n, of) => (ar ? `صفحة ${n} من ${of}` : `Page ${n} of ${of}`),
  }, { regular: new PdfFont(fonts.regular), bold: new PdfFont(fonts.bold) })
}
