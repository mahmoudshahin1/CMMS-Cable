import { safeRandomUUID } from '../lib/uuid'
import { supabase } from './supabase'

// Preventive maintenance. The database makes the orders by itself; these calls
// read the calendar, save a plan as one piece, and move or start a single date.

export type EveryUnit = 'day' | 'week' | 'month'
export type PlanItem = { id?: string; label: string; label_en?: string; type: 'numeric' | 'pass_fail'; unit: string | null; min: number | '' | null; max: number | '' | null; required: boolean }
export type PlanPart = { id: string; code: string; name: string; unit: string; quantity: number; on_hand: number }
export type Plan = {
  id: string; name_ar: string; name_en: string; department: string; machine_ids: string[]; every_count: number | null; every_unit: EveryUnit; run_hours: number | null; starts_on: string
  from_completion: boolean; lead_days: number; priority: string; minutes: number | null; technician_id: string | null; technician: string | null; instructions: string; needs_stop: boolean
  follow_up: boolean; is_active: boolean; items: PlanItem[]; parts: PlanPart[]
}
export type ScheduleLine = {
  plan: string; machine: string; code: string; machine_name: string; department: string; due: string; done_at: string | null; run_hours: number | null
  order: string | null; order_code: string | null; order_status: string | null; technician: string | null
}
export type Board = { today: string; plans: Plan[]; schedule: ScheduleLine[]; done: { due: number; done: number; on_time: number } }

const db = () => { if (!supabase) throw new Error('Supabase client is not configured.'); return supabase }
async function call<T>(name: string, params?: Record<string, unknown>): Promise<T> {
  const { data, error } = await db().rpc(name, params)
  if (error) throw error
  return data as T
}
export const fetchBoard = () => call<Board>('rpc_pm_board')
export const savePlan = (p: Record<string, unknown>) => call<string>('rpc_pm_save_plan', { p })
export const setPlan = (id: string, active: boolean, archive = false) => call<null>('rpc_pm_set_plan', { p_id: id, p_active: active, p_archive: archive })
export const moveDate = (plan: string, machine: string, date: string, reason: string) => call<null>('rpc_pm_move', { p_id: plan, p_machine_id: machine, p_date: date, p_reason: reason })
export const orderNow = (plan: string, machine: string) => call<string>('rpc_pm_order_now', { p_id: plan, p_machine_id: machine })

// ---- the checklist of one order ----
export type PmItem = { id: string; label_ar: string; label_en: string; item_type: 'numeric' | 'pass_fail'; unit: string | null; min_value: number | null; max_value: number | null; is_required: boolean }
export type PmReading = { item_id: string; numeric_value: number | null; pass: boolean | null; comment: string | null; is_exception: boolean; recorded_at: string }
const num = (v: unknown) => (v === null || v === undefined ? null : Number(v))

/** The checks an order asks for: today's list, and any older check it already has a reading for. */
export async function fetchChecklist(orderId: string, planId: string): Promise<{ items: PmItem[]; readings: PmReading[] }> {
  const [items, readings] = await Promise.all([
    db().from('pm_template_items').select('*').eq('template_id', planId).order('position'),
    db().from('pm_readings').select('*').eq('work_order_id', orderId),
  ])
  if (items.error) throw items.error
  if (readings.error) throw readings.error
  const done = new Set((readings.data ?? []).map((r) => r.item_id))
  return {
    items: (items.data ?? []).filter((i) => !i.archived_at || done.has(i.id)).map((i) => ({ ...i, min_value: num(i.min_value), max_value: num(i.max_value) })),
    readings: (readings.data ?? []).map((r) => ({ ...r, numeric_value: num(r.numeric_value) })),
  }
}
export const recordReading = (orderId: string, itemId: string, value: { number?: number | null; pass?: boolean | null; comment?: string }) =>
  call<PmReading>('rpc_record_pm_reading', { p_command_id: safeRandomUUID(), p_wo_id: orderId, p_item_id: itemId, p_numeric_value: value.number ?? null, p_pass: value.pass ?? null, p_comment: value.comment ?? null })
