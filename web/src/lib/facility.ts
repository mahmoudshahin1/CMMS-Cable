import { supabase } from '../api/supabase'
import { safeRandomUUID } from './uuid'

export type FacilityKind = 'forklift' | 'ac'
export type FacilityStatus = 'open' | 'in_progress' | 'done'
export type FacilityUnit = { id: string; kind: FacilityKind; code: string; name: string; location: string; is_active: boolean }
export type FacilityRequest = {
  id: string; kind: FacilityKind; unit_id: string | null; location_text: string; description: string
  urgent: boolean; status: FacilityStatus; note: string; created_at: string; closed_at: string | null
}

const db = () => { if (!supabase) throw new Error('Supabase is not configured'); return supabase }

export async function fetchUnits(): Promise<FacilityUnit[]> {
  const { data, error } = await db().from('facility_units').select('*').order('kind').order('code')
  if (error) throw new Error(error.message)
  return (data ?? []) as FacilityUnit[]
}
export async function fetchRequests(): Promise<FacilityRequest[]> {
  const { data, error } = await db().from('facility_requests').select('*').order('created_at', { ascending: false }).limit(200)
  if (error) throw new Error(error.message)
  return (data ?? []) as FacilityRequest[]
}
export async function createRequest(i: { kind: FacilityKind; unitId: string | null; location: string; description: string; urgent: boolean }) {
  const { error } = await db().rpc('rpc_create_facility_request', {
    p_command_id: safeRandomUUID(), p_kind: i.kind, p_unit_id: i.unitId, p_location_text: i.location, p_description: i.description, p_urgent: i.urgent,
  })
  if (error) throw new Error(error.message)
}
export async function setStatus(id: string, status: FacilityStatus, note = '') {
  const { error } = await db().rpc('rpc_set_facility_request_status', { p_id: id, p_status: status, p_note: note })
  if (error) throw new Error(error.message)
}
export async function addUnit(u: { kind: FacilityKind; code: string; name: string; location: string }) {
  const { error } = await db().from('facility_units').insert(u)
  if (error) throw new Error(error.message)
}
export async function setUnitActive(id: string, active: boolean) {
  const { error } = await db().from('facility_units').update({ is_active: active }).eq('id', id)
  if (error) throw new Error(error.message)
}
