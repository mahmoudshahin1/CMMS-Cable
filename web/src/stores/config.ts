import { computed, ref } from 'vue'
import { defineStore } from 'pinia'
import { liveChannel, supabase } from '../api/supabase'
import { liveStatusNames } from '../lib/workOrders'

// What the admin has set up, and what the signed-in person may do. The database
// enforces all of it; the pages only use this to show the right buttons and names.

export type TestRun = 'off' | 'optional' | 'required'
export type OrderFlow = {
  test_run: TestRun
  require_root_cause: boolean
  require_failure_code: boolean
  require_photo: boolean
  reviewer_must_differ: boolean
  allow_pending_parts: boolean
  auto_close_hours: number
  names: Record<string, { ar?: string; en?: string }>
}
export type CommonFault = { kind: string; ar: string; en: string }
export type DayKind = { code: string; ar: string; en: string; group: 'present' | 'leave' | 'rest' | 'absent' }
export type AttendanceSettings = { status: 'trial' | 'on' | 'off'; month_start_day: number; rest_days: number[]; kinds: DayKind[] }
export type FeatureState = 'on' | 'trial' | 'off'
type AppConfig = { role: string; acts_as: string; is_admin: boolean; permissions: string[]; can_do_work: string[]; attendance: boolean; settings: Record<string, string> }

export const ORDER_FLOW_DEFAULTS: OrderFlow = {
  test_run: 'optional', require_root_cause: true, require_failure_code: true, require_photo: false,
  reviewer_must_differ: true, allow_pending_parts: true, auto_close_hours: 0, names: {},
}
export const DUE_HOURS_DEFAULTS: Record<string, number> = { critical: 4, high: 24, medium: 72, low: 168 }
export const SHIFT_DEFAULTS = { shift1: '07:30', shift2: '15:30', shift3: '23:30' }

function parse<T>(text: string | undefined, fallback: T): T {
  if (!text) return fallback
  try { return JSON.parse(text) as T } catch { return fallback }
}

export const useConfigStore = defineStore('config', () => {
  const data = ref<AppConfig | null>(null)
  let channel: ReturnType<typeof liveChannel> | null = null
  let owner = ''

  async function load(userId: string) {
    if (!supabase) return
    const { data: next, error } = await supabase.rpc('rpc_app_config')
    if (error) { if (owner !== userId) data.value = null; return }
    owner = userId
    data.value = (next as AppConfig | null) ?? null
    for (const key of Object.keys(liveStatusNames)) delete liveStatusNames[key]
    Object.assign(liveStatusNames, orderFlow.value.names)
    channel ??= liveChannel('web-app-config')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'app_settings' }, () => void load(owner))
      .subscribe()
  }
  function clear() {
    data.value = null
    owner = ''
    if (channel && supabase) void supabase.removeChannel(channel)
    channel = null
  }

  const settings = computed(() => data.value?.settings ?? {})
  const can = (action: string) => Boolean(data.value?.permissions.includes(action))
  const orderFlow = computed<OrderFlow>(() => ({ ...ORDER_FLOW_DEFAULTS, ...parse<Partial<OrderFlow>>(settings.value.order_flow, {}) }))
  const commonFaults = computed(() => parse<CommonFault[]>(settings.value.common_faults, []))
  const stopReasons = computed(() => parse<string[]>(settings.value.internal_stop_reasons, []))
  const internalStops = computed<FeatureState>(() => parse<{ internal_stops?: FeatureState }>(settings.value.features, {}).internal_stops ?? 'trial')
  const attendance = computed(() => parse<AttendanceSettings>(settings.value.attendance, { status: 'off', month_start_day: 17, rest_days: [5], kinds: [] }))
  const shifts = computed(() => parse(settings.value.shifts, SHIFT_DEFAULTS))

  return {
    data, load, clear, settings, can, orderFlow, commonFaults, stopReasons, internalStops, attendance, shifts,
    showAttendance: computed(() => Boolean(data.value?.attendance)),
    workerRoles: computed(() => data.value?.can_do_work ?? []),
  }
})
