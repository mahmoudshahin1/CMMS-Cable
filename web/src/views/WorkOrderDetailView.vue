<script setup lang="ts">
import { computed, onUnmounted, ref, watch } from 'vue'
import { RouterLink, useRoute } from 'vue-router'
import { ArrowLeft, ArrowRight, Check } from 'lucide-vue-next'
import type { RealtimeChannel } from '@supabase/supabase-js'
import WoField from '../components/wo/WoField.vue'
import WoPhotos from '../components/wo/WoPhotos.vue'
import { fetchTechniciansLoad, kindLabel, loadText, partialLabel, specialtyLabel, type TechnicianLoad } from '../lib/field'
import WoComments from '../components/wo/WoComments.vue'
import WoParts, { type OrderPart } from '../components/wo/WoParts.vue'
import IsoIcon from '../components/IsoIcon.vue'
import { isoForOrder } from '../lib/isoLookup'
import { fetchNames } from '../lib/people'
import WoPmReadings from '../components/wo/WoPmReadings.vue'
import { liveChannel, supabase } from '../api/supabase'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'
import FlowTrail from '../components/flow/FlowTrail.vue'
import { friendlyError } from '../lib/adminUi'
import { isMaintenanceLead, isProductionScoped } from '../lib/roles'
import { useConfigStore } from '../stores/config'
import { useDeptScopeStore } from '../stores/deptScope'
import {
  acknowledgeWorkOrder,
  assignSpecialtyTrack,
  assignWorkOrder,
  canReview,
  closeWorkOrder,
  completeSpecialtyTrack,
  completeWorkOrder,
  confirmTestRun,
  handOverWorkOrder,
  FAILURE_CATEGORIES,
  fetchFailureCodes,
  fetchSpecialtyTracks,
  rejectCompletion,
  reopenWorkOrder,
  startSpecialtyTrack,
  startWorkOrder,
  type FailureCodeOption,
  type SpecialtyTrack,
} from '../lib/workOrders'
import { createLiveRefresh } from '../lib/liveRefresh'
import {
  departmentLabel,
  eventTypeLabel,
  formatDateTime,
  priorityInfo,
  shortId,
  statusClass,
  statusLabel,
  typeLabel,
} from '../lib/workOrders'

type Machine = { id: string; code: string; name: string; department: string }
type WorkOrder = {
  breakdown_type?: string | null
  id: string
  code: string
  title: string
  description: string | null
  machine_id: string
  type: string
  status: string
  priority: string
  reported_by: string | null
  assigned_to_technician_id: string | null
  assigned_by_supervisor_id: string | null
  started_at: string | null
  completed_at: string | null
  closed_at: string | null
  closed_by: string | null
  acknowledged_at: string | null
  acknowledged_by: string | null
  root_cause: string | null
  actions_taken: string | null
  failure_code: string | null
  failure_categories: string[] | null
  downtime_minutes: number | null
  voice_note_url: string | null
  review_note: string | null
  pm_template_id: string | null
  chronology: Record<string, unknown> | null
  work_kind: string
  hold_reason: string | null
  hold_since: string | null
  running_percent: number | null
  partial_since: string | null
  version: number
  created_at: string
  updated_at: string
  machine: Machine | Machine[] | null
}
type WorkOrderEvent = {
  id: string
  event_type: string
  actor_id: string | null
  occurred_at: string | null
  received_at: string | null
  old_status: string | null
  new_status: string | null
  payload: Record<string, unknown> | null
}
const route = useRoute()
const auth = useAuthStore()
const config = useConfigStore()
const deptScope = useDeptScopeStore()
const locale = useLocaleStore()
const t = locale.t
const order = ref<WorkOrder | null>(null)
const events = ref<WorkOrderEvent[]>([])
const parts = ref<OrderPart[]>([])
const specialtyTracks = ref<SpecialtyTrack[]>([])
const people = ref<Record<string, string>>({})
const loading = ref(true)
const error = ref('')
const notFound = ref(false)
const notice = ref('')
const actionError = ref('')
const voiceNoteSignedUrl = ref<string | null>(null)
const assignDialogOpen = ref(false)
const closeDialogOpen = ref(false)
const rejectDialogOpen = ref(false)
const reopenDialogOpen = ref(false)
const technicians = ref<TechnicianLoad[]>([])
const techniciansLoading = ref(false)
const actionLoading = ref(false)
const selectedTechnician = ref('')
const closeComments = ref('')
const rejectReason = ref('')
const reopenReason = ref('')
const failureCodeInfo = ref<{ code: string; name_ar: string; name_en: string } | null>(null)
const realtimeConnected = ref(false)
let currentRequest = 0
const liveRefresh = createLiveRefresh(() => load(true))
let detailChannel: RealtimeChannel | null = null

/** The right to decide who does a waiting order; starting it needs this even with giving out switched off. */
const leadsWaiting = computed(() => Boolean(order.value)
  && config.can('order_assign')
  && ['open', 'assigned'].includes(order.value!.status))
const canAssign = computed(() => leadsWaiting.value && config.technicianAssign)
const mySpecialty = computed(() => ['SUPERVISOR', 'MAINTENANCE_SUPERVISOR'].includes(auth.role.toUpperCase()) ? (auth.specialty ?? '').trim().toLowerCase() : '')
const otherTrade = computed(() => ['mechanical', 'electrical'].includes(order.value?.breakdown_type ?? '')
  && ['mechanical', 'electrical'].includes(mySpecialty.value) && mySpecialty.value !== order.value!.breakdown_type)
/** The trade this person may hand the fault to, or null. The server checks again. */
const handOverTo = computed(() => {
  const o = order.value
  if (!o || !isLead.value || !config.can('order_execute') || !['breakdown', 'corrective'].includes(o.type)) return null
  if (o.breakdown_type === 'mechanical_electrical') return null
  if (!['open', 'assigned', 'inProgress', 'pendingParts'].includes(o.status)) return null
  const from = o.breakdown_type === 'electrical' || (!o.breakdown_type && o.failure_categories?.includes('electrical')) ? 'electrical' : 'mechanical'
  const spec = mySpecialty.value
  if ((spec === 'mechanical' || spec === 'electrical') && spec !== from) return null
  return from === 'mechanical' ? 'electrical' : 'mechanical'
})
/** Two trades on one order: each finishes its own half. With one trade the order itself is the form. */
const twoTrades = computed(() => specialtyTracks.value.length > 1)
const hasIncompleteTracks = computed(() => twoTrades.value && specialtyTracks.value.some((tr) => tr.status !== 'completed'))
const canClose = computed(() => !hasIncompleteTracks.value && canReview(order.value, auth.user?.id, auth.role, deptScope.userDepts, machine.value?.department ?? null,
  { allowed: config.can('order_close'), mustDiffer: config.orderFlow.reviewer_must_differ, testRun: order.value && ['breakdown', 'corrective'].includes(order.value.type) ? config.orderFlow.test_run : 'optional' }))
/** Parts, readings and photos belong to whoever is on the job, and to the leads. */
const onTheJob = computed(() => isAssignee.value || specialtyTracks.value.some((tr) => Boolean(auth.user?.id) && tr.assigned_to === auth.user?.id) || (isLead.value && config.can('order_execute')))
const working = computed(() => Boolean(order.value) && ['inProgress', 'pendingParts'].includes(order.value!.status))
const checksLeft = ref(0)
const canReopen = computed(() => {
  if (!order.value || order.value.status !== 'verifiedClosed' || !config.can('order_reopen')) return false
  return !isProductionScoped(auth.role) || deptScope.canActOnDept(machine.value?.department ?? null)
})
const isOtherDeptReadOnly = computed(() =>
  Boolean(machine.value?.department && isProductionScoped(auth.role) && !deptScope.canActOnDept(machine.value.department)),
)
const isLead = computed(() => isMaintenanceLead(auth.role))
const isAssignee = computed(() => Boolean(auth.user?.id && order.value?.assigned_to_technician_id === auth.user.id))
const canExecuteRepair = computed(() => isAssignee.value && Boolean(order.value) && ['assigned', 'inProgress', 'pendingParts'].includes(order.value!.status))
/** The report the form on the page was filled from: live updates must not wipe what is being typed. */
let formFor = ''
const canConfirmTestRun = computed(() =>
  Boolean(order.value)
  && order.value!.status === 'completed'
  && config.orderFlow.test_run !== 'off'
  && config.can('order_test')
  && deptScope.canActOnDept(machine.value?.department ?? null),
)
const testRunOutcome = ref<'fixed' | 'needs_followup' | 'not_fixed'>('fixed')
const testRunComments = ref('')

const trackAssignee = ref<Record<string, string>>({})
const trackFailureCode = ref<Record<string, string>>({})
const trackRootCause = ref<Record<string, string>>({})
const trackActions = ref<Record<string, string>>({})
const trackDuration = ref<Record<string, string>>({})
const trackNotes = ref<Record<string, string>>({})

function leadsTrack(track: SpecialtyTrack): boolean {
  if (track.status === 'completed') return false
  if (!config.can('order_assign')) return false
  // A supervisor of one trade manages only their own half.
  const spec = ['SUPERVISOR', 'MAINTENANCE_SUPERVISOR'].includes(auth.role.toUpperCase()) ? (auth.specialty ?? '').trim().toLowerCase() : ''
  return !spec || spec === 'both' || spec === track.specialty
}

function canAssignTrack(track: SpecialtyTrack): boolean {
  return config.technicianAssign && leadsTrack(track)
}

function canExecuteTrack(track: SpecialtyTrack): boolean {
  if (track.status === 'completed') return false
  if (leadsTrack(track)) return true
  return config.can('order_execute') && Boolean(auth.user?.id && track.assigned_to === auth.user.id)
}

const failureCodes = ref<FailureCodeOption[]>([])
const acknowledgedAttemptId = ref<string | null>(null)

const ackDelayMinutes = computed(() => {
  if (!order.value?.acknowledged_at || !order.value?.created_at) return null
  const diff = Math.round((new Date(order.value.acknowledged_at).getTime() - new Date(order.value.created_at).getTime()) / 60000)
  return diff >= 0 ? diff : null
})
const repairCategories = ref<string[]>([])
const repairFailureCode = ref('')
const repairRootCause = ref('')
const repairActions = ref('')
/** A round or an inspection has no cause, so it says what was done. Elsewhere the cause is enough. */
const asksActions = computed(() => ['preventive', 'inspection'].includes(order.value?.type ?? ''))
const optional = computed(() => (locale.locale === 'ar' ? '(اختياري)' : '(optional)'))
const repairDowntime = ref('')
const filteredFailureCodes = computed(() =>
  repairCategories.value.length
    ? failureCodes.value.filter((fc) => repairCategories.value.includes(fc.category))
    : failureCodes.value,
)

const failureCodeDisplay = computed(() => {
  const code = order.value?.failure_code
  if (!code) return null
  if (failureCodeInfo.value && failureCodeInfo.value.code === code) {
    return {
      code,
      label: locale.locale === 'ar' ? failureCodeInfo.value.name_ar : failureCodeInfo.value.name_en,
    }
  }
  return { code, label: '' }
})

// Followed like a parcel, with the same five steps as the phone app. Waiting for parts is still "in work".
const trackerSteps = computed(() => {
  const o = order.value
  if (!o) return []
  const done = { open: o.acknowledged_at ? 2 : 1, assigned: 2, inProgress: 3, pendingParts: 3, completed: 4, verified: 4, verifiedClosed: 5 }[o.status] ?? 1
  // The admin's own names win over the built-in ones.
  const tx = (status: string, ar: string, en: string) => config.orderFlow.names[status]?.[locale.locale]?.trim() || (locale.locale === 'ar' ? ar : en)
  // Refused by its flow before the repair: the steps in between never happened.
  if (o.status === 'verifiedClosed' && !o.started_at && events.value.some((e) => e.event_type === 'FLOW_REFUSED')) return [{ label: tx('open', 'اتبلّغ', 'Reported'), at: o.created_at }, { label: tx('refused', 'اترفض', 'Refused'), at: o.closed_at }].map((step) => ({ ...step, done: true, next: false }))
  return [
    { label: tx('open', 'اتبلّغ', 'Reported'), at: o.created_at },
    { label: tx('assigned', 'الصيانة شافته', 'Seen'), at: o.acknowledged_at },
    { label: tx('inProgress', 'شغالين', 'In work'), at: o.started_at },
    { label: tx('completed', 'اتصلح', 'Repaired'), at: o.completed_at },
    { label: tx('verifiedClosed', 'اتقفل', 'Closed'), at: o.closed_at },
  ].map((step, i) => ({ ...step, done: i < done, next: i === done, at: i < done ? step.at : null }))
})
const trackerTime = (iso: string) => {
  const at = new Date(iso)
  const today = at.toDateString() === new Date().toDateString()
  return at.toLocaleString(locale.locale === 'ar' ? 'ar-EG' : 'en-GB', today ? { hour: 'numeric', minute: '2-digit' } : { day: 'numeric', month: 'numeric' })
}

const machine = computed<Machine | null>(() => {
  const value = order.value?.machine
  if (!value) return null
  return Array.isArray(value) ? value[0] ?? null : value
})

const chronologyItems = computed(() => {
  const eventChronology = [...events.value].reverse()
    .map((event) => event.payload?.chronology)
    .find((entry): entry is Record<string, unknown> => Boolean(entry && typeof entry === 'object' && !Array.isArray(entry)))
  const value = order.value?.chronology ?? eventChronology
  if (!value) return []
  const shiftNames: Record<string, string> = {
    shift1_Morning: t('workOrders.shiftMorning'),
    shift2_Evening: t('workOrders.shiftEvening'),
    shift3_Night: t('workOrders.shiftNight'),
  }
  const rawShift = value.activeShift
  const yesNo = (flag: unknown) => flag === true ? t('workOrders.yes') : flag === false ? t('workOrders.no') : '—'
  return [
    { label: t('workOrders.productionDate'), value: displayValue(value.productionDate) },
    { label: t('workOrders.plantTime'), value: displayValue(value.plantTimeFormatted) },
    { label: t('workOrders.shift'), value: typeof rawShift === 'string' ? shiftNames[rawShift] ?? rawShift : '—' },
    { label: t('workOrders.offlineLogged'), value: yesNo(value.isOfflineGenerated) },
    { label: t('workOrders.syncedAt'), value: displayValue(value.syncedAtUtc) },
  ].filter((item) => item.value !== '—')
})

function displayValue(value: unknown): string {
  if (typeof value === 'string' || typeof value === 'number') return String(value)
  return '—'
}

function personName(id: string | null, fallback?: unknown): string {
  if (!id) return typeof fallback === 'string' && fallback ? fallback : t('workOrders.notRecorded')
  return people.value[id] || (typeof fallback === 'string' && fallback ? fallback : `${t('workOrders.userPrefix')}${shortId(id)}`)
}

/** What the person wrote, or the part that was used. The step's own name already says the rest. */
function eventNote(event: WorkOrderEvent): string {
  if (event.event_type === 'PARTIAL_RUN') return `${event.payload?.percent}%${event.payload?.note ? ` · ${event.payload.note}` : ''}`
  for (const key of ['summary', 'note', 'notes', 'reason', 'comments']) {
    const text = event.payload?.[key]
    if (typeof text === 'string' && text.trim()) return text
  }
  if (event.event_type === 'HELPERS_CHANGED') return String(event.payload?.names ?? '')
  if (event.event_type === 'KIND_SET') return kindLabel(String(event.payload?.work_kind), locale.locale)
  return event.payload?.part_name ? `${event.payload.part_name} × ${event.payload.quantity ?? 1}` : ''
}
const eventTone = (type: string) => (/REJECTED|REOPENED|STOPPED_AGAIN/.test(type) ? '#C62828' : /PARTIAL_RUN/.test(type) ? '#0E7490' : /REPORTED/.test(type) ? '#F04E37' : /PART_|PARTS|PENDING/.test(type) ? '#B45309' : /COMPLETED|CLOSED|CONFIRMED|APPROVED|PASSED/.test(type) ? '#157A57' : /STARTED|RESUMED|RECEIVED/.test(type) ? '#6D3FC9' : '#1D63C4')
const clock = (iso: string | null) => (iso ? new Date(iso).toLocaleTimeString(locale.locale === 'ar' ? 'ar-EG' : 'en-GB', { hour: 'numeric', minute: '2-digit' }) : '')
const eventDays = computed(() => {
  const days: { day: string; events: WorkOrderEvent[] }[] = []
  for (const event of events.value) {
    const iso = event.occurred_at || event.received_at
    const day = iso ? new Date(iso).toLocaleDateString(locale.locale === 'ar' ? 'ar-EG' : 'en-GB', { weekday: 'long', day: 'numeric', month: 'long' }) : '—'
    if (days.at(-1)?.day === day) days.at(-1)!.events.push(event)
    else days.push({ day, events: [event] })
  }
  return days
})

function eventActor(event: WorkOrderEvent): string {
  return personName(event.actor_id, event.payload?.actor_name)
}

// silent = realtime refresh: swap data in place instead of blanking the page.
async function load(silent = false) {
  const request = ++currentRequest
  const rawId = route.params.id
  const id = Array.isArray(rawId) ? rawId[0] : rawId
  error.value = ''
  if (!silent) {
    order.value = null
    events.value = []
    parts.value = []
    people.value = {}
    voiceNoteSignedUrl.value = null
    notFound.value = false
    loading.value = true
  }

  if (!supabase) {
    error.value = t('workOrders.supabaseMissing')
    loading.value = false
    return
  }
  if (typeof id !== 'string' || !id) {
    notFound.value = true
    loading.value = false
    return
  }

  try {
    const { data, error: orderError } = await supabase
      .from('work_orders')
      .select('id, code, title, description, machine_id, type, status, priority, breakdown_type, reported_by, assigned_to_technician_id, assigned_by_supervisor_id, started_at, completed_at, closed_at, closed_by, acknowledged_at, acknowledged_by, root_cause, actions_taken, failure_code, failure_categories, downtime_minutes, voice_note_url, review_note, pm_template_id, chronology, version, work_kind, hold_reason, hold_since, running_percent, partial_since, created_at, updated_at, machine:machines!work_orders_machine_id_fkey(id, code, name, department)')
      .eq('id', id)
      .maybeSingle()

    if (orderError) throw orderError
    if (request !== currentRequest) return
    if (!data) {
      notFound.value = true
      return
    }

    const [partsResult, eventsResult, tracksResult] = await Promise.all([
      supabase.from('work_order_parts').select('*').eq('work_order_id', id).order('occurred_at', { ascending: true }),
      supabase.from('work_order_events').select('*').eq('work_order_id', id).order('occurred_at', { ascending: true }),
      fetchSpecialtyTracks(id).catch(() => [] as SpecialtyTrack[]),
    ])
    if (partsResult.error) throw partsResult.error
    if (eventsResult.error) throw eventsResult.error
    if (request !== currentRequest) return

    const workOrder = data as unknown as WorkOrder
    const workOrderEvents = (eventsResult.data ?? []) as unknown as WorkOrderEvent[]
    const workOrderParts = (partsResult.data ?? []) as unknown as OrderPart[]
    order.value = workOrder
    events.value = workOrderEvents
    parts.value = workOrderParts
    specialtyTracks.value = tracksResult
    for (const tr of tracksResult) {
      if (trackAssignee.value[tr.specialty] === undefined) trackAssignee.value[tr.specialty] = tr.assigned_to ?? ''
      if (trackFailureCode.value[tr.specialty] === undefined) trackFailureCode.value[tr.specialty] = tr.failure_code ?? ''
      if (trackRootCause.value[tr.specialty] === undefined) trackRootCause.value[tr.specialty] = tr.root_cause ?? ''
      if (trackActions.value[tr.specialty] === undefined) trackActions.value[tr.specialty] = tr.actions_taken ?? ''
      if (trackDuration.value[tr.specialty] === undefined) trackDuration.value[tr.specialty] = tr.duration_minutes != null ? String(tr.duration_minutes) : ''
      if (trackNotes.value[tr.specialty] === undefined) trackNotes.value[tr.specialty] = tr.notes ?? ''
    }
    if (tracksResult.length && !technicians.value.length && config.can('order_assign')) {
      void fetchTechniciansLoad().then((list) => { technicians.value = list }).catch(() => {})
    }
    if (formFor !== `${workOrder.id}|${workOrder.status}`) {
      formFor = `${workOrder.id}|${workOrder.status}`
      repairCategories.value = [...(workOrder.failure_categories ?? [])]
      repairFailureCode.value = workOrder.failure_code ?? ''
      repairRootCause.value = workOrder.root_cause ?? ''
      repairActions.value = workOrder.actions_taken ?? ''
      repairDowntime.value = workOrder.downtime_minutes !== null && workOrder.downtime_minutes !== undefined ? String(workOrder.downtime_minutes) : ''
    }
    if (workOrder.voice_note_url) {
      const { data: signed } = await supabase.storage
        .from('work-order-attachments')
        .createSignedUrl(workOrder.voice_note_url, 3600)
      if (request === currentRequest) voiceNoteSignedUrl.value = signed?.signedUrl ?? null
    } else {
      voiceNoteSignedUrl.value = null
    }
    if (!failureCodes.value.length) {
      void fetchFailureCodes().then((list) => { failureCodes.value = list }).catch(() => {})
    }

    const names = await fetchNames([
      workOrder.reported_by,
      workOrder.assigned_to_technician_id,
      workOrder.assigned_by_supervisor_id,
      workOrder.closed_by,
      workOrder.acknowledged_by,
      ...workOrderEvents.map((event) => event.actor_id),
      ...workOrderParts.map((part) => part.added_by),
      ...tracksResult.flatMap((tr) => [tr.assigned_to, tr.assigned_by, tr.completed_by]),
    ])
    if (request !== currentRequest) return
    people.value = names

    if (workOrder.failure_code) {
      const { data: fc } = await supabase
        .from('failure_codes')
        .select('code, name_ar, name_en')
        .eq('code', workOrder.failure_code)
        .maybeSingle()
      if (request !== currentRequest) return
      failureCodeInfo.value = fc ? (fc as { code: string; name_ar: string; name_en: string }) : null
    } else {
      failureCodeInfo.value = null
    }

    // Automatically stamp maintenance receipt the first time a maintenance lead opens this report.
    if (!silent && !workOrder.acknowledged_at && config.can('order_ack') && !auth.isAdmin && acknowledgedAttemptId.value !== workOrder.id) {
      acknowledgedAttemptId.value = workOrder.id
      void acknowledgeWorkOrder(workOrder.id)
        .then(() => load(true))
        .catch(() => {})
    }
  } catch (cause) {
    if (request === currentRequest) error.value = friendlyError(cause, locale.locale === 'ar')
  } finally {
    if (request === currentRequest) loading.value = false
  }
}

async function openAssignDialog() {
  assignDialogOpen.value = true
  actionError.value = ''
  techniciansLoading.value = true
  try {
    technicians.value = await fetchTechniciansLoad()
    selectedTechnician.value = order.value?.assigned_to_technician_id ?? ''
  } catch (cause) {
    actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally {
    techniciansLoading.value = false
  }
}

function isVersionConflict(cause: unknown) {
  const e = cause as { message?: string; code?: string } | null
  return /version mismatch|conflict|40001/i.test(`${e?.message ?? cause} ${e?.code ?? ''}`)
}

async function submitAssignment() {
  if (!order.value || !selectedTechnician.value || !canAssign.value) return
  actionLoading.value = true
  actionError.value = ''
  notice.value = ''
  try {
    await assignWorkOrder(order.value, selectedTechnician.value)
    assignDialogOpen.value = false
      notice.value = t('workOrders.assignedSuccess')
    await load(true)
  } catch (cause) {
    if (isVersionConflict(cause)) {
      await load(true)
      notice.value = t('workOrders.conflict')
    } else actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally {
    actionLoading.value = false
  }
}


function toggleRepairCategory(cat: string) {
  if (repairCategories.value.includes(cat)) {
    repairCategories.value = repairCategories.value.filter((c) => c !== cat)
  } else {
    repairCategories.value = [...repairCategories.value, cat]
  }
  if (repairFailureCode.value && repairCategories.value.length) {
    const valid = filteredFailureCodes.value.some((fc) => fc.code === repairFailureCode.value)
    if (!valid) repairFailureCode.value = ''
  }
}

async function handleStartRepair() {
  if (!order.value) return
  actionLoading.value = true; actionError.value = ''; notice.value = ''
  try {
    await startWorkOrder(order.value)
    notice.value = t('workOrders.repairStartedSuccess')
    await load(true)
  } catch (cause) {
    actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally { actionLoading.value = false }
}

/** A maintenance lead begins at once, without giving the work out first. With two trades their own one starts. */
const canStartNow = computed(() => leadsWaiting.value && !otherTrade.value && isLead.value && config.can('order_execute') && (twoTrades.value ? tracksToStart.value.length > 0 : !isAssignee.value))
const tracksToStart = computed(() => specialtyTracks.value.filter((tr) => ['open', 'assigned'].includes(tr.status) && leadsTrack(tr)))
async function startNow() {
  if (!order.value || !auth.user?.id) return
  actionLoading.value = true; actionError.value = ''; notice.value = ''
  try {
    if (twoTrades.value) for (const tr of tracksToStart.value) await startSpecialtyTrack(order.value.id, tr.specialty)
    else await startWorkOrder(order.value)
    notice.value = t('workOrders.repairStartedSuccess')
    await load(true)
  } catch (cause) {
    actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally { actionLoading.value = false }
}

/** It runs and the same person may close: one press does both. */
const closesToo = computed(() => testRunOutcome.value === 'fixed' && config.can('order_close') && !hasIncompleteTracks.value && !(config.orderFlow.reviewer_must_differ && isAssignee.value))
async function handleConfirmTestRun(andClose = false) {
  if (!order.value) return
  if (testRunOutcome.value !== 'fixed' && !testRunComments.value.trim()) {
    actionError.value = t('workOrders.testRunCommentsRequired')
    return
  }
  actionLoading.value = true; actionError.value = ''; notice.value = ''
  try {
    await confirmTestRun(order.value, { outcome: testRunOutcome.value, comments: testRunComments.value })
    if (andClose) {
      await load(true)
      await closeWorkOrder(order.value, testRunComments.value)
    }
    testRunComments.value = ''
    testRunOutcome.value = 'fixed'
    notice.value = t(andClose ? 'workOrders.closedSuccess' : 'workOrders.testRunSuccess')
    await load(true)
  } catch (cause) {
    await load(true)
    actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally { actionLoading.value = false }
}

async function handleHandOver() {
  const trade = handOverTo.value
  if (!order.value || !trade) return
  const ar = locale.locale === 'ar'
  if (!window.confirm(ar ? 'البلاغ هيرجع جديد عند التخصص التاني، ومدة العطل تفضل محسوبة. تأكيد؟' : 'The fault goes to the other trade as a new report. The stop keeps counting. Continue?')) return
  actionLoading.value = true; actionError.value = ''; notice.value = ''
  try {
    await handOverWorkOrder(order.value.id, trade)
    notice.value = ar ? 'اتحوّل البلاغ' : 'Handed over'
    await load(true)
  } catch (cause) {
    await load(true)
    actionError.value = friendlyError(cause, ar)
  } finally { actionLoading.value = false }
}

async function faultIsBack() {
  testRunOutcome.value = 'not_fixed'
  testRunComments.value = testRunComments.value.trim() || (locale.locale === 'ar' ? 'العطل رجع' : 'The fault is back')
  await handleConfirmTestRun(false)
}

async function handleCompleteRepair() {
  if (!order.value) return
  actionLoading.value = true; actionError.value = ''; notice.value = ''
  try {
    const dt = repairDowntime.value.trim() === '' ? null : Number(repairDowntime.value)
    await completeWorkOrder(order.value, {
      rootCause: repairRootCause.value,
      actionsTaken: repairActions.value,
      failureCode: repairFailureCode.value || null,
      downtimeMinutes: dt,
      failureCategories: repairCategories.value,
    })
    notice.value = t('workOrders.repairCompletedSuccess')
    await load(true)
  } catch (cause) {
    actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally { actionLoading.value = false }
}

async function handleAssignTrack(track: SpecialtyTrack) {
  if (!order.value) return
  const assignee = trackAssignee.value[track.specialty] || auth.user?.id
  if (!assignee) return
  actionLoading.value = true; actionError.value = ''; notice.value = ''
  try {
    await assignSpecialtyTrack(order.value.id, track.specialty, assignee)
    notice.value = t('workOrders.assignedSuccess')
    await load(true)
  } catch (cause) {
    actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally { actionLoading.value = false }
}

async function handleStartTrack(track: SpecialtyTrack) {
  if (!order.value) return
  actionLoading.value = true; actionError.value = ''; notice.value = ''
  try {
    await startSpecialtyTrack(order.value.id, track.specialty)
    notice.value = t('workOrders.repairStartedSuccess')
    await load(true)
  } catch (cause) {
    actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally { actionLoading.value = false }
}

async function handleCompleteTrack(track: SpecialtyTrack) {
  if (!order.value) return
  const rootCause = (trackRootCause.value[track.specialty] ?? '').trim()
  const actionsTaken = (trackActions.value[track.specialty] ?? '').trim()
  if (!rootCause && config.orderFlow.require_root_cause) {
    actionError.value = t('workOrders.trackRequiredFields')
    return
  }
  actionLoading.value = true; actionError.value = ''; notice.value = ''
  try {
    const rawDur = (trackDuration.value[track.specialty] ?? '').trim()
    await completeSpecialtyTrack({
      woId: order.value.id,
      specialty: track.specialty,
      rootCause,
      actionsTaken,
      failureCode: trackFailureCode.value[track.specialty] || null,
      durationMinutes: rawDur === '' ? null : Number(rawDur),
      notes: trackNotes.value[track.specialty] || null,
    })
    notice.value = t('workOrders.repairCompletedSuccess')
    await load(true)
  } catch (cause) {
    actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally { actionLoading.value = false }
}

async function submitClose() {
  if (!order.value || !canClose.value) return
  actionLoading.value = true
  actionError.value = ''
  notice.value = ''
  try {
    await closeWorkOrder(order.value, closeComments.value)
    closeDialogOpen.value = false
    closeComments.value = ''
      notice.value = t('workOrders.closedSuccess')
    await load(true)
  } catch (cause) {
    if (isVersionConflict(cause)) {
      await load(true)
      notice.value = t('workOrders.conflict')
    } else actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally {
    actionLoading.value = false
  }
}

async function submitReject() {
  if (!order.value || !canClose.value || !rejectReason.value.trim()) return
  actionLoading.value = true
  actionError.value = ''
  notice.value = ''
  try {
    await rejectCompletion(order.value, rejectReason.value)
    rejectDialogOpen.value = false
    rejectReason.value = ''
    notice.value = t('workOrders.rejectedSuccess')
    await load(true)
  } catch (cause) {
    if (isVersionConflict(cause)) {
      await load(true)
      notice.value = t('workOrders.conflict')
    } else actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally {
    actionLoading.value = false
  }
}

async function submitReopen() {
  if (!order.value || !canReopen.value || !reopenReason.value.trim()) return
  actionLoading.value = true
  actionError.value = ''
  notice.value = ''
  try {
    await reopenWorkOrder(order.value, reopenReason.value)
    reopenDialogOpen.value = false
    reopenReason.value = ''
    notice.value = t('workOrders.reopenedSuccess')
    await load(true)
  } catch (cause) {
    if (isVersionConflict(cause)) {
      await load(true)
      notice.value = t('workOrders.conflict')
    } else actionError.value = friendlyError(cause, locale.locale === 'ar')
  } finally {
    actionLoading.value = false
  }
}

watch(() => route.params.id, async () => {
  if (supabase && detailChannel) {
    await supabase.removeChannel(detailChannel)
    detailChannel = null
  }
  realtimeConnected.value = false
  await load()

  const rawId = route.params.id
  const id = Array.isArray(rawId) ? rawId[0] : rawId
  if (!supabase || typeof id !== 'string' || !id) return

  detailChannel = liveChannel(`wo-detail-${id}`)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'work_orders', filter: `id=eq.${id}` }, () => liveRefresh.request())
    .on('postgres_changes', { event: '*', schema: 'public', table: 'work_order_events', filter: `work_order_id=eq.${id}` }, () => liveRefresh.request())
    .subscribe((status) => { realtimeConnected.value = status === 'SUBSCRIBED' })
}, { immediate: true })

onUnmounted(() => { liveRefresh.dispose();
  if (supabase && detailChannel) void supabase.removeChannel(detailChannel)
})
</script>

<template>
  <section :dir="locale.direction">
    <RouterLink to="/work-orders" class="mb-4 inline-flex items-center gap-2 rounded-lg px-2 py-1 text-sm font-semibold text-brand-dark transition-colors hover:bg-brand-50"><component :is="locale.direction === 'rtl' ? ArrowRight : ArrowLeft" :size="16" />{{ t('workOrders.back') }}</RouterLink>

    <p v-if="loading" class="panel p-6 text-slate-500" role="status">{{ t('workOrders.loadingDetail') }}</p>
    <p v-else-if="error" class="rounded-lg bg-red-50 p-4 text-red-700" role="alert">{{ error }}</p>
    <div v-else-if="notFound || !order" class="rounded-xl border border-dashed bg-white p-8 text-center text-slate-500">{{ t('workOrders.notFound') }}</div>
    <template v-else>
      <div v-if="notice || actionError" class="mb-4 space-y-2">
        <p v-if="notice" class="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-800" role="status">{{ notice }}</p>
        <p v-if="actionError" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ actionError }}</p>
      </div>
      <header class="page-head !mb-0 !block">
        <div class="flex flex-wrap items-start justify-between gap-4">
          <div class="flex min-w-0 items-start gap-4"><IsoIcon :name="isoForOrder(order.type, order.failure_categories ?? [])" :tone="['completed', 'verified', 'verifiedClosed'].includes(order.status) ? '#1F9D72' : '#F04E37'" :size="72" /><div class="min-w-0">
            <span class="code-plate !text-sm">{{ order.code }}</span>
            <h1 class="mt-1">{{ order.title }}</h1>
            <div class="mt-2 flex flex-wrap items-center gap-2">
              <span class="rounded-full px-3 py-1 text-xs font-semibold" :class="statusClass(order.status)">{{ statusLabel(order.status, locale.locale) }}</span>
              <span class="rounded-full px-3 py-1 text-xs font-semibold" :class="priorityInfo(order.priority, locale.locale).className">{{ priorityInfo(order.priority, locale.locale).label }}</span>
              <span v-if="order.running_percent && ['open', 'assigned', 'inProgress', 'pendingParts'].includes(order.status)" class="rounded-full bg-cyan-700 px-3 py-1 text-xs font-bold text-white">{{ partialLabel(order.running_percent, locale.locale) }}</span>
              <span v-if="isOtherDeptReadOnly" class="rounded-full bg-amber-100 px-3 py-1 text-xs font-bold text-amber-800">{{ t('workOrders.otherDeptReadOnly') }}</span>
              <span class="text-xs text-slate-500">{{ t('workOrders.createdOn') }} {{ formatDateTime(order.created_at, locale.locale) }}</span>
            </div>
          </div></div>
          <!-- One primary (coral) action for the next step; the rest are outlined. Visibility rules unchanged. -->
          <div class="flex flex-wrap items-center gap-2">
            <button v-if="canClose && !canConfirmTestRun" class="btn-primary" @click="closeDialogOpen = true; actionError = ''">{{ t('workOrders.approveAndClose') }}</button>
            <button v-if="canClose && !canConfirmTestRun" class="btn-danger" @click="rejectDialogOpen = true; actionError = ''">{{ t('workOrders.reject') }}</button>
            <button v-if="canStartNow" :disabled="actionLoading" class="btn-primary" data-testid="start-now" @click="startNow">{{ locale.locale === 'ar' ? 'ابدأ الإصلاح' : 'Start the repair' }}</button>
            <button v-if="canAssign" :class="canClose || canStartNow ? 'btn-outline' : 'btn-primary'" @click="openAssignDialog">{{ order.assigned_to_technician_id ? t('workOrders.changeTech') : t('workOrders.assign') }}</button>
            <button v-if="canReopen" class="btn-outline" @click="reopenDialogOpen = true; actionError = ''">{{ t('workOrders.reopen') }}</button>
          </div>
        </div>
        <ol class="mt-5 flex w-full items-start" :aria-label="t('workOrders.lifecycle')">
          <li v-for="(step, i) in trackerSteps" :key="step.label" class="flex min-w-0 flex-1 flex-col items-center text-center" :aria-current="step.next ? 'step' : undefined">
            <span class="flex w-full items-center">
              <span class="h-0.5 flex-1" :class="i === 0 ? 'bg-transparent' : step.done || step.next ? 'bg-emerald-500' : 'bg-slate-200'"></span>
              <span class="grid h-6 w-6 shrink-0 place-items-center rounded-full border-2" :class="step.done ? 'border-emerald-500 bg-emerald-500 text-white' : step.next ? 'border-brand' : 'border-slate-200'"><Check v-if="step.done" :size="14" :stroke-width="3" /><span v-else-if="step.next" class="h-2 w-2 rounded-full bg-brand"></span></span>
              <span class="h-0.5 flex-1" :class="i === trackerSteps.length - 1 ? 'bg-transparent' : step.done ? 'bg-emerald-500' : 'bg-slate-200'"></span>
            </span>
            <span class="mt-1 text-xs font-semibold leading-tight" :class="step.done || step.next ? 'text-brand-navy' : 'text-slate-500'">{{ step.label }}</span>
            <span v-if="step.at" class="text-[11px] text-slate-500">{{ trackerTime(step.at) }}</span>
          </li>
        </ol>
      </header>

      <WoField class="mt-4" :order="order" :on-the-job="onTheJob || config.can('order_assign')" :can-assign="config.can('order_assign')" :helpers-on="config.technicianAssign" :can-run="onTheJob || config.can('order_assign') || (config.can('order_test') && isProductionScoped(auth.role) && deptScope.canActOnDept(machine?.department ?? null))" :can-hold="config.orderFlow.allow_pending_parts" :technicians="technicians" :people="people" @changed="load(true)" />
      <div v-if="handOverTo" class="mt-3 flex justify-end">
        <button type="button" class="btn-outline" data-testid="hand-over" :disabled="actionLoading" @click="handleHandOver">
          {{ handOverTo === 'electrical' ? (locale.locale === 'ar' ? 'حوّلها كهرباء' : 'Hand to electrical') : (locale.locale === 'ar' ? 'حوّلها ميكانيكا' : 'Hand to mechanical') }}
        </button>
      </div>
      <FlowTrail :id="order.id" subject="order" :version="order.version" class="mt-4" @answered="load(true)" />

      <div
        v-if="order.acknowledged_at"
        class="mt-4 flex flex-wrap items-center justify-between gap-2 rounded-xl border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-900"
      >
        <div class="flex flex-wrap items-center gap-2">
          <span class="inline-flex h-2 w-2 rounded-full bg-emerald-600"></span>
          <span class="font-bold">
            {{ locale.locale === 'ar' ? 'الصيانة استلمت البلاغ' : 'Received by Maintenance' }}
          </span>
          <span class="text-emerald-800">
            · {{ personName(order.acknowledged_by) }}
            · {{ formatDateTime(order.acknowledged_at, locale.locale) }}
            <template v-if="ackDelayMinutes !== null">
              · {{ locale.locale === 'ar' ? `بعد ${ackDelayMinutes} دقيقة` : `after ${ackDelayMinutes}m` }}
            </template>
          </span>
        </div>
      </div>
      <div
        v-else-if="order.status === 'open'"
        class="mt-4 flex items-center gap-2 rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-sm font-semibold text-amber-900"
      >
        <span class="inline-flex h-2 w-2 rounded-full bg-amber-500"></span>
        <span>
          {{ locale.locale === 'ar' ? 'لسه محدش من الصيانة فتح البلاغ' : 'Maintenance has not opened this report yet' }}
        </span>
      </div>

      <div class="mt-4 grid gap-5 xl:grid-cols-[1.5fr_1fr]">
        <div class="space-y-5">
          <section class="panel p-5">
            <h2 class="mb-4 flex items-center gap-2 text-lg font-extrabold text-brand-navy">{{ t('workOrders.details') }}</h2>
            <p dir="auto" class="whitespace-pre-wrap leading-7 text-slate-700">{{ order.description || t('workOrders.noDescription') }}</p>
            <dl class="mt-5 grid gap-4 border-t pt-4 sm:grid-cols-2">
              <div><dt class="text-xs text-slate-500">{{ t('workOrders.machine') }}</dt><dd class="mt-1 font-semibold">{{ machine ? `${machine.code} — ${machine.name}` : shortId(order.machine_id) }}</dd></div>
              <div><dt class="text-xs text-slate-500">{{ t('workOrders.department') }}</dt><dd class="mt-1 font-semibold">{{ departmentLabel(machine?.department, locale.locale) }}</dd></div>
              <div><dt class="text-xs text-slate-500">{{ t('workOrders.type') }}</dt><dd class="mt-1 font-semibold">{{ typeLabel(order.type, locale.locale) }}</dd></div>
              <div><dt class="text-xs text-slate-500">{{ t('workOrders.priority') }}</dt><dd class="mt-1 font-semibold">{{ priorityInfo(order.priority, locale.locale).label }}</dd></div>
              <div><dt class="text-xs text-slate-500">{{ t('workOrders.reporter') }}</dt><dd class="mt-1 font-semibold">{{ personName(order.reported_by) }}</dd></div>
              <div><dt class="text-xs text-slate-500">{{ t('workOrders.technician') }}</dt><dd class="mt-1 font-semibold">{{ personName(order.assigned_to_technician_id) }}</dd></div>
              <div><dt class="text-xs text-slate-500">{{ t('workOrders.started') }}</dt><dd class="mt-1 font-semibold">{{ formatDateTime(order.started_at, locale.locale) }}</dd></div>
              <div><dt class="text-xs text-slate-500">{{ t('workOrders.completed') }}</dt><dd class="mt-1 font-semibold">{{ formatDateTime(order.completed_at, locale.locale) }}</dd></div>
              <div><dt class="text-xs text-slate-500">{{ t('workOrders.closed') }}</dt><dd class="mt-1 font-semibold">{{ formatDateTime(order.closed_at, locale.locale) }}</dd></div>
              <div>
                <dt class="text-xs text-slate-500">{{ t('workOrders.failureCode') }}</dt>
                <dd class="mt-1 flex flex-wrap items-center gap-2 font-semibold">
                  <template v-if="failureCodeDisplay">
                    <span dir="ltr" class="rounded bg-slate-100 px-2 py-0.5 font-mono text-xs text-brand-navy">{{ failureCodeDisplay.code }}</span>
                    <span v-if="failureCodeDisplay.label">{{ failureCodeDisplay.label }}</span>
                  </template>
                  <span v-else>—</span>
                </dd>
              </div>
              <div><dt class="text-xs text-slate-500">{{ t('workOrders.downtimeMinutes') }}</dt><dd class="mt-1 font-semibold">{{ order.downtime_minutes !== null && order.downtime_minutes !== undefined ? `${order.downtime_minutes} ${t('reports.minuteUnit')}` : '—' }}</dd></div>
              <div v-if="order.failure_categories?.length" class="sm:col-span-2">
                <dt class="text-xs text-slate-500">{{ t('workOrders.failureCategories') }}</dt>
                <dd class="mt-1.5 flex flex-wrap gap-1.5">
                  <span v-for="cat in order.failure_categories" :key="cat" class="rounded-full bg-brand-50 px-2.5 py-0.5 text-xs font-bold text-brand-dark">{{ t(`workOrders.categories.${cat}`) }}</span>
                </dd>
              </div>
            </dl>
            <div v-if="order.review_note" class="mt-4 rounded-xl border border-amber-200 bg-amber-50 p-3.5 text-sm text-amber-900">
              <p class="text-xs font-bold uppercase tracking-wide text-amber-700">{{ t('workOrders.reviewNote') }}</p>
              <p dir="auto" class="mt-1 whitespace-pre-wrap leading-6">{{ order.review_note }}</p>
            </div>
          </section>

          <section v-if="canConfirmTestRun" class="panel border-sky-200 bg-sky-50/40 p-5">
            <h2 class="mb-4 flex items-center gap-2 text-lg font-extrabold text-brand-navy">{{ t('workOrders.confirmTestRunTitle') }}</h2>
            <div class="grid gap-3">
              <button type="button" class="rounded-lg bg-red-600 px-3 py-3 text-sm font-extrabold text-white" data-testid="fault-back" :disabled="actionLoading" @click="faultIsBack">{{ locale.locale === 'ar' ? 'العطل رجع' : 'The fault is back' }}</button>
              <div class="flex flex-wrap gap-2">
                <button type="button" class="rounded-lg border px-3 py-2 text-xs font-bold transition" :class="testRunOutcome === 'fixed' ? 'border-emerald-600 bg-emerald-600 text-white' : 'border-slate-300 bg-white text-slate-700'" @click="testRunOutcome = 'fixed'">{{ t('workOrders.testRunFixed') }}</button>
                <button type="button" class="rounded-lg border px-3 py-2 text-xs font-bold transition" :class="testRunOutcome === 'needs_followup' ? 'border-amber-600 bg-amber-600 text-white' : 'border-slate-300 bg-white text-slate-700'" @click="testRunOutcome = 'needs_followup'">{{ t('workOrders.testRunFollowup') }}</button>
                <button type="button" class="rounded-lg border px-3 py-2 text-xs font-bold transition" :class="testRunOutcome === 'not_fixed' ? 'border-red-600 bg-red-600 text-white' : 'border-slate-300 bg-white text-slate-700'" @click="testRunOutcome = 'not_fixed'">{{ t('workOrders.testRunNotFixed') }}</button>
              </div>
              <label class="grid gap-1 text-xs font-bold text-slate-600">
                {{ t('workOrders.testRunComments') }}
                <textarea v-model="testRunComments" rows="2" class="rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm font-normal" />
              </label>
              <div class="flex flex-wrap justify-end gap-2">
                <button type="button" :disabled="actionLoading" :class="closesToo ? 'btn-outline' : 'btn-blue'" @click="handleConfirmTestRun(false)">{{ t('workOrders.confirmTestRunBtn') }}</button>
                <button v-if="closesToo" type="button" :disabled="actionLoading" class="btn-primary" data-testid="works-close" @click="handleConfirmTestRun(true)"><Check :size="15" />{{ locale.locale === 'ar' ? 'شغالة، اقفل البلاغ' : 'It works, close it' }}</button>
              </div>
            </div>
          </section>

          <section v-if="canExecuteRepair" class="panel p-5">
            <h2 class="mb-4 flex items-center gap-2 text-lg font-extrabold text-brand-navy">{{ t('workOrders.repairFormTitle') }}</h2>
            <div v-if="order.status === 'assigned'" class="flex flex-wrap items-center gap-3">
              <button type="button" :disabled="actionLoading" class="btn-primary !px-5 !py-2.5 !text-sm" @click="handleStartRepair">{{ actionLoading ? t('workOrders.starting') : t('workOrders.startRepair') }}</button>
            </div>
            <form v-else class="space-y-4" @submit.prevent="handleCompleteRepair">
              <template v-if="!twoTrades">
              <div>
                <p class="mb-1.5 text-xs font-bold text-slate-600">{{ t('workOrders.failureCategories') }}</p>
                <div class="flex flex-wrap gap-2">
                  <button
                    v-for="cat in FAILURE_CATEGORIES"
                    :key="cat"
                    type="button"
                    class="rounded-full border px-3 py-1 text-xs font-bold transition"
                    :class="repairCategories.includes(cat) ? 'border-brand bg-brand text-white' : 'border-slate-200 bg-slate-50 text-slate-600 hover:border-brand'"
                    @click="toggleRepairCategory(cat)"
                  >{{ t(`workOrders.categories.${cat}`) }}</button>
                </div>
              </div>
              <div class="grid gap-4 sm:grid-cols-2">
                <label class="block text-sm font-medium">{{ t('workOrders.failureCode') }}<span v-if="!config.orderFlow.require_failure_code" class="text-slate-500"> {{ optional }}</span>
                  <select v-model="repairFailureCode" class="form-control mt-1.5" :required="config.orderFlow.require_failure_code && ['breakdown', 'corrective'].includes(order.type)">
                    <option value="">{{ t('workOrders.selectFailureCode') }}</option>
                    <option v-for="fc in filteredFailureCodes" :key="fc.code" :value="fc.code">{{ fc.code }} — {{ locale.locale === 'ar' ? fc.name_ar : fc.name_en }}</option>
                  </select>
                </label>
                <label class="block text-sm font-medium">{{ t('workOrders.downtimeMinutes') }}
                  <input v-model="repairDowntime" type="number" min="0" class="form-control mt-1.5" :placeholder="t('workOrders.downtimeOptionalHint')" />
                </label>
              </div>
              <div class="grid gap-4 md:grid-cols-2">
                <label class="block text-sm font-medium">{{ t('workOrders.root') }}
                  <textarea v-model="repairRootCause" rows="3" maxlength="2000" class="form-control mt-1.5" :required="config.orderFlow.require_root_cause && !['preventive', 'inspection'].includes(order.type)" />
                </label>
                <label class="block text-sm font-medium">{{ t('workOrders.actions') }}<span v-if="!asksActions" class="text-slate-500"> {{ optional }}</span>
                  <textarea v-model="repairActions" rows="3" maxlength="2000" class="form-control mt-1.5" :required="asksActions" />
                </label>
              </div>
              </template>
              <p v-if="checksLeft" class="rounded-lg bg-amber-50 px-3 py-2 text-sm font-bold text-amber-900">{{ locale.locale === 'ar' ? `فاضل ${checksLeft} بند في الفحص تحت` : `${checksLeft} checks left below` }}</p>
              <div class="flex flex-wrap items-center gap-2 pt-1">
                <button v-if="!twoTrades" type="submit" :disabled="actionLoading || checksLeft > 0" class="rounded-xl bg-emerald-700 px-5 py-2.5 text-sm font-bold text-white disabled:opacity-50">{{ actionLoading ? t('workOrders.completing') : t('workOrders.completeRepair') }}</button>
              </div>
            </form>
          </section>

          <section v-if="twoTrades" data-testid="specialty-tracks-panel" class="panel p-5">
            <div class="mb-4 flex items-center justify-between gap-3">
              <h2 class="flex items-center gap-2 text-lg font-extrabold text-brand-navy">{{ t('workOrders.specialtyTracksTitle') }}</h2>
              <span v-if="hasIncompleteTracks" class="rounded-full bg-amber-100 px-2.5 py-1 text-xs font-bold text-amber-800">{{ t('workOrders.tracksIncompleteHint') }}</span>
            </div>
            <div class="grid gap-4 md:grid-cols-2">
              <div v-for="tr in specialtyTracks" :key="tr.id" :data-testid="`track-card-${tr.specialty}`" class="rounded-xl border border-slate-200 bg-slate-50/70 p-4 space-y-3">
                <div class="flex items-center justify-between gap-2">
                  <span class="font-bold text-brand-navy">{{ t(`workOrders.breakdownTypes.${tr.specialty}`) }}</span>
                  <span class="rounded-full px-2.5 py-0.5 text-xs font-bold" :class="statusClass(tr.status)">{{ statusLabel(tr.status, locale.locale) }}</span>
                </div>
                <dl class="grid grid-cols-2 gap-2 text-xs text-slate-600">
                  <div><dt class="font-semibold">{{ t('workOrders.assignee') }}</dt><dd>{{ personName(tr.assigned_to) }}</dd></div>
                  <div><dt class="font-semibold">{{ t('workOrders.downtimeMinutes') }}</dt><dd>{{ tr.duration_minutes != null ? `${tr.duration_minutes} ${t('reports.minuteUnit')}` : '—' }}</dd></div>
                  <div><dt class="font-semibold">{{ t('workOrders.started') }}</dt><dd>{{ formatDateTime(tr.started_at, locale.locale) }}</dd></div>
                  <div><dt class="font-semibold">{{ t('workOrders.completed') }}</dt><dd>{{ formatDateTime(tr.completed_at, locale.locale) }}</dd></div>
                </dl>
                <div v-if="tr.status === 'completed'" class="space-y-1 rounded-lg bg-white p-2.5 text-xs text-slate-700">
                  <p v-if="tr.failure_code"><b>{{ t('workOrders.failureCode') }}:</b> {{ tr.failure_code }}</p>
                  <p v-if="tr.root_cause"><b>{{ t('workOrders.root') }}:</b> {{ tr.root_cause }}</p>
                  <p v-if="tr.actions_taken"><b>{{ t('workOrders.actions') }}:</b> {{ tr.actions_taken }}</p>
                  <p v-if="tr.notes"><b>{{ t('workOrders.notesLabel') }}:</b> {{ tr.notes }}</p>
                </div>
                <div v-else class="space-y-2">
                  <div v-if="canAssignTrack(tr)" class="flex flex-wrap items-center gap-2">
                    <select v-model="trackAssignee[tr.specialty]" class="form-control min-w-0 flex-1 !py-1.5 !text-xs">
                      <option value="">{{ t('workOrders.selectTechnician') }}</option>
                      <option v-for="tech in technicians" :key="tech.id" :value="tech.id">{{ tech.full_name }} — {{ [specialtyLabel(tech.specialty, locale.locale), loadText(tech, locale.locale)].filter(Boolean).join(' · ') }}</option>
                    </select>
                    <button type="button" :disabled="actionLoading || !trackAssignee[tr.specialty]" class="rounded-lg bg-brand px-3 py-1.5 text-xs font-bold text-white disabled:opacity-50" @click="handleAssignTrack(tr)">{{ t('workOrders.assign') }}</button>
                  </div>
                  <div v-if="canExecuteTrack(tr)" class="space-y-2 pt-1">
                    <button v-if="tr.status !== 'inProgress'" type="button" :disabled="actionLoading" class="rounded-lg bg-brand px-3 py-1.5 text-xs font-bold text-white disabled:opacity-50" @click="handleStartTrack(tr)">{{ t('workOrders.startRepair') }}</button>
                    <template v-else>
                      <label class="block text-xs font-bold text-slate-700">{{ locale.locale === 'ar' ? 'سبب العطل' : 'Cause of the fault' }}
                        <textarea v-model="trackRootCause[tr.specialty]" rows="3" maxlength="2000" class="form-control mt-1 !text-sm" />
                      </label>
                      <details class="rounded-lg border border-slate-200 bg-white p-2.5" :open="config.orderFlow.require_failure_code">
                        <summary class="cursor-pointer text-xs font-bold text-slate-600">{{ locale.locale === 'ar' ? 'تفاصيل زيادة' : 'More details' }} {{ config.orderFlow.require_failure_code ? '' : optional }}</summary>
                        <div class="mt-2 space-y-2">
                          <textarea v-model="trackActions[tr.specialty]" rows="2" class="form-control !py-1.5 !text-xs" :placeholder="t('workOrders.actions')" :aria-label="t('workOrders.actions')" />
                          <select v-model="trackFailureCode[tr.specialty]" class="form-control !py-1.5 !text-xs" :aria-label="t('workOrders.failureCode')">
                            <option value="">{{ t('workOrders.selectFailureCode') }}</option>
                            <option v-for="fc in failureCodes.filter((f) => f.category === tr.specialty)" :key="fc.code" :value="fc.code">{{ fc.code }} — {{ locale.locale === 'ar' ? fc.name_ar : fc.name_en }}</option>
                          </select>
                          <input v-model="trackDuration[tr.specialty]" type="number" min="0" class="form-control !py-1.5 !text-xs" :placeholder="t('workOrders.downtimeMinutes')" :aria-label="t('workOrders.downtimeMinutes')" />
                          <input v-model="trackNotes[tr.specialty]" class="form-control !py-1.5 !text-xs" :placeholder="t('workOrders.notesLabel')" :aria-label="t('workOrders.notesLabel')" />
                        </div>
                      </details>
                      <p class="text-xs text-slate-500">{{ locale.locale === 'ar' ? 'الصور والصوت من خانة "الصور والصوت" تحت.' : 'Add photos and sounds in the box below.' }}</p>
                      <button type="button" :disabled="actionLoading" class="rounded-lg bg-emerald-700 px-3 py-1.5 text-xs font-bold text-white disabled:opacity-50" @click="handleCompleteTrack(tr)">{{ t('workOrders.completeRepair') }}</button>
                    </template>
                  </div>
                </div>
              </div>
            </div>
          </section>

          <section v-if="order.root_cause || order.actions_taken" class="panel p-5">
            <h2 class="mb-4 flex items-center gap-2 text-lg font-extrabold text-brand-navy">{{ t('workOrders.rootActions') }}</h2>
            <div class="grid gap-4 md:grid-cols-2">
              <div class="rounded-lg bg-slate-50 p-4"><h3 class="text-sm font-semibold text-slate-600">{{ t('workOrders.root') }}</h3><p dir="auto" class="mt-2 whitespace-pre-wrap text-sm leading-6">{{ order.root_cause || t('workOrders.notEntered') }}</p></div>
              <div class="rounded-lg bg-slate-50 p-4"><h3 class="text-sm font-semibold text-slate-600">{{ t('workOrders.actions') }}</h3><p dir="auto" class="mt-2 whitespace-pre-wrap text-sm leading-6">{{ order.actions_taken || t('workOrders.notEnteredF') }}</p></div>
            </div>
          </section>

          <WoPmReadings v-if="order.pm_template_id" :work-order-id="order.id" :pm-template-id="order.pm_template_id" :can-record="onTheJob && working" @left="checksLeft = $event" />

          <section v-if="voiceNoteSignedUrl" class="panel p-5">
            <h2 class="mb-3 flex items-center gap-2 text-lg font-extrabold text-brand-navy">{{ t('workOrders.voiceNote') }}</h2>
            <audio :src="voiceNoteSignedUrl" controls class="w-full" />
          </section>

          <WoPhotos :work-order-id="order.id" :status="order.status" :can-add="(onTheJob || order.reported_by === auth.user?.id) && order.status !== 'verifiedClosed'" />

          <WoComments :work-order-id="order.id" />

          <section class="panel p-5">
            <div class="mb-4 flex items-center justify-between gap-3">
              <div class="flex items-center gap-3"><h2 class="flex items-center gap-2 text-lg font-extrabold text-brand-navy">{{ t('workOrders.events') }}</h2><span class="inline-flex items-center gap-1.5 text-xs" :class="realtimeConnected ? 'text-emerald-700' : 'text-slate-400'"><span class="h-2 w-2 rounded-full" :class="realtimeConnected ? 'bg-emerald-500' : 'bg-slate-300'"></span>{{ realtimeConnected ? t('workOrders.live') : t('workOrders.disconnected') }}</span></div>
              <span class="rounded-full bg-slate-100 px-2.5 py-1 text-xs text-slate-600">{{ events.length }} {{ t('workOrders.eventCount') }}</span>
            </div>
            <div v-if="!events.length" class="rounded-lg border border-dashed p-5 text-center text-sm text-slate-500">{{ t('workOrders.noEvents') }}</div>
            <template v-else><section v-for="group in eventDays" :key="group.day" class="mb-4 last:mb-0">
              <h3 class="mb-3 text-sm font-extrabold text-brand">{{ group.day }}</h3>
              <article v-for="(event, index) in group.events" :key="event.id" class="relative flex gap-3 pb-5 last:pb-0">
                <div class="relative flex w-3 shrink-0 justify-center"><span class="mt-1.5 h-3 w-3 rounded-full" :style="{ background: eventTone(event.event_type) }"></span><span v-if="index < group.events.length - 1" class="absolute bottom-[-6px] top-6 w-0.5 rounded bg-slate-200"></span></div>
                <div class="min-w-0 flex-1">
                  <div class="flex items-baseline justify-between gap-3"><h4 class="font-bold text-slate-900">{{ eventTypeLabel(event.event_type, locale.locale) }}</h4><time class="shrink-0 text-sm font-bold text-slate-700">{{ clock(event.occurred_at || event.received_at) }}</time></div>
                  <p class="text-xs text-slate-500">{{ eventActor(event) }}<template v-if="(event as any).is_cover"> · {{ t('workOrders.coverBadge') }}</template></p>
                  <p v-if="eventNote(event)" class="mt-1 text-sm leading-6 text-slate-700" dir="auto">{{ eventNote(event) }}</p>
                </div>
              </article>
            </section></template>
          </section>
        </div>

        <aside class="space-y-5">
          <WoParts :order-id="order.id" :parts="parts" :can-add="onTheJob && working" :can-return="onTheJob && order.status !== 'verifiedClosed'" :name-of="(id) => personName(id)" @changed="load(true)" />

          <section v-if="chronologyItems.length" class="panel p-5">
            <h2 class="mb-4 flex items-center gap-2 text-lg font-extrabold text-brand-navy">{{ t('workOrders.timeline') }}</h2>
            <dl class="space-y-3">
              <div v-for="item in chronologyItems" :key="item.label" class="flex items-start justify-between gap-3 border-b pb-3 last:border-0 last:pb-0">
                <dt class="text-sm text-slate-500">{{ item.label }}</dt><dd class="text-end text-sm font-semibold">{{ item.value }}</dd>
              </div>
            </dl>
          </section>
        </aside>
      </div>
    </template>

    <div v-if="assignDialogOpen" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="assignDialogOpen = false">
      <section role="dialog" aria-modal="true" aria-labelledby="assign-title" class="w-full max-w-lg rounded-2xl bg-white p-6 shadow-xl">
        <div class="mb-5 flex items-center justify-between gap-3"><h2 id="assign-title" class="text-xl font-bold">{{ t('workOrders.assignTitle') }}</h2><button class="rounded-lg px-3 py-1 text-slate-500 hover:bg-slate-100" aria-label="Close" @click="assignDialogOpen = false">×</button></div>
        <p v-if="techniciansLoading" class="py-5 text-sm text-slate-500" role="status">{{ t('workOrders.loadingTechs') }}</p>
        <template v-else>
          <div class="max-h-80 space-y-1.5 overflow-y-auto" role="radiogroup" :aria-label="t('workOrders.selectTechnician')">
            <label v-for="technician in technicians" :key="technician.id" class="flex cursor-pointer items-center gap-3 rounded-xl border px-3 py-2.5" :class="selectedTechnician === technician.id ? 'border-brand bg-brand-50' : 'border-slate-200 hover:border-brand/40'">
              <input v-model="selectedTechnician" type="radio" name="technician" class="h-4 w-4" :value="technician.id" />
              <span class="min-w-0 flex-1"><b class="block truncate text-sm">{{ technician.full_name }}</b><small class="text-slate-600">{{ specialtyLabel(technician.specialty, locale.locale) }}</small></span>
              <span class="shrink-0 rounded-full px-2.5 py-1 text-xs font-bold" :class="technician.working_on ? 'bg-orange-100 text-orange-900' : technician.orders ? 'bg-slate-100 text-slate-700' : 'bg-emerald-100 text-emerald-900'">{{ loadText(technician, locale.locale) }}</span>
            </label>
          </div>
          <p v-if="!technicians.length" class="mt-3 text-sm text-amber-700">{{ t('workOrders.noTechs') }}</p>
        </template>
        <p v-if="actionError" class="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ actionError }}</p>
        <div class="mt-6 flex justify-end gap-2"><button class="rounded-lg border px-4 py-2 text-sm" @click="assignDialogOpen = false">{{ t('workOrders.cancel') }}</button><button :disabled="actionLoading || techniciansLoading || !selectedTechnician" class="rounded-lg bg-brand px-4 py-2 text-sm font-semibold text-white disabled:opacity-50" @click="submitAssignment">{{ actionLoading ? t('workOrders.assigning') : t('workOrders.confirmAssign') }}</button></div>
      </section>
    </div>

    <div v-if="closeDialogOpen" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="closeDialogOpen = false">
      <section role="dialog" aria-modal="true" aria-labelledby="close-title" class="w-full max-w-xl rounded-2xl bg-white p-6 shadow-xl">
        <div class="mb-5 flex items-center justify-between gap-3"><h2 id="close-title" class="text-xl font-bold">{{ t('workOrders.closeTitle') }}</h2><button class="rounded-lg px-3 py-1 text-slate-500 hover:bg-slate-100" aria-label="Close" @click="closeDialogOpen = false">×</button></div>
        <div class="grid gap-3 rounded-xl bg-slate-50 p-4 text-sm md:grid-cols-2"><div><p class="font-semibold text-slate-600">{{ t('workOrders.root') }}</p><p class="mt-1 whitespace-pre-wrap">{{ order?.root_cause || t('workOrders.notEntered') }}</p></div><div><p class="font-semibold text-slate-600">{{ t('workOrders.actions') }}</p><p class="mt-1 whitespace-pre-wrap">{{ order?.actions_taken || t('workOrders.notEnteredF') }}</p></div></div>
        <label class="mt-4 block text-sm font-medium">{{ t('workOrders.closeNotes') }}<textarea v-model="closeComments" rows="3" maxlength="2000" class="mt-2 block w-full rounded-lg border-slate-300" :placeholder="t('workOrders.closePlaceholder')" /></label>
        <p v-if="actionError" class="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ actionError }}</p>
        <div class="mt-6 flex justify-end gap-2"><button class="rounded-lg border px-4 py-2 text-sm" @click="closeDialogOpen = false">{{ t('workOrders.cancel') }}</button><button :disabled="actionLoading" class="rounded-lg bg-emerald-700 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50" @click="submitClose">{{ actionLoading ? t('workOrders.closing') : t('workOrders.confirmClose') }}</button></div>
      </section>
    </div>

    <div v-if="rejectDialogOpen" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="rejectDialogOpen = false">
      <section role="dialog" aria-modal="true" aria-labelledby="reject-title" class="w-full max-w-lg rounded-2xl bg-white p-6 shadow-xl">
        <div class="mb-5 flex items-center justify-between gap-3"><h2 id="reject-title" class="text-xl font-bold">{{ t('workOrders.rejectTitle') }}</h2><button class="rounded-lg px-3 py-1 text-slate-500 hover:bg-slate-100" aria-label="Close" @click="rejectDialogOpen = false">×</button></div>
        <label class="block text-sm font-medium">{{ t('workOrders.reviewNote') }}<textarea v-model="rejectReason" rows="3" maxlength="2000" class="mt-2 block w-full rounded-lg border-slate-300" :placeholder="t('workOrders.rejectPlaceholder')" /></label>
        <p v-if="actionError" class="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ actionError }}</p>
        <div class="mt-6 flex justify-end gap-2"><button class="rounded-lg border px-4 py-2 text-sm" @click="rejectDialogOpen = false">{{ t('workOrders.cancel') }}</button><button :disabled="actionLoading || !rejectReason.trim()" class="rounded-lg bg-red-600 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50" @click="submitReject">{{ actionLoading ? t('workOrders.rejecting') : t('workOrders.confirmReject') }}</button></div>
      </section>
    </div>

    <div v-if="reopenDialogOpen" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="reopenDialogOpen = false">
      <section role="dialog" aria-modal="true" aria-labelledby="reopen-title" class="w-full max-w-lg rounded-2xl bg-white p-6 shadow-xl">
        <div class="mb-5 flex items-center justify-between gap-3"><h2 id="reopen-title" class="text-xl font-bold">{{ t('workOrders.reopenTitle') }}</h2><button class="rounded-lg px-3 py-1 text-slate-500 hover:bg-slate-100" aria-label="Close" @click="reopenDialogOpen = false">×</button></div>
        <label class="block text-sm font-medium">{{ t('workOrders.reopenReason') }}<textarea v-model="reopenReason" rows="3" maxlength="2000" class="mt-2 block w-full rounded-lg border-slate-300" :placeholder="t('workOrders.reopenPlaceholder')" /></label>
        <p v-if="actionError" class="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ actionError }}</p>
        <div class="mt-6 flex justify-end gap-2"><button class="rounded-lg border px-4 py-2 text-sm" @click="reopenDialogOpen = false">{{ t('workOrders.cancel') }}</button><button :disabled="actionLoading || !reopenReason.trim()" class="rounded-lg bg-amber-600 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50" @click="submitReopen">{{ actionLoading ? t('workOrders.reopening') : t('workOrders.confirmReopen') }}</button></div>
      </section>
    </div>
  </section>
</template>
