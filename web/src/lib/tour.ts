// Role-based guided tour for the web dashboard (driver.js). The step content
// lives here (pure + unit-tested); `startTour` only renders it.
import type { Locale } from '../stores/locale'

/** `data-tour` attributes that exist in AppShell (always mounted) or on the dashboard. */
export const KNOWN_TOUR_TARGETS = [
  'kpis', 'open-breakdowns', 'nav-plant-floor', 'nav-work-orders', 'nav-pm', 'nav-work-orders-new', 'nav-reports-machines',
  'nav-support', 'nav-admin', 'nav-tv', 'tour-replay',
] as const
export type TourTarget = (typeof KNOWN_TOUR_TARGETS)[number]

export type TourStep = { target: TourTarget; title: string; description: string }

type Copy = { title: [string, string]; body: [string, string] } // [ar, en]
const COPY: Record<TourTarget, Copy> = {
  kpis: {
    title: ['الأعطال في أربع أرقام', 'Breakdowns in four numbers'],
    body: ['بلاغات جديدة، شغالين عليها، خلصت ومستنية تتقفل، ومتأخرة. اضغط على أي رقم يفتحلك بلاغاته.', 'New, being worked on, waiting to be closed, and overdue. Click a number to open its reports.'],
  },
  'open-breakdowns': {
    title: ['أعطال محتاجة شغل', 'Breakdowns to work on'],
    body: ['الأهم فوق، وتقدر تشوف الميكانيكا أو الكهرباء لوحدها. اضغط على العطل يفتح بلاغه.', 'Most urgent first, with mechanical or electrical on their own. Click a line to open its report.'],
  },
  'nav-plant-floor': {
    title: ['أرضية المصنع', 'Plant floor'],
    body: ['حالة كل ماكينة لحظة بلحظة: شغالة، تحت الصيانة أو واقفة، مع مدة التوقف.', 'Live status of every machine — running, under maintenance or stopped — with how long it has been down.'],
  },
  'nav-work-orders': {
    title: ['أوامر الصيانة', 'Work orders'],
    body: ['اعرضها كقائمة أو جدول أو لوحة حسب الحالة أو تقويم حسب تاريخ الاستحقاق. من اللوحة تقدر تُسند فني أو تعتمد أو ترفض الإصلاح.', 'View them as a list, table, board by status or calendar by due date. From the board you can assign a technician, approve or reject a repair.'],
  },
  'nav-pm': {
    title: ['الصيانة الوقائية', 'Preventive maintenance'],
    body: ['قوالب الفحص بحدود رقمية (مثل حرارة 20–50 °C)، وزر توليد أوامر الصيانة المستحقة.', 'Inspection templates with numeric limits (e.g. 20–50 °C) and a button that generates the PM work orders that are due.'],
  },
  'nav-work-orders-new': {
    title: ['تسجيل بلاغ عطل', 'Report a breakdown'],
    body: ['اختار الماكينة ونوع العطل وابعت. البلاغ بيوصل للصيانة على طول.', 'Choose the machine and the breakdown type, then send. Maintenance gets it right away.'],
  },
  'nav-reports-machines': {
    title: ['التقرير', 'Report'],
    body: ['أعطال أي فترة بالميكانيكا والكهرباء والتوقفات الداخلية، وتقدر تنزلها Excel أو تطبعها.', 'Any period’s mechanical, electrical and internal stops, ready to export to Excel or print.'],
  },
  'nav-support': {
    title: ['الدعم والشكاوى', 'Support & complaints'],
    body: ['ابعت رسالة أو شكوى لمدير النظام وتابع الرد عليها من هنا.', 'Send a message or a complaint to the system admin and follow the reply here.'],
  },
  'nav-admin': {
    title: ['صفحة الأدمن', 'Admin'],
    body: ['كل حاجة في السيستم بتتظبط من هنا: الناس والصلاحيات، الماكينات، مسار البلاغات والطلبات، والإيميل اليومي.', 'Everything is set up here: people and permissions, machines, the path of reports and requests, and the daily e-mail.'],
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
  admin: ['kpis', 'open-breakdowns', 'nav-work-orders', 'nav-tv', 'nav-admin', 'tour-replay'],
  manager: ['kpis', 'open-breakdowns', 'nav-plant-floor', 'nav-reports-machines', 'nav-tv', 'tour-replay'],
  maintenance: ['kpis', 'open-breakdowns', 'nav-plant-floor', 'nav-work-orders', 'nav-pm', 'tour-replay'],
  production: ['kpis', 'nav-work-orders-new', 'nav-plant-floor', 'nav-work-orders', 'nav-reports-machines', 'tour-replay'],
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

/** Renders the tour with driver.js (loaded lazily so it is not in the main bundle). */
export async function startTour(role: string, locale: Locale) {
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
  })
  tour.drive()
}
