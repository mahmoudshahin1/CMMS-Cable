// The flow functions of the database, and the names a flow can point at.
import { supabase } from '../../api/supabase'
import type { FlowGraph, FlowStart, Outcome, Problem, Subject } from './model'
import type { Choices } from './words'

export type FlowRow = {
  id: string; key: 'maintenance' | 'internal_stop' | null; subject: Subject; name_ar: string; name_en: string; is_on: boolean; live_version: number | null; trial_version: number | null
  start: FlowStart; steps: number; draft_at: string; draft_by: string | null; changed: boolean; confirmed_at: string | null; trial_at: string | null
  running: number; finished: number; trial_runs: number; trial_finished: number; late: number
}
export type FlowVersion = { number: number; graph: FlowGraph; created_at: string; confirmed_at: string | null; by: string | null; runs: number }
export type FlowDetail = FlowRow & { draft: FlowGraph; problems: Problem[]; versions: FlowVersion[]; trial: { machine: { id: string; name: string; department: string } | null; testers: string[] } }
export type FlowRun = { id: string; version: number; subject: Subject; subject_id: string; status: 'open' | 'done'; result: string | null; started_at: string; ended_at: string | null; about: Record<string, string | number | null>; waits_for: { ar: string; en: string; since: string; due_at: string | null } | null }
export type RunLog = { at: string; what: string; node: string | null; by: string | null; info: Record<string, unknown>; people: string[] | null }
export type RunDetail = { graph: FlowGraph; node: string | null; status: string; log: RunLog[] }
export type Rehearsal = { steps: { node: string; out: Outcome | ''; people?: string[] }[]; waits: string | null; people?: string[]; ended: string | null }

async function call<T>(name: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase!.rpc(name, args)
  if (error) throw error
  return data as T
}
export const flowApi = {
  list: () => call<FlowRow[]>('rpc_flows'),
  open: (id: string) => call<FlowDetail>('rpc_flow', { p_id: id }),
  create: (name_ar: string, name_en: string, subject: Subject, graph: FlowGraph) => call<string>('rpc_flow_create', { p_name_ar: name_ar, p_name_en: name_en, p_subject: subject, p_graph: graph }),
  save: (id: string, name: { ar: string; en: string }, graph: FlowGraph, seen: string) => call<FlowDetail>('rpc_flow_save', { p_id: id, p_name_ar: name.ar, p_name_en: name.en, p_graph: graph, p_seen: seen }),
  rehearse: (graph: FlowGraph, facts: Record<string, unknown>, answers: { node: string; answer: string }[]) => call<Rehearsal>('rpc_flow_rehearse', { p_graph: graph, p_facts: facts, p_answers: answers }),
  setupTrial: (department: string, testers: string[]) => call<void>('rpc_flow_trial_setup', { p_department: department, p_testers: testers }),
  trial: (id: string, seen: string) => call<FlowDetail>('rpc_flow_trial', { p_id: id, p_seen: seen }),
  stopTrial: (id: string) => call<FlowDetail>('rpc_flow_trial_stop', { p_id: id }),
  clearTrial: () => call<number>('rpc_flow_trial_clear'),
  confirm: (id: string, version: number) => call<FlowDetail>('rpc_flow_confirm', { p_id: id, p_version: version }),
  restore: (id: string, version: number) => call<FlowDetail>('rpc_flow_restore', { p_id: id, p_version: version }),
  turn: (id: string, on: boolean) => call<void>('rpc_flow_switch', { p_id: id, p_on: on }),
  remove: (id: string) => call<void>('rpc_flow_delete', { p_id: id }),
  runs: (id: string, trial: boolean) => call<FlowRun[]>('rpc_flow_runs', { p_id: id, p_trial: trial }),
  run: (id: string) => call<RunDetail>('rpc_flow_run', { p_run: id }),
}

export async function loadChoices(): Promise<{ ar: Choices; en: Choices }> {
  const db = supabase!
  const [departments, roles, machines, people, requests, reasons] = await Promise.all([
    db.from('factory_departments').select('code, name_ar, name_en').order('name_ar'), db.from('factory_roles').select('code, name_ar, name_en').order('created_at'),
    db.from('machines').select('id, code, name').eq('is_trial', false).order('code'), db.from('user_profiles').select('id, full_name, role').eq('is_active', true).order('full_name'),
    db.from('request_flows').select('code, name_ar, name_en').order('sort'), db.from('app_settings').select('value').eq('key', 'internal_stop_reasons').maybeSingle(),
  ])
  const failed = [departments, roles, machines, people, requests, reasons].find((r) => r.error)
  if (failed?.error) throw failed.error
  let list: string[] = []
  try { list = JSON.parse(reasons.data?.value ?? '[]') as string[] } catch { /* none yet */ }
  const choices = (ar: boolean): Choices => {
    const named = (r: { code: string; name_ar: string; name_en: string }) => ({ value: r.code, label: (ar ? r.name_ar : r.name_en) || r.name_ar || r.code })
    return {
      departments: (departments.data ?? []).map(named), roles: (roles.data ?? []).map(named),
      machines: (machines.data ?? []).map((m) => ({ value: m.id, label: `${m.code} · ${m.name}` })),
      people: (people.data ?? []).map((p) => ({ value: p.id, label: p.full_name })), requests: (requests.data ?? []).map(named), reasons: list,
    }
  }
  return { ar: choices(true), en: choices(false) }
}
