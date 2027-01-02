// What the reader of the report picks: every choice narrows the stops, and all of them hold together.
// Inside one choice any of the picked values will do (this machine or that one).
import { shiftName, shiftNow, SHIFTS, type Shift, type ShiftTimes } from './shifts'
import { kindLabel, mergedHours, STOP_KINDS, type Period, type StopEvent, type StopKind } from './stopReport'
import { causeOf, shiftOf } from './stopSections'
import { departmentLabel } from './workOrders'

export const CHOICE_KEYS = ['dept', 'machine', 'kind', 'shift', 'reporter', 'person', 'fixed', 'cause', 'state'] as const
export type ChoiceKey = (typeof CHOICE_KEYS)[number]
export type Choices = Record<ChoiceKey, string[]> & { search: string }
export const noChoices = (): Choices => ({ dept: [], machine: [], kind: [], shift: [], reporter: [], person: [], fixed: [], cause: [], state: [], search: '' })

/** What a value is called, and what the clock says: everything the choices need to know about the page. */
export type ChoiceContext = {
  locale: 'ar' | 'en'; shifts: ShiftTimes; names: Readonly<Record<string, string>>
  /** The end of the period: a repair that ended after it is not yet one of its finished repairs. */
  until?: Date
}

/** Nobody is on record for it. */
export const NOBODY = '-'

const TITLES: Record<ChoiceKey, [string, string]> = {
  dept: ['القسم', 'Department'],
  machine: ['الماكينة', 'Machine'],
  kind: ['نوع التوقف', 'Type of stop'],
  shift: ['الوردية اللي بدأ فيها', 'Shift it began on'],
  reporter: ['المشغّل (اللي سجّل البلاغ)', 'Operator (who reported it)'],
  person: ['شخص الصيانة', 'Maintenance person'],
  fixed: ['الوردية اللي خلّصت الإصلاح', 'Shift that finished the repair'],
  cause: ['سبب التوقف الداخلي', 'Cause of an internal stop'],
  state: ['الحالة', 'State'],
}
export const choiceTitle = (key: ChoiceKey, locale: 'ar' | 'en') => TITLES[key][locale === 'ar' ? 0 : 1]

/** A fault that was repaired for good inside the period. One that is still on, was refused, or has nobody's name on it is not. */
export const wasRepaired = (e: StopEvent, ctx: Pick<ChoiceContext, 'until'>) => Boolean(e.repaired_at && e.people?.length && (!ctx.until || Date.parse(e.repaired_at) < ctx.until.getTime()))
/** The shift in which maintenance finished. */
export const fixedOn = (e: StopEvent, ctx: Pick<ChoiceContext, 'shifts' | 'until'>): Shift | null => (wasRepaired(e, ctx) ? shiftNow(ctx.shifts, new Date(e.repaired_at!)) : null)

/** Everyone from maintenance who was on a stop: who repaired it, then who helped. */
export const crewOf = (e: StopEvent): string[] => [...(e.people ?? []), ...(e.helpers ?? [])]

// A list of thousands is gone through again for every list on the page, so what a stop says is worked out once for each context.
type Facts = { values: Partial<Record<ChoiceKey, string[]>>; text?: string }
const worked = new WeakMap<ChoiceContext, WeakMap<StopEvent, Facts>>()
function factsOf(e: StopEvent, ctx: ChoiceContext): Facts {
  let all = worked.get(ctx)
  if (!all) worked.set(ctx, all = new WeakMap())
  let facts = all.get(e)
  if (!facts) all.set(e, facts = { values: {} })
  return facts
}

/** The values one stop has for a choice. A stop with two repairers is under both of them. */
export const valuesOf = (e: StopEvent, key: ChoiceKey, ctx: ChoiceContext): string[] => (factsOf(e, ctx).values[key] ??= readValues(e, key, ctx))
function readValues(e: StopEvent, key: ChoiceKey, ctx: ChoiceContext): string[] {
  switch (key) {
    case 'dept': return [e.department]
    case 'machine': return [e.machine_id]
    case 'kind': return [e.kind]
    case 'shift': return [shiftOf(e, ctx.shifts)]
    case 'reporter': return [e.reporter ?? NOBODY]
    case 'person': { const crew = crewOf(e); return crew.length ? crew : e.work_order_id ? [NOBODY] : [] }
    case 'fixed': { const shift = fixedOn(e, ctx); return shift ? [shift] : [] }
    case 'cause': return e.kind === 'internal' ? [e.title.trim() || NOBODY] : []
    case 'state': return [e.ended_at ? 'over' : 'on']
  }
}

const tx = (locale: 'ar' | 'en', ar: string, en: string) => (locale === 'ar' ? ar : en)
export const personName = (id: string, ctx: ChoiceContext, nobody: string) => (id === NOBODY ? nobody : ctx.names[id] ?? tx(ctx.locale, 'اسم مش متاح', 'Name not available'))

/** What a value is called on the page. `machines`: code and name by id. */
export function valueLabel(key: ChoiceKey, value: string, ctx: ChoiceContext, machines: Readonly<Record<string, string>>): string {
  const { locale } = ctx
  switch (key) {
    case 'dept': return departmentLabel(value, locale)
    case 'machine': return machines[value] ?? value
    case 'kind': return kindLabel(value as StopKind, locale)
    case 'shift': case 'fixed': return shiftName(value as Shift, locale)
    case 'reporter': return personName(value, ctx, tx(locale, 'مش متسجّل', 'Not recorded'))
    case 'person': return personName(value, ctx, tx(locale, 'من غير اسم من الصيانة', 'No maintenance name on it'))
    case 'cause': return value === NOBODY ? causeOf({ title: '' }, locale) : value
    case 'state': return value === 'on' ? tx(locale, 'لسه واقفة', 'Still stopped') : tx(locale, 'انتهى', 'Over')
  }
}

/** Letters that are written in more than one way are one letter to a search. */
export const searchable = (text: string) => text.toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f\u064b-\u0655\u0670\u0640]/g, '')
  .replace(/[أإآٱ]/g, 'ا').replace(/ى/g, 'ي').replace(/ة/g, 'ه').replace(/ؤ/g, 'و').replace(/ئ/g, 'ي')
  .replace(/[٠-٩]/g, (d) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)))

/** Every word of the search is somewhere in the stop: its order, machine, department, what happened, what was done, or who was on it. */
function found(e: StopEvent, words: readonly string[], ctx: ChoiceContext): boolean {
  if (!words.length) return true
  const text = factsOf(e, ctx).text ??= searchable([e.work_order_code ?? '', e.code, e.name, departmentLabel(e.department, 'ar'), departmentLabel(e.department, 'en'), e.title, e.cause, e.action_taken, e.technician,
    ...[e.reporter ?? '', ...crewOf(e)].map((id) => ctx.names[id] ?? '')].join('\n'))
  return words.every((w) => text.includes(w))
}
export const wordsOf = (search: string) => searchable(search).split(/\s+/).filter(Boolean)

/** The stops that fit every choice; `except` leaves one choice out, to count what else it could be. */
export function pickStops(events: readonly StopEvent[], choices: Choices, ctx: ChoiceContext, except?: ChoiceKey): StopEvent[] {
  const words = wordsOf(choices.search)
  const active = CHOICE_KEYS.filter((k) => k !== except && choices[k].length).map((k) => [k, new Set(choices[k])] as const)
  return events.filter((e) => active.every(([k, wanted]) => valuesOf(e, k, ctx).some((v) => wanted.has(v))) && found(e, words, ctx))
}

export type Option = { value: string; label: string; count: number }

/** What one choice could be, each with how many stops it would show next to the other choices. Values that would show none are left out,
 *  except those already picked and those in `always`. */
export function optionsOf(events: readonly StopEvent[], key: ChoiceKey, choices: Choices, ctx: ChoiceContext, machines: Readonly<Record<string, string>>, always: readonly string[] = []): Option[] {
  const counts = new Map<string, number>()
  for (const v of [...always, ...choices[key]]) counts.set(v, 0)
  for (const e of pickStops(events, choices, ctx, key)) for (const v of valuesOf(e, key, ctx)) counts.set(v, (counts.get(v) ?? 0) + 1)
  const order: readonly string[] | null = key === 'kind' ? STOP_KINDS.map((k) => k.key) : key === 'shift' || key === 'fixed' ? SHIFTS : key === 'state' ? ['on', 'over'] : null
  const list = [...counts].map(([value, count]) => ({ value, count, label: valueLabel(key, value, ctx, machines) }))
  return order ? list.sort((a, b) => order.indexOf(a.value) - order.indexOf(b.value))
    : list.sort((a, b) => Number(a.value === NOBODY) - Number(b.value === NOBODY) || a.label.localeCompare(b.label, ctx.locale, { numeric: true }))
}

/** Choices that the running share of a machine cannot be divided by. */
export const splitsTime = (c: Choices) => Boolean(c.shift.length || c.reporter.length || c.person.length || c.fixed.length || c.cause.length || c.state.length || c.search.trim())

/** Every choice in words, for the top of the page on paper and of the files. */
export function choicesInWords(choices: Choices, ctx: ChoiceContext, machines: Readonly<Record<string, string>>): { key: ChoiceKey | 'search'; title: string; values: string[] }[] {
  const picked: { key: ChoiceKey | 'search'; title: string; values: string[] }[] = CHOICE_KEYS.filter((k) => choices[k].length)
    .map((key) => ({ key, title: choiceTitle(key, ctx.locale), values: choices[key].map((v) => valueLabel(key, v, ctx, machines)) }))
  if (choices.search.trim()) picked.push({ key: 'search', title: tx(ctx.locale, 'كلمة البحث', 'Search'), values: [choices.search.trim()] })
  return picked
}

export type GroupKey = 'machine' | 'shift' | 'reporter' | 'person'
export type StopGroupRow = {
  value: string
  label: string
  /** Stops that began with them, or that they were on. */
  count: number
  hours: number
  kinds: Partial<Record<StopKind, number>>
  /** Repairs that were over by the end of the period: of a person those he was on, of a shift those that ended on it. */
  finished: number
  /** Hours of repair: of a person his own, of a shift those of the repairs it finished. Null when nobody recorded any. */
  repair: number | null
  /** Repairs whose hours nobody recorded, left out of `repair`. */
  unknown: number
  /** Of a person: how many of them he was a helper on. */
  helped: number
}

/** The stops that fit every choice, added up by machine, shift, operator or maintenance person; the one with most hours first, the shifts in the order of the day.
 *  A shift or a person that was picked is the only one in its table, with everything it began and everything it finished. */
export function stopTotals(all: readonly StopEvent[], choices: Choices, by: GroupKey, period: Pick<Period, 'from' | 'to'>, ctx: ChoiceContext, machines: Readonly<Record<string, string>>): StopGroupRow[] {
  const gather = (events: readonly StopEvent[], key: ChoiceKey) => {
    const groups = new Map<string, StopEvent[]>()
    for (const e of events) for (const v of valuesOf(e, key, ctx)) { const own = groups.get(v); if (own) own.push(e); else groups.set(v, [e]) }
    return groups
  }
  const groups = gather(pickStops(all, choices, ctx, by === 'shift' ? 'fixed' : undefined), by)
  const ended = by === 'shift' ? gather(pickStops(all, choices, ctx, 'shift'), 'fixed') : null
  const only = new Set(by === 'person' ? choices.person : by === 'shift' ? [...choices.shift, ...choices.fixed] : [])
  const values = [...new Set([...groups.keys(), ...(ended?.keys() ?? [])])].filter((v) => !only.size || only.has(v))
  const rows = values.map((value): StopGroupRow => {
    const own = groups.get(value) ?? []
    const kinds: Partial<Record<StopKind, number>> = {}
    for (const e of own) kinds[e.kind] = (kinds[e.kind] ?? 0) + 1
    // A helper's hours are not written anywhere, so only the repairer's count.
    const repairs = ended ? ended.get(value) ?? [] : own.filter((e) => e.people?.length && (by !== 'person' || e.people.includes(value)))
    // With people picked the hours are theirs, not those of everyone who was on the fault with them; a helper's are not recorded.
    const whose = by === 'person' ? [value] : choices.person
    const hours = repairs.map((e) => {
      if (!whose.length) return e.repair_hours ?? null
      const own = whose.filter((id) => e.people!.includes(id)).map((id) => e.people_hours?.[e.people!.indexOf(id)] ?? null)
      return own.every((h) => h === null) ? null : own.reduce<number>((sum, h) => sum + (h ?? 0), 0)
    })
    const known = hours.filter((h) => h !== null)
    return {
      value, label: valueLabel(by, value, ctx, machines), count: own.length, hours: mergedHours(own, period.from, period.to), kinds,
      finished: (ended ? repairs : own).filter((e) => wasRepaired(e, ctx)).length,
      repair: known.length || (ended && !repairs.length) ? known.reduce((sum, h) => sum + h, 0) : null,
      unknown: repairs.filter((e, i) => hours[i] === null && wasRepaired(e, ctx)).length,
      helped: by === 'person' ? own.filter((e) => (e.helpers ?? []).includes(value)).length : 0,
    }
  })
  return by === 'shift' ? rows.sort((a, b) => SHIFTS.indexOf(a.value as Shift) - SHIFTS.indexOf(b.value as Shift))
    : rows.sort((a, b) => Number(a.value === NOBODY) - Number(b.value === NOBODY) || (by === 'person' ? (b.repair ?? 0) - (a.repair ?? 0) : 0) || b.hours - a.hours || b.count - a.count)
}

/** The repairers and then the helpers, by name. */
export function crewText(e: StopEvent, ctx: ChoiceContext): string {
  const join = (ids: readonly string[]) => ids.map((id) => personName(id, ctx, '')).join(ctx.locale === 'ar' ? '، ' : ', ')
  const helpers = e.helpers?.length ? `${tx(ctx.locale, 'مساعد', 'helper')}: ${join(e.helpers)}` : ''
  return [join(e.people ?? []), helpers && (e.people?.length ? `(${helpers})` : helpers)].filter(Boolean).join(' ')
}

export type TotalsColumn = {
  title: string
  /** Hours are shown as a duration on the page, and as a number in Excel. */
  hours?: boolean
  /** Null: nobody recorded it, which is not the same as none. */
  value: (row: StopGroupRow) => number | null
  /** The columns that stay on a narrow screen. */
  main?: boolean
  /** Its stops can be opened by this choice. */
  opens?: ChoiceKey
}

/** What each of the tables says about its rows. `kinds`: the types that are in the report. `unknown`: some repairs have no recorded hours. */
export function totalsColumns(by: GroupKey, kinds: readonly StopKind[], locale: 'ar' | 'en', unknown = false): TotalsColumn[] {
  const t = (ar: string, en: string) => tx(locale, ar, en)
  const perKind = (list: readonly StopKind[]): TotalsColumn[] => (list.length > 1 ? list.map((k) => ({ title: kindLabel(k, locale), value: (row) => row.kinds[k] ?? 0 })) : [])
  const noHours: TotalsColumn[] = unknown ? [{ title: t('منها من غير وقت شغل مسجّل', 'Of them with no recorded hours'), value: (row) => row.unknown }] : []
  if (by === 'person') {
    return [
      { title: t('أعطال كان عليها', 'Faults they were on'), value: (row) => row.count },
      { title: t('منها خلصت في الفترة', 'Of them finished in the period'), value: (row) => row.finished },
      { title: t('ساعات شغله في الإصلاح', 'Their hours of repair'), hours: true, main: true, value: (row) => row.repair },
      ...noHours,
      ...perKind(kinds.filter((k) => k !== 'internal')),
      { title: t('كان مساعد في', 'Helper on'), value: (row) => row.helped },
    ]
  }
  if (by === 'shift') {
    return [
      { title: t('توقفات بدأت فيها', 'Stops that began'), main: true, opens: 'shift', value: (row) => row.count },
      { title: t('ساعات وقوفها', 'Their stopped hours'), hours: true, value: (row) => row.hours },
      ...perKind(kinds),
      { title: t('أعطال خلّصتها', 'Repairs it finished'), main: true, opens: 'fixed', value: (row) => row.finished },
      { title: t('ساعات إصلاحها', 'Their hours of repair'), hours: true, value: (row) => row.repair },
      ...noHours,
    ]
  }
  return [
    { title: by === 'reporter' ? t('توقفات سجّلها', 'Stops they reported') : t('عدد التوقفات', 'Stops'), value: (row) => row.count },
    { title: t('ساعات الوقوف', 'Stopped hours'), hours: true, main: true, value: (row) => row.hours },
    ...perKind(kinds),
  ]
}

/** What the numbers of a table mean, where they can be read in two ways. */
export function totalsNote(by: GroupKey, locale: 'ar' | 'en'): string {
  const t = (ar: string, en: string) => tx(locale, ar, en)
  if (by === 'person') return t('ساعات الشغل هي الوقت اللي العطل كان معاه وتحت الإصلاح، من غير انتظار قطع الغيار، ولو كان على عطلين في نفس الوقت بيتجمعوا. المساعد بيتعدّ في العطل من غير ساعات، لأن وقته مش بيتسجّل. الشغل والماكينة شغالة جزئي مش محسوب. علامة «—» يعني محدش سجّل وقته.',
    'Hours are the time the fault was theirs and being repaired, without the wait for parts; two faults at the same time are added up. A helper is counted on the fault without hours, as theirs are not recorded. Work while the machine ran in part is not in it. "—" means nobody recorded the time.')
  if (by === 'shift') return t('العطل بيتعدّ على الوردية اللي بدأ فيها، وإصلاحه على الوردية اللي خلّصته حتى لو بدأ قبلها، فكل وردية هنا بكل اللي بدأ فيها وكل اللي خلّصته. اللي رجع يشتغل جزئي بيتعدّ لما إصلاحه يخلص. الأعطال محسوبة بمواعيد الورديات الحالية.', 'A stop is counted on the shift it began on, its repair on the shift that finished it, even one that began before: each shift with all that began on it and all it finished. A machine that ran in part is counted once its repair is finished. Faults go by today\'s shift times.')
  if (by === 'reporter') return t('المشغّل هنا هو اللي سجّل البلاغ أو التوقف بحسابه.', 'The operator here is whoever reported or logged the stop with their account.')
  return ''
}
