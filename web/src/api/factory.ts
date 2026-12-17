import { supabase } from './supabase'

// Admin control panel data access. Writes are allowed by RLS only for ADMIN
// (migration 20261215000001_admin_factory_control.sql).

export type MachineRow = {
  id: string
  code: string
  name: string
  department: string
  sub_category: string | null
  design_speed_mpm: number | null
  status: string
  updated_at: string
  factory_code: string
}
export type MachineInput = { code: string; name: string; department: string; sub_category: string | null; design_speed_mpm: number | null }
export type DepartmentRow = { code: string; name_en: string; name_ar: string; factory_code?: string }

function client() {
  if (!supabase) throw new Error('Supabase is not configured.')
  return supabase
}

export async function fetchMachines(): Promise<MachineRow[]> {
  const { data, error } = await client().from('machines')
    .select('id, code, name, department, sub_category, design_speed_mpm, status, updated_at, factory_code')
    .order('department').order('code')
  if (error) throw error
  return (data ?? []) as MachineRow[]
}

export async function createMachine(input: MachineInput): Promise<MachineRow> {
  // ids equal codes across the factory (QR labels and the mobile app use them).
  const { data, error } = await client().from('machines').insert({ id: input.code, ...input })
    .select('id, code, name, department, sub_category, design_speed_mpm, status, updated_at, factory_code').single()
  if (error) throw error
  return data as MachineRow
}

export async function updateMachine(id: string, patch: Omit<MachineInput, 'code'>): Promise<MachineRow> {
  const { data, error } = await client().from('machines').update(patch).eq('id', id)
    .select('id, code, name, department, sub_category, design_speed_mpm, status, updated_at, factory_code')
  if (error) throw error
  if (!data?.length) throw new Error('FORBIDDEN')
  return data[0] as MachineRow
}

export async function deleteMachine(id: string): Promise<void> {
  const { data, error } = await client().from('machines').delete().eq('id', id).select('id')
  if (error) throw error
  if (!data?.length) throw new Error('FORBIDDEN')
}

export async function fetchFactoryDepartments(): Promise<DepartmentRow[]> {
  const { data, error } = await client().from('factory_departments').select('code, name_en, name_ar, factory_code').order('code')
  if (error) throw error
  return (data ?? []) as DepartmentRow[]
}

export async function insertDepartment(row: DepartmentRow): Promise<void> {
  const { error } = await client().from('factory_departments').insert(row)
  if (error) throw error
}

export async function updateDepartment(code: string, patch: Omit<DepartmentRow, 'code'>): Promise<void> {
  const { data, error } = await client().from('factory_departments').update(patch).eq('code', code).select('code')
  if (error) throw error
  if (!data?.length) throw new Error('FORBIDDEN')
}

export async function fetchSetting(key: string): Promise<string> {
  const { data, error } = await client().from('app_settings').select('value').eq('key', key).maybeSingle()
  if (error) throw error
  return (data?.value as string | undefined) ?? ''
}

export async function saveSetting(key: string, value: string): Promise<void> {
  const { error } = await client().from('app_settings').upsert({ key, value, updated_at: new Date().toISOString() })
  if (error) throw error
}
