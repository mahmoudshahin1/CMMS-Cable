import { supabase } from '../api/supabase'
import { safeRandomUUID } from './uuid'

export type MachineMonthRow = {
  machine_id: string
  code: string
  name: string
  department: string
  calendar_hours: number
  running_hours: number
  downtime_hours: number
  breakdown_count: number
  mechanical_count: number
  electrical_count: number
  both_count: number
  internal_stop_hours: number
  internal_stop_count: number
}

export type InternalStop = {
  id: string
  machine_id: string
  started_at: string
  ended_at: string
  category: InternalStopCategory
  reason: string
}

export type InternalStopCategory = 'mechanical' | 'electrical' | 'mechanical_electrical' | 'internal'
export const INTERNAL_STOP_CATEGORIES: readonly InternalStopCategory[] = ['internal', 'mechanical', 'electrical', 'mechanical_electrical']

/** First day of a "YYYY-MM" month key as an ISO date. */
export const monthStart = (key: string) => `${key}-01`
export const currentMonthKey = (d = new Date()) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`

export async function fetchMachineMonthReport(monthKey: string, department?: string): Promise<MachineMonthRow[]> {
  if (!supabase) throw new Error('Supabase is not configured')
  const { data, error } = await supabase.rpc('rpc_machine_month_report', { p_month: monthStart(monthKey), p_department: department ?? null })
  if (error) throw new Error(error.message)
  return ((data ?? []) as MachineMonthRow[]).map((r) => ({
    ...r,
    calendar_hours: Number(r.calendar_hours), running_hours: Number(r.running_hours), downtime_hours: Number(r.downtime_hours),
    internal_stop_hours: Number(r.internal_stop_hours),
  }))
}

export async function fetchInternalStops(sinceIso: string): Promise<InternalStop[]> {
  if (!supabase) throw new Error('Supabase is not configured')
  const { data, error } = await supabase.from('machine_internal_stops').select('id, machine_id, started_at, ended_at, category, reason')
    .gte('started_at', sinceIso).order('started_at', { ascending: false }).limit(200)
  if (error) throw new Error(error.message)
  return (data ?? []) as InternalStop[]
}

export async function logInternalStop(input: { machineId: string; startedAt: Date; endedAt: Date; category: InternalStopCategory; reason: string }): Promise<string> {
  if (!supabase) throw new Error('Supabase is not configured')
  const { data, error } = await supabase.rpc('rpc_log_internal_stop', {
    p_command_id: safeRandomUUID(), p_machine_id: input.machineId, p_started_at: input.startedAt.toISOString(),
    p_ended_at: input.endedAt.toISOString(), p_category: input.category, p_reason: input.reason.trim(),
  })
  if (error) throw new Error(error.message)
  return data as string
}

export const fmtHours = (h: number) => `${h.toLocaleString('en', { maximumFractionDigits: 1 })}`
