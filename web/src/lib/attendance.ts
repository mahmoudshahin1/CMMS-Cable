import { supabase } from '../api/supabase'
import type { DayKind } from '../stores/config'

// The company month runs from day 17 to day 16 (the admin can change the day).
// It carries the name of the month it ends in: 17 Dec - 16 Jan is January.

export type Employee = { id: string; code: string; name: string; department: string; job_title: string; is_active: boolean; is_sample: boolean }
export type DayCell = { kind: string; overtime_hours: number; note: string }
export type Cells = Record<string, DayCell> // `${employee}|${day}`
export type Totals = { byKind: Record<string, number>; present: number; leave: number; absent: number; rest: number; overtime: number; missing: number }

const iso = (y: number, m: number, d: number) => new Date(Date.UTC(y, m, d)).toISOString().slice(0, 10)
export const cellKey = (employee: string, day: string) => `${employee}|${day}`
export const cairoToday = (now = new Date()) => now.toLocaleDateString('en-CA', { timeZone: 'Africa/Cairo' })
export const weekday = (day: string) => new Date(`${day}T12:00:00Z`).getUTCDay()

/** First day of the company month that holds `day`. */
export function monthStart(day: string, startDay: number): string {
  const [y, m, d] = day.split('-').map(Number) as [number, number, number]
  return iso(y, d >= startDay ? m - 1 : m - 2, startDay)
}
export function shiftMonth(start: string, by: number): string {
  const [y, m, d] = start.split('-').map(Number) as [number, number, number]
  return iso(y, m - 1 + by, d)
}
export function monthDays(start: string): string[] {
  const end = shiftMonth(start, 1)
  const days: string[] = []
  for (let t = Date.parse(start); t < Date.parse(end); t += 864e5) days.push(new Date(t).toISOString().slice(0, 10))
  return days
}

/** What one worker's month adds up to. Days up to today with nothing recorded are "missing". */
export function totalsOf(employee: string, days: string[], cells: Cells, kinds: DayKind[], restDays: number[], today: string): Totals {
  const t: Totals = { byKind: {}, present: 0, leave: 0, absent: 0, rest: 0, overtime: 0, missing: 0 }
  const group = Object.fromEntries(kinds.map((k) => [k.code, k.group]))
  for (const day of days) {
    const cell = cells[cellKey(employee, day)]
    t.overtime += Number(cell?.overtime_hours ?? 0)
    if (cell?.kind) {
      t.byKind[cell.kind] = (t.byKind[cell.kind] ?? 0) + 1
      const g = group[cell.kind]
      if (g) t[g]++
    } else if (day <= today && !restDays.includes(weekday(day))) t.missing++
  }
  return t
}

const db = () => { if (!supabase) throw new Error('Supabase is not configured'); return supabase }
export async function fetchEmployees(): Promise<Employee[]> {
  const { data, error } = await db().from('employees').select('id, code, name, department, job_title, is_active, is_sample').order('code').limit(1000)
  if (error) throw error
  return data as Employee[]
}
export async function fetchCells(employeeIds: string[], from: string, to: string): Promise<Cells> {
  const cells: Cells = {}
  // The server returns at most 1000 rows at a time.
  for (let i = 0; i < employeeIds.length; i += 25) {
    const { data, error } = await db().from('attendance_days').select('employee_id, day, kind, overtime_hours, note').in('employee_id', employeeIds.slice(i, i + 25)).gte('day', from).lte('day', to)
    if (error) throw error
    for (const r of data ?? []) cells[cellKey(r.employee_id, r.day)] = { kind: r.kind, overtime_hours: Number(r.overtime_hours), note: r.note }
  }
  return cells
}
export async function saveCells(rows: ({ employee_id: string; day: string } & DayCell)[]) {
  const { error } = await db().rpc('rpc_attendance_save', { p_rows: rows })
  if (error) throw error
}
