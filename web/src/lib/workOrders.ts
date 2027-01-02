import { reactive } from 'vue'
import { supabase } from '../api/supabase'
import { isProductionScoped, MAINTENANCE_LEAD_ROLES, TECHNICIAN_ROLES, WORK_ORDER_CLOSE_ROLES } from './roles'
import { useLocaleStore } from '../stores/locale'
import { safeRandomUUID } from './uuid'
import { liveDepartmentNames } from './departmentSync'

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

export const BREAKDOWN_TYPES = [
  'mechanical',
  'electrical',
  'mechanical_electrical',
] as const

export type BreakdownType = (typeof BREAKDOWN_TYPES)[number]

export function breakdownTypeToCategories(breakdownType: BreakdownType | ''): string[] {
  if (breakdownType === 'mechanical') return ['mechanical']
  if (breakdownType === 'electrical') return ['electrical']
  if (breakdownType === 'mechanical_electrical') return ['mechanical', 'electrical']
  return []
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

export async function fetchTechnicians(workerRoles: readonly string[] = []): Promise<Technician[]> {
  const client = requireSupabase()
  // Only active technicians & maintenance leads can be assigned.
  const { data, error } = await client
    .from('user_profiles')
    .select('id, full_name, specialty, department, role')
    .in('role', workerRoles.length ? workerRoles : [...TECHNICIAN_ROLES, ...MAINTENANCE_LEAD_ROLES])
    .eq('is_active', true)
    .order('full_name')

  if (error) throw error
  return (data ?? []) as Technician[]
}

export async function acknowledgeWorkOrder(woId: string): Promise<void> {
  if (!supabase) return
  const { error } = await supabase.rpc('rpc_acknowledge_work_order', {
    p_command_id: safeRandomUUID(),
    p_wo_id: woId,
    p_occurred_at: new Date().toISOString(),
  })
  if (error) throw error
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
    p_command_id: safeRandomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
  })
  if (error) throw error
}

export async function resumeWorkOrder(order: VersionedWorkOrder) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_resume_work_order', {
    p_command_id: safeRandomUUID(),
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
    p_command_id: safeRandomUUID(),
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

/** The fault goes to the other trade as a new report; the stop keeps counting. */
export async function handOverWorkOrder(orderId: string, trade: 'mechanical' | 'electrical') {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_transfer_order_trade', { p_command_id: safeRandomUUID(), p_wo_id: orderId, p_to: trade })
  if (error) throw error
}

export async function assignWorkOrder(order: VersionedWorkOrder, technicianId: string) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_assign_work_order', {
    p_command_id: safeRandomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
    p_technician_id: technicianId,
  })
  if (error) throw error
}

export async function closeWorkOrder(order: VersionedWorkOrder, comments: string) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_close_work_order', {
    p_command_id: safeRandomUUID(),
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
    p_command_id: safeRandomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
    p_reason: trimmed,
  })
  if (error) throw error
}

export async function createWorkOrder(payload: {
  title: string
  description: string
  machineId: string
  type: string
  priority: string
  failureCategories: string[]
  breakdownType?: BreakdownType | null
  voiceNoteUrl?: string | null
  /** The same id and command on a second try, so a report is never made twice. */
  id?: string
  command?: string
}): Promise<string> {
  const client = requireSupabase()
  const woId = payload.id ?? safeRandomUUID()
  const categories = payload.breakdownType
    ? breakdownTypeToCategories(payload.breakdownType)
    : payload.failureCategories
  const { error } = await client.rpc('rpc_create_work_order', {
    p_command_id: payload.command ?? safeRandomUUID(),
    p_wo_id: woId,
    p_title: payload.title.trim(),
    p_description: payload.description.trim(),
    p_machine_id: payload.machineId,
    p_type: payload.type,
    p_priority: payload.priority,
    p_voice_note_url: payload.voiceNoteUrl ?? null,
    p_failure_categories: categories.length ? categories : null,
    p_breakdown_type: payload.breakdownType ?? null,
  })
  if (error) throw error
  return woId
}

const MAX_SIDE = 1920
/** A phone picture is far bigger than anyone needs here, and over 10 MB the server refuses it. */
async function smaller(file: File): Promise<File> {
  if (file.size < 1_500_000 || typeof createImageBitmap === 'undefined') return file
  try {
    const picture = await createImageBitmap(file)
    const k = Math.min(1, MAX_SIDE / Math.max(picture.width, picture.height))
    const canvas = document.createElement('canvas')
    canvas.width = Math.round(picture.width * k)
    canvas.height = Math.round(picture.height * k)
    canvas.getContext('2d')?.drawImage(picture, 0, 0, canvas.width, canvas.height)
    const blob = await new Promise<Blob | null>((done) => canvas.toBlob(done, 'image/jpeg', 0.85))
    return blob && blob.size < file.size ? new File([blob], `${file.name.replace(/\.[^.]+$/, '')}.jpg`, { type: 'image/jpeg' }) : file
  } catch { return file }
}

export async function uploadWorkOrderPhoto(woId: string, picked: File, phase: 'before' | 'after' = 'before'): Promise<string> {
  const client = requireSupabase()
  const file = await smaller(picked)
  if (file.size > 10 * 1024 * 1024) throw new Error('FILE_TOO_BIG')
  const rawExt = file.name.split('.').pop()?.toLowerCase() ?? 'jpg'
  const ext = ['jpg', 'jpeg', 'png', 'webp', 'gif'].includes(rawExt) ? rawExt : 'jpg'
  const storagePath = `${woId}/${safeRandomUUID()}.${ext}`
  const { error: uploadError } = await client.storage
    .from('work-order-attachments')
    .upload(storagePath, file, { contentType: file.type || 'image/jpeg', upsert: false })
  if (uploadError) throw uploadError

  const { error: rpcError } = await client.rpc('rpc_add_work_order_attachment', {
    p_command_id: safeRandomUUID(),
    p_wo_id: woId,
    p_storage_path: storagePath,
    p_kind: 'photo',
    p_phase: phase,
  })
  if (rpcError) throw rpcError
  return storagePath
}

const SOUND_TYPES: Record<string, string> = { m4a: 'audio/mp4', mp3: 'audio/mpeg', aac: 'audio/aac', wav: 'audio/wav', ogg: 'audio/ogg', opus: 'audio/ogg', webm: 'audio/webm' }

/** A sound added while repairing. The reporter's own sound is another one: uploadWorkOrderVoiceNote. */
export async function uploadWorkOrderSound(woId: string, file: File): Promise<string> {
  const client = requireSupabase()
  const ext = file.name.split('.').pop()?.toLowerCase() ?? ''
  if (!SOUND_TYPES[ext]) throw new Error('NOT_A_SOUND')
  if (file.size > 10 * 1024 * 1024) throw new Error('FILE_TOO_BIG')
  const storagePath = `${woId}/voice-${safeRandomUUID()}.${ext}`
  const { error: uploadError } = await client.storage
    .from('work-order-attachments')
    .upload(storagePath, file, { contentType: SOUND_TYPES[ext], upsert: false })
  if (uploadError) throw uploadError
  const { error: rpcError } = await client.rpc('rpc_add_work_order_attachment', {
    p_command_id: safeRandomUUID(),
    p_wo_id: woId,
    p_storage_path: storagePath,
    p_kind: 'voice',
  })
  if (rpcError) throw rpcError
  return storagePath
}

export async function uploadWorkOrderVoiceNote(woId: string, blob: Blob, ext = 'webm'): Promise<string> {
  const client = requireSupabase()
  const cleanExt = ext.replace(/[^a-z0-9]/gi, '').toLowerCase() || 'webm'
  const storagePath = `${woId}/voice_${safeRandomUUID()}.${cleanExt}`
  const { error: uploadError } = await client.storage
    .from('work-order-attachments')
    .upload(storagePath, blob, { contentType: blob.type || 'audio/webm', upsert: false })
  if (uploadError) throw uploadError

  const { error: rpcError } = await client.rpc('rpc_attach_work_order_voice_note', {
    p_command_id: safeRandomUUID(),
    p_wo_id: woId,
    p_voice_note_url: storagePath,
  })
  if (rpcError) throw rpcError
  return storagePath
}

export async function reopenWorkOrder(order: VersionedWorkOrder, reason: string): Promise<void> {
  const trimmed = reason.trim()
  if (!trimmed) throw new Error('reason_required')
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_reopen_work_order', {
    p_command_id: safeRandomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
    p_reason: trimmed,
  })
  if (error) throw error
}

export async function confirmTestRun(
  order: VersionedWorkOrder,
  payload: { outcome: 'fixed' | 'needs_followup' | 'not_fixed'; comments?: string },
): Promise<void> {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_confirm_test_run', {
    p_command_id: safeRandomUUID(),
    p_wo_id: order.id,
    p_expected_version: order.version,
    p_outcome: payload.outcome,
    p_comments: payload.comments?.trim() || null,
  })
  if (error) throw error
}

export type DepartmentDelegation = {
  id: string
  delegate_user_id: string
  department: string
  starts_at: string
  ends_at: string
  reason: string | null
  created_at: string
  revoked_at: string | null
}

export async function fetchDelegations(): Promise<DepartmentDelegation[]> {
  const client = requireSupabase()
  const { data, error } = await client
    .from('department_delegations')
    .select('id, delegate_user_id, department, starts_at, ends_at, reason, created_at, revoked_at')
    .order('created_at', { ascending: false })
  if (error) throw error
  return (data ?? []) as DepartmentDelegation[]
}

export async function grantDepartmentDelegation(payload: {
  delegateUserId: string
  department: string
  startsAt: string
  endsAt: string
  reason?: string
}): Promise<DepartmentDelegation> {
  const client = requireSupabase()
  const { data, error } = await client.rpc('rpc_grant_department_delegation', {
    p_delegate_user_id: payload.delegateUserId,
    p_department: payload.department,
    p_starts_at: payload.startsAt,
    p_ends_at: payload.endsAt,
    p_reason: payload.reason?.trim() || null,
  })
  if (error) throw error
  return data as DepartmentDelegation
}

export async function revokeDepartmentDelegation(delegationId: string): Promise<void> {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_revoke_department_delegation', {
    p_delegation_id: delegationId,
  })
  if (error) throw error
}

export type MachinePeriodEvent = {
  event_type: string
  actor_name: string | null
  shift: string | null
  is_cover: boolean
  occurred_at: string
  old_status: string | null
  new_status: string | null
  payload: Record<string, unknown> | null
}

export type MachinePeriodWorkOrder = {
  id: string
  title: string
  description: string | null
  type: string
  status: string
  priority: string
  failure_categories: string[]
  failure_code: string | null
  root_cause: string | null
  actions_taken: string | null
  downtime_minutes: number | null
  created_at: string
  started_at: string | null
  completed_at: string | null
  closed_at: string | null
  reported_by_name: string | null
  assigned_to_name: string | null
  closed_by_name: string | null
  events: MachinePeriodEvent[]
}

export function canReview(
  wo: { status: string; assigned_to_technician_id: string | null } | null | undefined,
  userId: string | null | undefined,
  role?: string,
  userDepartment?: string | readonly string[] | null,
  woDepartment?: string | null,
  rules?: { allowed: boolean; mustDiffer: boolean; testRun: 'off' | 'optional' | 'required' },
): boolean {
  if (!wo) return false
  if (!['completed', 'verified'].includes(wo.status)) return false
  if (rules?.testRun === 'required' && wo.status !== 'verified') return false
  if ((rules?.mustDiffer ?? true) && userId && wo.assigned_to_technician_id && userId === wo.assigned_to_technician_id) {
    return false
  }
  if (role !== undefined) {
    if (!(rules?.allowed ?? (WORK_ORDER_CLOSE_ROLES as readonly string[]).includes(role.toUpperCase()))) {
      return false
    }
    if (isProductionScoped(role)) {
      // Production leads confirm test run on `completed` -> `verified`, then close from `verified`.
      if (wo.status !== 'verified' && rules?.testRun !== 'off') return false
      if (userDepartment !== undefined && woDepartment !== undefined) {
        if (!woDepartment) return false
        if (Array.isArray(userDepartment)) {
          return userDepartment.includes(woDepartment)
        }
        return Boolean(userDepartment && userDepartment === woDepartment)
      }
    }
  }
  return true
}

export const departmentLabels: Record<string, string> = {
  drawing: 'السحب',
  ccv: 'CV Insulation',
  stranding: 'الجدل',
  tapeArmour: 'التسليح',
  armouring: 'قسم التسليح والتدريع',
  extrusion: 'الغلاف الخارجي',
  assembly: 'التجميع',
  screening: 'التجهيز',
  rewinding: 'قسم إعادة اللف والتجهيز',
}

const departmentLabelsEn: Record<string, string> = {
  drawing: 'Drawing', ccv: 'CV Insulation', stranding: 'Stranding', tapeArmour: 'Tape Armouring', armouring: 'Armouring',
  extrusion: 'Outer Sheath', assembly: 'Assembly', screening: 'Screening', rewinding: 'Rewinding',
}

export function departmentLabel(department: string | null | undefined, locale: 'ar' | 'en' = 'en'): string {
  if (!department) return '—'
  // Names the admin set in the control panel win over the built-in labels (kept live by departmentSync).
  const live = liveDepartmentNames[department]
  const liveName = live && (locale === 'ar' ? live.ar : live.en)
  if (liveName) return liveName
  return (locale === 'ar' ? departmentLabels : departmentLabelsEn)[department] ?? department
}

/** Both names, for the pages where the admin sets people up: "السحب · Drawing". */
export function departmentBoth(department: string): string {
  const [ar, en] = [departmentLabel(department, 'ar'), departmentLabel(department, 'en')]
  return ar === en ? ar : `${ar} · ${en}`
}

export const workOrderStatuses = [
  { value: 'open', label: 'مفتوح' },
  { value: 'assigned', label: 'مُسند' },
  { value: 'inProgress', label: 'جاري العمل' },
  { value: 'pendingParts', label: 'متعلّق' },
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
  STEP_APPROVED: 'تمت الموافقة على خطوة',
  STEP_REFUSED: 'خطوة اترفضت',
  FLOW_REFUSED: 'البلاغ اترفض واتقفل',
  ADMIN_EDITED: 'تصحيح من الأدمن',
  AUTO_CLOSED: 'اتقفل تلقائي',
  REPORTED: 'تم تسجيل أمر الصيانة',
  ACKNOWLEDGED: 'تم استلام البلاغ من الصيانة',
  ASSIGNED: 'تم إسناد الفني',
  REPAIR_STARTED: 'بدأ الإصلاح',
  PENDING_PARTS: 'متوقف بانتظار قطع غيار',
  RESUMED: 'تم استئناف الإصلاح',
  SPARE_PART_ADDED: 'تمت إضافة قطعة غيار',
  PHOTO_ATTACHED: 'تم إرفاق صورة',
  REPAIR_COMPLETED: 'اكتمل الإصلاح',
  COMPLETION_REJECTED: 'تم رفض الإكمال وإرجاعه للفني',
  TEST_RUN_PASSED: 'تم اجتياز التشغيل التجريبي',
  CLOSED: 'تم إغلاق أمر الصيانة',
  WAITING_FOR_PARTS: 'الشغل اتعلّق',
  PARTS_RECEIVED: 'الشغل كمّل',
  PARTIAL_RUN: 'الماكينة رجعت تشتغل جزئي',
  STOPPED_AGAIN: 'الماكينة وقفت تاني',
  HELPERS_CHANGED: 'فنيين معاه على البلاغ',
  KIND_SET: 'اتحدد نوع الشغل',
  TEST_RUN_CONFIRMED: 'الإنتاج جرّب الماكينة',
  TEST_RUN_REJECTED: 'التجربة منجحتش',
  REOPENED: 'اتفتح تاني',
  TRADE_CHANGED: 'اتحوّل للتخصص التاني',
  TRACK_ASSIGNED: 'اتحدد فني للتخصص',
  TRACK_REASSIGNED: 'اتغير فني التخصص',
  TRACK_STARTED: 'بدأ شغل تخصص',
  TRACK_COMPLETED: 'خلص شغل تخصص',
  VOICE_NOTE_ATTACHED: 'اتضافت رسالة صوت',
  SPARE_PART_RETURNED: 'قطعة رجعت المخزن',
}

const statusLabelsEn: Record<string, string> = { open: 'Open', assigned: 'Assigned', inProgress: 'In Progress', pendingParts: 'On hold', completed: 'Completed', verified: 'Verified', verifiedClosed: 'Closed' }
const priorityLabelsEn: Record<string, string> = { critical: 'Critical', high: 'High', medium: 'Medium', low: 'Low' }
const typeLabelsEn: Record<string, string> = { breakdown: 'Breakdown', preventive: 'Preventive Maintenance', corrective: 'Corrective Maintenance', inspection: 'Inspection' }

/** Names the admin gave the steps; filled by the config store. */
export const liveStatusNames = reactive<Record<string, { ar?: string; en?: string }>>({})

export function statusLabel(status: string | null | undefined, locale: 'ar' | 'en' = 'en'): string {
  const own = status ? liveStatusNames[status]?.[locale]?.trim() : ''
  if (own) return own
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
    STEP_APPROVED: 'Step approved',
    STEP_REFUSED: 'Step refused',
    FLOW_REFUSED: 'The report was refused and closed',
    ADMIN_EDITED: 'Corrected by the admin',
    AUTO_CLOSED: 'Closed automatically',
    REPORTED: 'Work order reported',
    ACKNOWLEDGED: 'Received by Maintenance',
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
    WAITING_FOR_PARTS: 'Work put on hold',
    PARTS_RECEIVED: 'Work went on',
    PARTIAL_RUN: 'The machine runs in part',
    STOPPED_AGAIN: 'The machine stopped again',
    HELPERS_CHANGED: 'More technicians on the order',
    KIND_SET: 'Kind of work chosen',
    TEST_RUN_CONFIRMED: 'Production tried the machine',
    TEST_RUN_REJECTED: 'The test run failed',
    REOPENED: 'Opened again',
    TRADE_CHANGED: 'Handed to the other trade',
    TRACK_ASSIGNED: 'A technician was chosen for one trade',
    TRACK_REASSIGNED: 'The technician of one trade changed',
    TRACK_STARTED: 'One trade started',
    TRACK_COMPLETED: 'One trade finished',
    VOICE_NOTE_ATTACHED: 'A voice note was added',
    SPARE_PART_RETURNED: 'A part went back to the store',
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

export type SpecialtyTrack = {
  id: string
  work_order_id: string
  specialty: 'mechanical' | 'electrical'
  status: 'open' | 'assigned' | 'inProgress' | 'completed'
  assigned_to: string | null
  assigned_by: string | null
  started_at: string | null
  completed_at: string | null
  completed_by: string | null
  duration_minutes: number | null
  root_cause: string | null
  actions_taken: string | null
  failure_code: string | null
  notes: string | null
}

export async function fetchSpecialtyTracks(woId: string): Promise<SpecialtyTrack[]> {
  const client = requireSupabase()
  const { data, error } = await client
    .from('work_order_specialty_tracks')
    .select('id, work_order_id, specialty, status, assigned_to, assigned_by, started_at, completed_at, completed_by, duration_minutes, root_cause, actions_taken, failure_code, notes')
    .eq('work_order_id', woId)
    .order('specialty')
  if (error) throw error
  return (data ?? []) as SpecialtyTrack[]
}

export async function assignSpecialtyTrack(woId: string, specialty: 'mechanical' | 'electrical', assigneeId: string) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_assign_specialty_track', {
    p_command_id: safeRandomUUID(),
    p_wo_id: woId,
    p_specialty: specialty,
    p_assignee_id: assigneeId,
  })
  if (error) throw error
}

export async function startSpecialtyTrack(woId: string, specialty: 'mechanical' | 'electrical') {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_start_specialty_track', {
    p_command_id: safeRandomUUID(),
    p_wo_id: woId,
    p_specialty: specialty,
  })
  if (error) throw error
}

export async function completeSpecialtyTrack(payload: {
  woId: string
  specialty: 'mechanical' | 'electrical'
  rootCause: string
  actionsTaken: string
  failureCode?: string | null
  durationMinutes?: number | null
  notes?: string | null
}) {
  const client = requireSupabase()
  const { error } = await client.rpc('rpc_complete_specialty_track', {
    p_command_id: safeRandomUUID(),
    p_wo_id: payload.woId,
    p_specialty: payload.specialty,
    p_root_cause: payload.rootCause.trim(),
    p_actions_taken: payload.actionsTaken.trim(),
    p_failure_code: payload.failureCode || null,
    p_duration_minutes: payload.durationMinutes ?? null,
    p_notes: payload.notes?.trim() || null,
  })
  if (error) throw error
}

/** The machine flows are tried on. Testers see its reports in the list; they count nowhere. */
export const TRIAL_MACHINE = 'TRIAL-01'
