// Role-based guided tour for the web dashboard (driver.js). The step content
// lives here (pure + unit-tested); `startTour` only renders it.
import type { Locale } from '../stores/locale'

/** `data-tour` attributes that exist in AppShell (always mounted) or on the dashboard. */
export const KNOWN_TOUR_TARGETS = [
  'kpis', 'reliability', 'nav-plant-floor', 'nav-work-orders', 'nav-pm', 'nav-downtime',
  'nav-support', 'nav-admin-inbox', 'nav-tv', 'tour-replay',
] as const
export type TourTarget = (typeof KNOWN_TOUR_TARGETS)[number]

export type TourStep = { target: TourTarget; title: string; description: string }

type Copy = { title: [string, string]; body: [string, string] } // [ar, en]
const COPY: Record<TourTarget, Copy> = {
  kpis: {
    title: ['لوحة الأرقام', 'Key numbers'],
    body: ['أول ما تدخل: أوامر الشغل المفتوحة والمتأخرة، الصيانة الوقائية المستحقة هذا الأسبوع، والمكتمل هذا الشهر.', 'Right after login: open and overdue work orders, preventive maintenance due this week, and what was completed this month.'],
  },
  reliability: {
    title: ['MTBF و MTTR', 'MTBF & MTTR'],
    body: ['كم مرة تتعطل كل ماكينة وكل خط، وكم يستغرق الإصلاح. تنبيه أحمر لو نفس العطل اتكرر 3 مرات في 30 يومًا.', 'How often each machine and line fails and how long repairs take. A red alert appears when the same failure repeats 3 times in 30 days.'],
  },
  'nav-plant-floor': {
    title: ['أرضية المصنع', 'Plant floor'],
    body: ['حالة كل ماكينة لحظة بلحظة: شغالة، تحت الصيانة أو واقفة، مع مدة التوقف.', 'Live status of every machine — running, under maintenance or stopped — with how long it has been down.'],
  },
  'nav-work-orders': {
    title: ['أوامر الشغل', 'Work orders'],
    body: ['اعرضها كقائمة أو جدول أو لوحة حسب الحالة أو تقويم حسب تاريخ الاستحقاق. من اللوحة تقدر تُسند فني أو تعتمد أو ترفض الإصلاح.', 'View them as a list, table, board by status or calendar by due date. From the board you can assign a technician, approve or reject a repair.'],
  },
  'nav-pm': {
    title: ['الصيانة الوقائية', 'Preventive maintenance'],
    body: ['قوالب الفحص بحدود رقمية (مثل حرارة 20–50 °C)، وزر توليد أوامر الصيانة المستحقة.', 'Inspection templates with numeric limits (e.g. 20–50 °C) and a button that generates the PM work orders that are due.'],
  },
  'nav-downtime': {
    title: ['سجل التوقفات', 'Downtime log'],
    body: ['سجّل توقف الخط وسببه، وتابع التوقفات النشطة ودقائق التوقف اليوم.', 'Record a line stoppage and its cause, and follow active stops and today’s downtime minutes.'],
  },
  'nav-support': {
    title: ['الدعم والشكاوى', 'Support & complaints'],
    body: ['ابعت رسالة أو شكوى لمدير النظام وتابع الرد عليها من هنا.', 'Send a message or a complaint to the system admin and follow the reply here.'],
  },
  'nav-admin-inbox': {
    title: ['صندوق الرسائل', 'Admin inbox'],
    body: ['كل رسائل وشكاوى المستخدمين في مكان واحد: رد، وغيّر الحالة إلى قيد المراجعة أو تم الحل.', 'Every user message and complaint in one place: reply and move it to in review or resolved.'],
  },
  'nav-tv': {
    title: ['شاشة العرض', 'TV screen'],
    body: ['افتحها على شاشة كبيرة في قاعة الصيانة: صف لكل خط إنتاج وكروت ملوّنة تتحدث لوحدها.', 'Open it on a big screen in the maintenance hall: one row per production line with colour-coded cards that update themselves.'],
  },
  'tour-replay': {
    title: ['إعادة الجولة', 'Replay the tour'],
    body: ['تقدر تعيد هذه الجولة في أي وقت من هذا الزر.', 'You can replay this tour at any time from this button.'],
  },
}

const TOURS: Record<'manager' | 'admin' | 'maintenance' | 'production', TourTarget[]> = {
  admin: ['kpis', 'reliability', 'nav-work-orders', 'nav-tv', 'nav-admin-inbox', 'tour-replay'],
  manager: ['kpis', 'reliability', 'nav-plant-floor', 'nav-work-orders', 'nav-tv', 'tour-replay'],
  maintenance: ['kpis', 'nav-plant-floor', 'nav-work-orders', 'nav-pm', 'reliability', 'tour-replay'],
  production: ['kpis', 'nav-plant-floor', 'nav-work-orders', 'nav-downtime', 'nav-support', 'tour-replay'],
}

function tourFor(role: string): TourTarget[] {
  const r = role.toUpperCase()
  if (r === 'ADMIN') return TOURS.admin
  if (r === 'PLANT_MANAGER') return TOURS.manager
  if (r === 'PRODUCTION_SUPERVISOR') return TOURS.production
  return TOURS.maintenance // MAINTENANCE_SUPERVISOR, SUPERVISOR and anything else with web access
}

export function tourStepsFor(role: string, locale: Locale): TourStep[] {
  const i = locale === 'ar' ? 0 : 1
  return tourFor(role).map((target) => ({ target, title: COPY[target].title[i], description: COPY[target].body[i] }))
}

const doneKey = (userId: string) => `cmms-tour-done:${userId}`

/** First login on this browser for this user → show the tour once. */
export function shouldAutoStart(userId: string | null | undefined): boolean {
  if (!userId) return false
  try { return globalThis.localStorage?.getItem(doneKey(userId)) !== '1' } catch { return false }
}

export function markTourDone(userId: string | null | undefined) {
  if (!userId) return
  try { globalThis.localStorage?.setItem(doneKey(userId), '1') } catch { /* storage blocked: tour may show again, harmless */ }
}

/** Renders the tour with driver.js (loaded lazily so it is not in the main bundle). */
export async function startTour(role: string, locale: Locale, onDone?: () => void) {
  const [{ driver }] = await Promise.all([import('driver.js'), import('driver.js/dist/driver.css')])
  const rtl = locale === 'ar'
  const steps = tourStepsFor(role, locale)
    .filter((step) => document.querySelector(`[data-tour="${step.target}"]`)) // skip anything not on screen
    .map((step) => ({
      element: `[data-tour="${step.target}"]`,
      popover: { title: step.title, description: step.description },
    }))
  if (!steps.length) return
  const tour = driver({
    showProgress: true,
    progressText: rtl ? '{{current}} من {{total}}' : '{{current}} of {{total}}',
    nextBtnText: rtl ? 'التالي' : 'Next',
    prevBtnText: rtl ? 'السابق' : 'Back',
    doneBtnText: rtl ? 'إنهاء' : 'Done',
    popoverClass: rtl ? 'cmms-tour cmms-tour-rtl' : 'cmms-tour',
    steps,
    onDestroyed: () => onDone?.(),
  })
  tour.drive()
}
