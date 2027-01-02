// The three shifts of the day, as the admin set them, and where a moment falls in them.
export const SHIFTS = ['shift1', 'shift2', 'shift3'] as const
export type Shift = (typeof SHIFTS)[number]
export type ShiftTimes = Record<Shift, string>

const NAMES: Record<Shift, [string, string]> = {
  shift1: ['وردية الصبح', 'Morning shift'],
  shift2: ['وردية بعد الضهر', 'Afternoon shift'],
  shift3: ['وردية الليل', 'Night shift'],
}
export const shiftName = (shift: Shift, locale: 'ar' | 'en') => NAMES[shift][locale === 'ar' ? 0 : 1]
export const shiftHours = (shift: Shift, times: ShiftTimes) => `${times[shift]} - ${times[SHIFTS[(SHIFTS.indexOf(shift) + 1) % 3]!]}`

const minutesOf = (clock: string) => { const [h, m] = clock.split(':').map(Number); return (h ?? 0) * 60 + (m ?? 0) }
const addDays = (day: string, n: number) => { const d = new Date(`${day}T12:00:00Z`); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10) }

// One formatter for all: making one for every stop of a long report takes seconds.
const CAIRO = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Africa/Cairo', dateStyle: 'short', timeStyle: 'medium' })
/** Today's date and the minutes since midnight, on the factory's clock. */
function cairo(now: Date): { day: string; minutes: number } {
  const text = CAIRO.format(now)
  return { day: text.slice(0, 10), minutes: minutesOf(text.slice(11, 16)) }
}

/** The shift that is running now; before the first one starts it is still last night's. */
export function shiftNow(times: ShiftTimes, now = new Date()): Shift {
  const { minutes } = cairo(now)
  const byStart = [...SHIFTS].sort((a, b) => minutesOf(times[b]) - minutesOf(times[a]))
  return byStart.find((s) => minutesOf(times[s]) <= minutes) ?? byStart[0]!
}

/** The day on which this shift last began. */
export function lastDayOf(shift: Shift, times: ShiftTimes, now = new Date()): string {
  const { day, minutes } = cairo(now)
  return minutesOf(times[shift]) <= minutes ? day : addDays(day, -1)
}

/** The factory's clock on a day, as a moment. */
function at(day: string, minutes: number): Date {
  const utc = Date.parse(`${day}T00:00:00Z`) + minutes * 60_000
  // Cairo is two or three hours ahead; the right one is the one that reads back the same.
  for (const ahead of [2, 3]) {
    const moment = new Date(utc - ahead * 3_600_000)
    const seen = cairo(moment)
    if (Date.parse(`${seen.day}T00:00:00Z`) + seen.minutes * 60_000 === utc) return moment
  }
  return new Date(utc - 2 * 3_600_000)
}

/** Two clock times as moments; null unless both are inside the shift and in order. */
export function timesInShift(day: string, shift: Shift, from: string, to: string, times: ShiftTimes): { from: Date; to: Date } | null {
  const begin = minutesOf(times[shift])
  const length = (minutesOf(times[SHIFTS[(SHIFTS.indexOf(shift) + 1) % 3]!]) - begin + 1440) % 1440 || 1440
  const into = (minutesOf(from) - begin + 1440) % 1440
  const lasts = (minutesOf(to) - minutesOf(from) + 1440) % 1440
  if (!day || !lasts || into + lasts > length) return null
  const onDay = (minutes: number) => at(addDays(day, Math.floor(minutes / 1440)), minutes % 1440)
  return { from: onDay(begin + into), to: onDay(begin + into + lasts) }
}

/** "وردية الصبح · 2 يناير": what is known about a stop logged without clock times. */
export function shiftAndDay(shift: Shift, day: string, locale: 'ar' | 'en'): string {
  const date = new Intl.DateTimeFormat(locale === 'ar' ? 'ar-EG-u-nu-latn' : 'en-GB', { day: 'numeric', month: 'short', timeZone: 'UTC' }).format(new Date(`${day}T12:00:00Z`))
  return `${shiftName(shift, locale)} · ${date}`
}

/** 90 → "1 س 30 د". */
export function minutesText(minutes: number, locale: 'ar' | 'en'): string {
  const whole = Math.round(minutes)
  const [h, m] = [Math.floor(whole / 60), whole % 60]
  const ar = locale === 'ar'
  return [h ? `${h} ${ar ? 'س' : 'h'}` : '', m || !h ? `${m} ${ar ? 'د' : 'min'}` : ''].filter(Boolean).join(' ')
}
