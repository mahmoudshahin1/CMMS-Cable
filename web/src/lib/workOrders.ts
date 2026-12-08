import { supabase } from '../api/supabase'
import { isProductionScoped, MAINTENANCE_LEAD_ROLES, TECHNICIAN_ROLES, WORK_ORDER_CLOSE_ROLES } from './roles'
import { useLocaleStore } from '../stores/locale'

export type Technician = {
  id: string
  full_name: string
  specialty: string | null
  department: string | null
  role?: string | null
}

export type FailureCodeOption = {
  code: string
  name_ar: string
  name_en: string
  category: string
}

export const FAILURE_CATEGORIES = [
  'mechanical',
  'electrical',
  'hydraulic',
  'pneumatic',
  'process',
  'other',
] as const

type VersionedWorkOrder = { id: string; version: number }

function requireSupabase() {
  if (!supabase) throw new Error(useLocaleStore().t('workOrders.supabaseMissing'))
  return supabase
}

export async function fetchTechnicians(): Promise<Technician[]> {
  const client = requireSupabase()
  // Only active technicians & maintenance leads can be assigned.
  const { data, error } = await client
    .from('user_profiles')
    .select('id, full_name, specialty, department, role')
    .in('role', [...TECHNICIAN_ROLES, ...MAINTENANCE_LEAD_ROLES])
    .eq('is_active', true)
    .order('full_name')

  if (error) throw error
  return (data ?? []) as Technician[]
}

export async function fetchFailureCodes(): Promise<FailureCodeOption[]> {
  const client = requireSupabase()
  const { data, error } = await client
    .from('failure_codes')
    .select('code, name_ar, name_en, category')
    .eq('is_active', true)
    .order('code')
  if (error) throw error
  return (data ?? []) as FailureCodeOption[]
}

export async function startWorkOrder(order: VersionedWorkOrder) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_start_work_order', {
    p_command_id: crypto.randomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
  })
  if (error) throw error
}

export async function setPendingParts(order: VersionedWorkOrder, note: string) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_set_pending_parts', {
    p_command_id: crypto.randomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
    p_note: note.trim(),
  })
  if (error) throw error
}

export async function resumeWorkOrder(order: VersionedWorkOrder) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_resume_work_order', {
    p_command_id: crypto.randomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
  })
  if (error) throw error
}

export async function completeWorkOrder(
  order: VersionedWorkOrder,
  payload: {
    rootCause: string
    actionsTaken: string
    failureCode: string | null
    downtimeMinutes: number | null
    failureCategories: string[]
  },
) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_complete_work_order', {
    p_command_id: crypto.randomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
    p_root_cause: payload.rootCause.trim(),
    p_actions_taken: payload.actionsTaken.trim(),
    p_repair_steps: [],
    p_repair_voice_url: null,
    p_failure_code: payload.failureCode || null,
    p_downtime_minutes: payload.downtimeMinutes,
    p_failure_categories: payload.failureCategories.length ? payload.failureCategories : null,
  })
  if (error) throw error
}

export async function assignWorkOrder(order: VersionedWorkOrder, technicianId: string) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_assign_work_order', {
    p_command_id: crypto.randomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
    p_technician_id: technicianId,
  })
  if (error) throw error
}

export async function closeWorkOrder(order: VersionedWorkOrder, comments: string) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_close_work_order', {
    p_command_id: crypto.randomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
    p_comments: comments.trim() || null,
  })
  if (error) throw error
}

export async function rejectCompletion(order: VersionedWorkOrder, reason: string) {
  const trimmed = reason.trim()
  if (!trimmed) throw new Error('reason_required')
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_reject_completion', {
    p_command_id: crypto.randomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
    p_reason: trimmed,
  })
  if (error) throw error
}

export function canReview(
  wo: { status: string; assigned_to_technician_id: string | null } | null | undefined,
  userId: string | null | undefined,
  role?: string,
  userDepartment?: string | null,
  woDepartment?: string | null,
): boolean {
  if (!wo) return false
  if (!['completed', 'verified'].includes(wo.status)) return false
  if (userId && wo.assigned_to_technician_id && userId === wo.assigned_to_technician_id) {
    return false
  }
  if (role !== undefined) {
    if (!(WORK_ORDER_CLOSE_ROLES as readonly string[]).includes(role.toUpperCase())) {
      return false
    }
    if (isProductionScoped(role) && userDepartment !== undefined && woDepartment !== undefined) {
      return Boolean(userDepartment && woDepartment && userDepartment === woDepartment)
    }
  }
  return true
}

export const departmentLabels: Record<string, string> = {
  drawing: 'السحب',
  ccv: 'العزل والتكسية',
  stranding: 'الجدل',
  tapeArmour: 'التسليح',
  armouring: 'قسم التسليح والتدريع',
  extrusion: 'الغلاف الخارجي',
  assembly: 'التجميع',
  screening: 'التجهيز',
  rewinding: 'قسم إعادة اللف والتجهيز',
}

const departmentLabelsEn: Record<string, string> = {
  drawing: 'Drawing', ccv: 'Insulation & CCV', stranding: 'Stranding', tapeArmour: 'Tape Armouring', armouring: 'Armouring',
  extrusion: 'Outer Sheath', assembly: 'Assembly', screening: 'Screening', rewinding: 'Rewinding',
}

export function departmentLabel(department: string | null | undefined, locale: 'ar' | 'en' = 'en'): string {
  if (!department) return '—'
  return (locale === 'ar' ? departmentLabels : departmentLabelsEn)[department] ?? department
}

export const workOrderStatuses = [
  { value: 'open', label: 'مفتوح' },
  { value: 'assigned', label: 'مُسند' },
  { value: 'inProgress', label: 'جاري العمل' },
  { value: 'pendingParts', label: 'بانتظار قطع غيار' },
  { value: 'completed', label: 'مكتمل' },
  { value: 'verified', label: 'تم التحقق' },
  { value: 'verifiedClosed', label: 'مغلق' },
] as const

export const workOrderPriorities = [
  { value: 'critical', label: 'حرج', className: 'bg-red-100 text-red-800' },
  { value: 'high', label: 'مرتفع', className: 'bg-orange-100 text-orange-800' },
  { value: 'medium', label: 'متوسط', className: 'bg-amber-100 text-amber-800' },
  { value: 'low', label: 'منخفض', className: 'bg-slate-100 text-slate-700' },
] as const

export const workOrderTypes = [
  { value: 'breakdown', label: 'عطل' },
  { value: 'preventive', label: 'صيانة وقائية' },
  { value: 'corrective', label: 'صيانة تصحيحية' },
  { value: 'inspection', label: 'فحص' },
] as const

export const eventTypeLabels: Record<string, string> = {
  REPORTED: 'تم تسجيل أمر الشغل',
  ASSIGNED: 'تم إسناد الفني',
  REPAIR_STARTED: 'بدأ الإصلاح',
  PENDING_PARTS: 'متوقف بانتظار قطع غيار',
  RESUMED: 'تم استئناف الإصلاح',
  SPARE_PART_ADDED: 'تمت إضافة قطعة غيار',
  PHOTO_ATTACHED: 'تم إرفاق صورة',
  REPAIR_COMPLETED: 'اكتمل الإصلاح',
  COMPLETION_REJECTED: 'تم رفض الإكمال وإرجاعه للفني',
  TEST_RUN_PASSED: 'تم اجتياز التشغيل التجريبي',
  CLOSED: 'تم إغلاق أمر الشغل',
}

const statusLabelsEn: Record<string, string> = { open: 'Open', assigned: 'Assigned', inProgress: 'In Progress', pendingParts: 'Waiting for Parts', completed: 'Completed', verified: 'Verified', verifiedClosed: 'Closed' }
const priorityLabelsEn: Record<string, string> = { critical: 'Critical', high: 'High', medium: 'Medium', low: 'Low' }
const typeLabelsEn: Record<string, string> = { breakdown: 'Breakdown', preventive: 'Preventive Maintenance', corrective: 'Corrective Maintenance', inspection: 'Inspection' }

export function statusLabel(status: string | null | undefined, locale: 'ar' | 'en' = 'en'): string {
  if (locale === 'en' && status) return statusLabelsEn[status] ?? status
  return workOrderStatuses.find((item) => item.value === status)?.label ?? status ?? (locale === 'en' ? 'Not specified' : 'غير محدد')
}

export function priorityInfo(priority: string | null | undefined, locale: 'ar' | 'en' = 'en') {
  const info = workOrderPriorities.find((item) => item.value === priority) ?? {
    value: priority ?? '',
    label: priority ?? (locale === 'en' ? 'Not specified' : 'غير محدد'),
    className: 'bg-slate-100 text-slate-700',
  }
  return locale === 'en' ? { ...info, label: priorityLabelsEn[info.value] ?? info.label } : info
}

export function typeLabel(type: string | null | undefined, locale: 'ar' | 'en' = 'en'): string {
  if (locale === 'en' && type) return typeLabelsEn[type] ?? type
  return workOrderTypes.find((item) => item.value === type)?.label ?? type ?? (locale === 'en' ? 'Not specified' : 'غير محدد')
}

export function statusClass(status: string | null | undefined): string {
  const styles: Record<string, string> = {
    open: 'bg-blue-100 text-blue-800',
    assigned: 'bg-indigo-100 text-indigo-800',
    inProgress: 'bg-amber-100 text-amber-800',
    pendingParts: 'bg-orange-100 text-orange-800',
    completed: 'bg-emerald-100 text-emerald-800',
    verified: 'bg-teal-100 text-teal-800',
    verifiedClosed: 'bg-slate-200 text-slate-800',
  }
  return styles[status ?? ''] ?? 'bg-slate-100 text-slate-700'
}

export function eventTypeLabel(eventType: string | null | undefined, locale: 'ar' | 'en' = 'en'): string {
  if (!eventType) return locale === 'en' ? 'Update' : 'تحديث'
  const english: Record<string, string> = {
    REPORTED: 'Work order reported',
    ASSIGNED: 'Technician assigned',
    REPAIR_STARTED: 'Repair started',
    PENDING_PARTS: 'Waiting for parts',
    RESUMED: 'Repair resumed',
    SPARE_PART_ADDED: 'Spare part added',
    PHOTO_ATTACHED: 'Photo attached',
    REPAIR_COMPLETED: 'Repair completed',
    COMPLETION_REJECTED: 'Completion rejected',
    TEST_RUN_PASSED: 'Test run passed',
    CLOSED: 'Work order closed',
  }
  if (locale === 'en') return english[eventType.toUpperCase()] ?? eventType.replaceAll('_', ' ')
  return eventTypeLabels[eventType.toUpperCase()] ?? eventType.replaceAll('_', ' ')
}

export function formatDateTime(value: string | null | undefined, locale: 'ar' | 'en' = 'en'): string {
  if (!value) return '—'
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return '—'
  return new Intl.DateTimeFormat(locale === 'ar' ? 'ar-EG' : 'en-GB', {
    dateStyle: 'medium',
    timeStyle: 'short',
    timeZone: 'Africa/Cairo',
  }).format(date)
}

export function relativeTime(value: string | null | undefined, locale: 'ar' | 'en' = 'en'): string {
  if (!value) return '—'
  const timestamp = new Date(value).getTime()
  if (Number.isNaN(timestamp)) return '—'
  const seconds = Math.round((timestamp - Date.now()) / 1000)
  const units: [Intl.RelativeTimeFormatUnit, number][] = [
    ['year', 60 * 60 * 24 * 365],
    ['month', 60 * 60 * 24 * 30],
    ['day', 60 * 60 * 24],
    ['hour', 60 * 60],
    ['minute', 60],
  ]
  const [unit, divisor] = units.find(([, size]) => Math.abs(seconds) >= size) ?? ['second', 1]
  return new Intl.RelativeTimeFormat(locale === 'ar' ? 'ar' : 'en', { numeric: 'auto' }).format(Math.round(seconds / divisor), unit)
}

export function shortId(value: string | null | undefined): string {
  return value ? value.slice(0, 8) : '—'
}
