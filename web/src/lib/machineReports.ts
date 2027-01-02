import { supabase } from '../api/supabase'
import type { Shift } from './shifts'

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
  /** Set when only the shift and the length are known: the clock times are then not real. */
  shift: Shift | null
  shift_day: string | null
}

export type InternalStopCategory = 'mechanical' | 'electrical' | 'mechanical_electrical' | 'internal'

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
  const { data, error } = await supabase.from('machine_internal_stops').select('id, machine_id, started_at, ended_at, category, reason, shift, shift_day')
    .gte('started_at', sinceIso).order('started_at', { ascending: false }).limit(200)
  if (error) throw new Error(error.message)
  return (data ?? []) as InternalStop[]
}

/** `command` names one press, so sending it again never makes a second stop. */
export async function logInternalStop(input: { command: string; machineId: string; startedAt: Date; endedAt: Date; reason: string }): Promise<string> {
  if (!supabase) throw new Error('Supabase is not configured')
  const { data, error } = await supabase.rpc('rpc_log_internal_stop', {
    p_command_id: input.command, p_machine_id: input.machineId, p_started_at: input.startedAt.toISOString(),
    p_ended_at: input.endedAt.toISOString(), p_category: 'internal', p_reason: input.reason.trim(),
  })
  if (error) throw new Error(error.message)
  return data as string
}

/** A stop known by its shift and length; the server finds it a place inside the shift. */
export async function logShiftStop(input: { command: string; machineId: string; day: string; shift: Shift; minutes: number; reason: string }): Promise<string> {
  if (!supabase) throw new Error('Supabase is not configured')
  const { data, error } = await supabase.rpc('rpc_log_shift_stop', {
    p_command_id: input.command, p_machine_id: input.machineId, p_day: input.day, p_shift: input.shift, p_minutes: input.minutes, p_reason: input.reason.trim(),
  })
  if (error) throw new Error(error.message)
  return data as string
}
