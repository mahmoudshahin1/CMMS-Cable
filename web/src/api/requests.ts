import { supabase } from './supabase'

// Requests on a path the admin draws (workshop jobs, forklifts...). Row rules decide who sees what.
export type FieldType = 'text' | 'long' | 'number' | 'date' | 'choice'
export type FlowField = { key: string; ar: string; en: string; type: FieldType; options?: string[]; required?: boolean; step: string }
export type StepActor = 'roles' | 'requester' | 'department_engineer' | 'section_workshop' | 'making_workshop' | 'people'
export type Route = 'inside' | 'outside'
export type FlowStep = { id: string | null; position: number; code: string; name_ar: string; name_en: string; actor: StepActor; roles: string[]; people: string[]; route: Route | null; asks_route: boolean; note_required: boolean; hours: number | null }
export type RequestFlow = { id: string | null; code: string; name_ar: string; name_en: string; icon: string; status: 'active' | 'trial' | 'soon' | 'hidden'; target: 'machine' | 'unit' | 'none'; creator_roles: string[]; creator_workshop: boolean; fields: FlowField[]; sort: number; steps: FlowStep[]; units: RequestUnit[] }
export type RequestUnit = { id: string; flow_id: string; code: string; name: string; location: string; is_active: boolean }
export type RequestRow = {
  id: string; code: string; flow_id: string; department: string | null; machine_id: string | null; unit_id: string | null; workshop_id: string | null; title: string; description: string
  data: Record<string, string>; urgent: boolean; route: Route | null; status: 'open' | 'done' | 'rejected' | 'cancelled'; step_id: string | null; step_since: string; created_by: string; created_at: string; updated_at: string; closed_at: string | null
}
export type RequestEvent = { id: number; action: string; step_name: string; note: string; data: Record<string, string>; actor_id: string; created_at: string }
export type RequestFile = { id: string; storage_path: string; name: string }
export type Workshop = { id: string; kind: 'section' | 'making'; name_ar: string; name_en: string; is_active: boolean }

const db = () => { if (!supabase) throw new Error('Supabase is not configured'); return supabase }
async function rows<T>(query: PromiseLike<{ data: unknown; error: unknown }>): Promise<T[]> {
  const { data, error } = await query
  if (error) throw error
  return (data ?? []) as T[]
}

export async function fetchFlows(): Promise<RequestFlow[]> {
  const flows = await rows<RequestFlow>(db().from('request_flows').select('*, steps:request_flow_steps(*), units:request_units(*)').order('sort').order('created_at'))
  for (const f of flows) { f.steps.sort((a, b) => a.position - b.position); f.units.sort((a, b) => a.code.localeCompare(b.code)) }
  return flows
}
export const fetchRequests = () => rows<RequestRow>(db().from('requests').select('*').order('created_at', { ascending: false }).limit(500))
export const fetchWorkshops = () => rows<Workshop>(db().from('workshops').select('*').order('kind').order('created_at'))
export async function fetchRequest(id: string) {
  const [[request], events, files] = await Promise.all([
    rows<RequestRow>(db().from('requests').select('*').eq('id', id)),
    rows<RequestEvent>(db().from('request_events').select('*').eq('request_id', id).order('id')),
    rows<RequestFile>(db().from('request_files').select('*').eq('request_id', id).order('created_at')),
  ])
  return request ? { request, events, files } : null
}
export async function fetchSendable(): Promise<Set<string>> {
  const list = await rows<{ flow_id: string; can_send: boolean }>(db().rpc('rpc_my_request_rights'))
  return new Set(list.filter((r) => r.can_send).map((r) => r.flow_id))
}
export const fetchWaitingForMe = async () => new Set(await rows<string>(db().rpc('rpc_requests_waiting_for_me')))
export async function peopleNames(ids: string[]): Promise<Record<string, string>> {
  if (!ids.length) return {}
  const list = await rows<{ id: string; full_name: string }>(db().from('user_profiles').select('id, full_name').in('id', [...new Set(ids)]))
  return Object.fromEntries(list.map((p) => [p.id, p.full_name]))
}
export async function attachFile(requestId: string, file: File) {
  const ext = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'application/pdf': 'pdf' }[file.type]
  if (!ext || file.size > 10 * 1024 * 1024) throw new Error('VALIDATION: file')
  const path = `${requestId}/${Date.now()}.${ext}`
  const { error } = await db().storage.from('request-files').upload(path, file, { contentType: file.type })
  if (error) throw error
  const { error: e } = await db().rpc('rpc_request_add_file', { p_id: requestId, p_path: path, p_name: file.name })
  if (e) throw e
}
export async function openFile(path: string) {
  const { data, error } = await db().storage.from('request-files').createSignedUrl(path, 600)
  if (error) throw error
  return data.signedUrl
}
/** The steps a request goes through: the shared ones and those of the answer it got. Before the answer, only the shared ones. */
export const stepsOf = (flow: RequestFlow, route: Route | null) => flow.steps.filter((s) => !s.route || s.route === route)
export const isLate = (r: RequestRow, step: FlowStep | undefined) => Boolean(r.status === 'open' && step?.hours && Date.now() - new Date(r.step_since).getTime() > step.hours * 3600_000)
