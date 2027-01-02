// The report divided by type: each type of stop with its own count, hours and stops.
import { shiftName, shiftNow, SHIFTS, type Shift, type ShiftTimes } from './shifts'
import { mergedHours, seesInternalStops, STOP_KINDS, type Period, type StopEvent, type StopKind } from './stopReport'

/** How much of the internal stops the server shows this person: all of them, their own departments', or none. */
export type InternalView = 'all' | 'some' | 'none'
export function internalView(role: string, shownDepartments: readonly string[], ownDepartments: readonly string[]): InternalView {
  if (seesInternalStops(role, false)) return 'all'
  const own = seesInternalStops(role) ? shownDepartments.filter((d) => ownDepartments.includes(d)) : []
  return !own.length ? 'none' : own.length < shownDepartments.length ? 'some' : 'all'
}

export type StopSection = { kind: StopKind; ar: string; en: string; events: StopEvent[]; hours: number }

/** Mechanical and electrical always, internal stops for whoever is shown them; the other types only when there are some. */
export function stopSections(events: readonly StopEvent[], period: Pick<Period, 'from' | 'to'>, internal: InternalView): StopSection[] {
  return STOP_KINDS.map(({ key, ar, en }) => {
    const own = events.filter((e) => e.kind === key)
    return { kind: key, ar, en, events: own, hours: mergedHours(own, period.from, period.to) }
  }).filter((s) => s.events.length || s.kind === 'mechanical' || s.kind === 'electrical' || (s.kind === 'internal' && internal !== 'none'))
}

export type StopGroup = { label: string; count: number; hours: number }

/** What the internal stops were for, the one that took longest first. */
export function internalCauses(events: readonly StopEvent[], period: Pick<Period, 'from' | 'to'>, locale: 'ar' | 'en'): StopGroup[] {
  const groups = new Map<string, StopEvent[]>()
  for (const e of events) {
    const cause = e.title.trim() || (locale === 'ar' ? 'من غير سبب' : 'No cause given')
    groups.set(cause, [...(groups.get(cause) ?? []), e])
  }
  return [...groups].map(([label, own]) => ({ label, count: own.length, hours: mergedHours(own, period.from, period.to) }))
    .sort((a, b) => b.hours - a.hours || b.count - a.count)
}

/** The shift a stop was logged on, or the one its clock time falls in. */
export const shiftOf = (event: StopEvent, times: ShiftTimes): Shift => event.shift ?? shiftNow(times, new Date(event.started_at))

/** The internal stops of each shift, in the order of the day; shifts without any are left out. */
export function internalShifts(events: readonly StopEvent[], period: Pick<Period, 'from' | 'to'>, times: ShiftTimes, locale: 'ar' | 'en'): StopGroup[] {
  return SHIFTS.map((shift) => {
    const own = events.filter((e) => shiftOf(e, times) === shift)
    return { label: shiftName(shift, locale), count: own.length, hours: mergedHours(own, period.from, period.to) }
  }).filter((g) => g.count)
}

/** "توقف واحد", "توقفين", "5 توقفات", "12 توقف". */
export function stopCount(n: number, locale: 'ar' | 'en'): string {
  if (locale === 'en') return `${n} ${n === 1 ? 'stop' : 'stops'}`
  return n === 1 ? 'توقف واحد' : n === 2 ? 'توقفين' : n >= 3 && n <= 10 ? `${n} توقفات` : `${n} توقف`
}
