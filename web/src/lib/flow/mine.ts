// The questions of the flows: what waits for the signed-in person, and what was asked about one report.
import { shallowRef } from 'vue'
import { supabase } from '../../api/supabase'
import type { Outcome, Subject } from './model'

export type Asked = {
  id: string; kind: 'approval' | 'task'; title_ar: string; title_en: string; text_ar: string; text_en: string; status: 'waiting' | 'answered'; answer: Outcome | null; answers: Outcome[]
  note: string | null; note_required: boolean; by: string | null; at: string | null; asked_at: string; due_at: string | null; late: boolean; votes: { by: string | null; at: string }[]; mine: boolean
}
/** asked = put to this person; an admin also sees the questions of others, and may answer them. */
export type Mine = Asked & { asked: boolean; subject: Subject; subject_id: string; trial: boolean; flow_ar: string; flow_en: string; about: Record<string, string | number | null> }
export type Trail = { run_id: string; flow_ar: string; flow_en: string; version: number; main: boolean; trial: boolean; tasks: Asked[] }

/** Shared by the menu, the bell and the page. */
export const mine = shallowRef<Mine[]>([])
let wanted = 0
/** Another person, or nobody: nothing of the last one stays. */
export function forgetMine() { wanted++; mine.value = [] }
export async function loadMine(): Promise<void> {
  if (!supabase) return
  const ticket = ++wanted
  const { data, error } = await supabase.rpc('rpc_my_flow_tasks')
  if (error) throw error
  if (ticket !== wanted) return
  mine.value = (data ?? []) as Mine[]
}
export async function fetchTrail(subject: Subject, id: string): Promise<Trail[]> {
  const { data, error } = await supabase!.rpc('rpc_flow_of', { p_subject: subject, p_id: id })
  if (error) throw error
  return (data ?? []) as Trail[]
}
export async function answerTask(id: string, answer: Outcome, note: string): Promise<void> {
  const { error } = await supabase!.rpc('rpc_flow_answer', { p_task_id: id, p_answer: answer, p_note: note.trim() })
  if (error) throw error
  await loadMine().catch(() => undefined)
}
