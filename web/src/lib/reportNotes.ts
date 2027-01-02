// What the report says about itself: what is not in it, and how its hours are counted.
import type { InternalView } from './stopSections'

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
