import type { Board, EveryUnit, Plan, PlanItem, ScheduleLine } from '../api/pm'

export const dayDiff = (from: string, to: string) => Math.round((Date.parse(to) - Date.parse(from)) / 864e5)

const UNIT: Record<EveryUnit, { one: string; two: string; few: string; many: string; en: string }> = {
  day: { one: 'كل يوم', two: 'كل يومين', few: 'أيام', many: 'يوم', en: 'day' },
  week: { one: 'كل أسبوع', two: 'كل أسبوعين', few: 'أسابيع', many: 'أسبوع', en: 'week' },
  month: { one: 'كل شهر', two: 'كل شهرين', few: 'شهور', many: 'شهر', en: 'month' },
}
/** "every 2 weeks, or every 500 running hours" the way people say it. */
export function everyText(p: Pick<Plan, 'every_count' | 'every_unit' | 'run_hours'>, ar: boolean): string {
  const n = p.every_count
  const u = UNIT[p.every_unit]
  const date = !n ? '' : ar ? (n === 1 ? u.one : n === 2 ? u.two : `كل ${n} ${n <= 10 ? u.few : u.many}`) : n === 1 ? `every ${u.en}` : `every ${n} ${u.en}s`
  const hours = !p.run_hours ? '' : ar ? `كل ${Number(p.run_hours)} ساعة تشغيل` : `every ${Number(p.run_hours)} running hours`
  return [date, hours].filter(Boolean).join(ar ? ' أو ' : ' or ')
}

export function dueText(due: string, today: string, ar: boolean): string {
  const d = dayDiff(today, due)
  if (d === 0) return ar ? 'النهارده' : 'today'
  if (d === 1) return ar ? 'بكرة' : 'tomorrow'
  if (d < 0) return ar ? `متأخر ${-d} يوم` : `${-d} days late`
  return ar ? `بعد ${d} يوم` : `in ${d} days`
}

export type Bucket = 'late' | 'week' | 'month' | 'later'
/** A plan by running hours only has a date far away; it is due when its hours are near. */
export function bucketOf(line: ScheduleLine, plan: Plan | undefined, today: string): Bucket {
  const d = dayDiff(today, line.due)
  if (d < 0) return 'late'
  if (d <= 7) return 'week'
  if (plan?.run_hours && line.run_hours !== null && line.run_hours >= plan.run_hours * 0.9) return 'week'
  return d <= 30 ? 'month' : 'later'
}

export const isoDay = (d: Date) => d.toISOString().slice(0, 10)
export const addDays = (day: string, n: number) => isoDay(new Date(Date.parse(day) + n * 864e5))
/** The same step the database takes: 31 January and one month is the last day of February. */
export function addEvery(day: string, count: number, unit: EveryUnit): string {
  if (unit !== 'month') return addDays(day, count * (unit === 'week' ? 7 : 1))
  const [y, m, d] = day.split('-').map(Number) as [number, number, number]
  const last = new Date(Date.UTC(y, m - 1 + count + 1, 0)).getUTCDate()
  return isoDay(new Date(Date.UTC(y, m - 1 + count, Math.min(d, last))))
}

export type MarkKind = 'late' | 'order' | 'due' | 'expected' | 'done'
export type Mark = { day: string; kind: MarkKind }
/** What to draw for one machine between two days: the last time it was done, the date it is due,
 *  and the dates expected after that if nobody changes anything. */
export function marksOf(line: ScheduleLine, plan: Plan | undefined, today: string, from: string, to: string): Mark[] {
  if (!plan) return []
  const marks: Mark[] = []
  if (line.done_at) marks.push({ day: line.done_at.slice(0, 10), kind: 'done' })
  // By running hours alone there is no date to draw.
  if (plan.every_count) {
    const late = line.due < today
    marks.push({ day: line.due, kind: late ? 'late' : line.order ? 'order' : 'due' })
    const base = late && plan.from_completion ? today : line.due
    for (let k = 1; k <= 400; k++) {
      const day = addEvery(base, k * plan.every_count, plan.every_unit)
      if (day > to) break
      if (day > today) marks.push({ day, kind: 'expected' })
    }
  }
  return marks.filter((m) => m.day >= from && m.day <= to)
}

/** Parts the shelf cannot give for this plan. */
export const missingParts = (plan: Plan | undefined) => (plan?.parts ?? []).filter((p) => Number(p.on_hand) < Number(p.quantity))
export const onTime = (done: Board['done']) => (done.due > 0 ? Math.round((done.on_time / done.due) * 100) : null)

/** One check per line, pasted from a sheet of paper or Excel. "Temperature 20-80 C" becomes a number with limits. */
export function readChecks(text: string): PlanItem[] {
  return text.split(/\r?\n/).map((l) => l.replace(/^[\s\-•*\d.)]+(?=\D)/, '').trim()).filter(Boolean).slice(0, 100).map((line) => {
    const range = line.match(/^(.*?)[\s:،(]*(-?\d+(?:\.\d+)?)\s*(?:-|–|لـ|الى|إلى|to)\s*(-?\d+(?:\.\d+)?)\s*([^\d\s()]{0,8})\)?$/)
    if (range && range[1]!.trim()) return { label: range[1]!.trim(), type: 'numeric', unit: range[4] || null, min: Number(range[2]), max: Number(range[3]), required: true }
    return { label: line, type: 'pass_fail', unit: null, min: null, max: null, required: true }
  })
}

export type Starter = { key: string; ar: string; en: string; every: [number, EveryUnit]; checks: string[] }
// Starting points for cable machines. Everything is a yes/no check on purpose: the limits
// belong to each machine's manual, so the engineer adds them.
export const STARTERS: Starter[] = [
  { key: 'any', ar: 'أي ماكينة', en: 'Any machine', every: [1, 'week'], checks: ['زرار الطوارئ والأغطية شغالين', 'صوت أو اهتزاز مش طبيعي', 'حرارة المواتير طبيعية', 'مستوى زيت الجيربوكس', 'تسريب زيت أو مياه أو هواء', 'حالة السيور والجنازير وشدها', 'مسامير وتثبيت', 'نضافة الماكينة'] },
  { key: 'draw', ar: 'ماكينة سحب', en: 'Drawing', every: [1, 'week'], checks: ['حالة الكابستان والبكر', 'مستوى ونضافة محلول السحب', 'فلتر المحلول', 'مياه التبريد شغالة', 'حالة الدايات والحوامل', 'مستوى زيت الجيربوكس', 'حالة السيور وشدها', 'حساس قطع السلك بيقف الماكينة'] },
  { key: 'strand', ar: 'جدل وتضفير', en: 'Stranding and bunching', every: [2, 'week'], checks: ['تشحيم الرولمان بلي', 'قفل البكرات سليم', 'فرامل البكرات', 'حساس قطع السلك بيقف الماكينة', 'حالة الجنازير والتروس', 'أغطية الأمان مقفولة وحساساتها شغالة', 'اهتزاز على السرعة العالية'] },
  { key: 'extrude', ar: 'بثق وعزل', en: 'Extrusion', every: [2, 'week'], checks: ['كل السخانات بتسخن', 'قراءة الترموكوبل مظبوطة', 'مراوح تبريد الماسورة', 'مستوى زيت الجيربوكس', 'حوض التبريد وطلمبته', 'جهاز اختبار الشرر', 'جهاز قياس القطر', 'نضافة القمع والمجفف'] },
  { key: 'rewind', ar: 'لف وإعادة لف', en: 'Rewinding', every: [1, 'month'], checks: ['الفرامل بتوقف في الوقت المظبوط', 'التوزيع بيتحرك صح', 'عداد الأمتار مظبوط', 'حالة السيور وشدها', 'تشحيم الأعمدة', 'رافعة البكرات'] },
  { key: 'electric', ar: 'لوحات الكهرباء', en: 'Electrical panels', every: [1, 'month'], checks: ['شد الأطراف والمسامير', 'أثر سخونة أو حرق', 'فلاتر ومراوح اللوحة', 'لمبات البيان', 'الأرضي متوصل', 'نضافة اللوحة من التراب', 'عزل الكابلات'] },
]
export const startersChecks = (s: Starter): PlanItem[] => s.checks.map((label) => ({ label, type: 'pass_fail', unit: null, min: null, max: null, required: true }))
