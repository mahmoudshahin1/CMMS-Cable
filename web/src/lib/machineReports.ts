import { supabase } from '../api/supabase'
import { safeRandomUUID } from './uuid'

export type MachineReportRow = {
  machine_id: string
  code: string
  name: string
  department: string
  status: string
  calendar_hours: number
  running_hours: number
  downtime_hours: number
  breakdown_count: number
  mechanical_count: number
  electrical_count: number
  both_count: number
  internal_stop_hours: number
  internal_stop_count: number
  finished_count: number
  finished_hours: number
}

export type StopDay = { day: string; department: string; breakdown_hours: number; other_hours: number }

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

const numericFields = [
  'calendar_hours', 'running_hours', 'downtime_hours', 'breakdown_count', 'mechanical_count', 'electrical_count',
  'both_count', 'internal_stop_hours', 'internal_stop_count', 'finished_count', 'finished_hours',
] as const

/** Running, breakdown and internal-stop hours of every machine between two moments. */
export async function fetchMachineReport(from: Date, to: Date): Promise<MachineReportRow[]> {
  if (!supabase) throw new Error('Supabase is not configured')
  const { data, error } = await supabase.rpc('rpc_machine_report', { p_from: from.toISOString(), p_to: to.toISOString(), p_department: null })
  if (error) throw new Error(error.message)
  return ((data ?? []) as MachineReportRow[]).map((row) => {
    const clean = { ...row }
    for (const field of numericFields) clean[field] = Number(row[field]) || 0
    return clean
  })
}

/** Stopped hours per day and department. Days without stops are missing from the result. */
export async function fetchStopDays(fromDay: string, toDay: string): Promise<StopDay[]> {
  if (!supabase) throw new Error('Supabase is not configured')
  const { data, error } = await supabase.rpc('rpc_stop_hours_daily', { p_from: fromDay, p_to: toDay })
  if (error) throw new Error(error.message)
  return ((data ?? []) as StopDay[]).map((row) => ({
    ...row, breakdown_hours: Number(row.breakdown_hours) || 0, other_hours: Number(row.other_hours) || 0,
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
