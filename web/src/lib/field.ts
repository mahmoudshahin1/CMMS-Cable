import { supabase } from '../api/supabase'
import { safeRandomUUID } from './uuid'

/** What happens to an order in the field: why it waits, how the machine runs, who else is on it. */
type Lang = 'ar' | 'en'
type Choice = { code: string; ar: string; en: string; tone: string; outside?: boolean }

/** `outside`: the time is not maintenance's own. The same list is in the database and the phone app. */
export const HOLDS: Choice[] = [
  { code: 'spare_part', ar: 'مستنية قطعة غيار', en: 'Waiting for a spare part', tone: '#B45309', outside: true },
  { code: 'purchase', ar: 'مستنية شراء', en: 'Waiting for a purchase', tone: '#B45309', outside: true },
  { code: 'making', ar: 'بتتصنع في المخرطة', en: 'Being made in the workshop', tone: '#0E7490', outside: true },
  { code: 'material', ar: 'نقص خامة عند التصنيع', en: 'The maker is short of material', tone: '#B45309', outside: true },
  { code: 'decision', ar: 'مستنية قرار أو إجراء', en: 'Waiting for a decision', tone: '#475569' },
  { code: 'technician_busy', ar: 'الفني على شغلانة تانية', en: 'The technician is on another job', tone: '#475569' },
]
export const KINDS: Choice[] = [
  { code: 'repair', ar: 'إصلاح', en: 'Repair', tone: '#0C4595' },
  { code: 'machining', ar: 'خراطة وتصنيع', en: 'Turning and making', tone: '#0E7490' },
  { code: 'welding', ar: 'لحام', en: 'Welding', tone: '#C2410C' },
  { code: 'other', ar: 'شغل تاني', en: 'Other work', tone: '#475569' },
]
const SPECIALTIES: Record<string, [string, string]> = {
  mechanical: ['ميكانيكا', 'Mechanical'], electrical: ['كهرباء', 'Electrical'], both: ['ميكانيكا وكهرباء', 'Both trades'],
  welding: ['لحام', 'Welding'], machining: ['خراطة وتصنيع', 'Turning and making'],
}
const labelIn = (list: Choice[]) => (code: string | null | undefined, lang: Lang) => list.find((c) => c.code === code)?.[lang] ?? ''
export const holdLabel = labelIn(HOLDS)
export const kindLabel = labelIn(KINDS)
export const specialtyLabel = (code: string | null | undefined, lang: Lang) => SPECIALTIES[(code ?? '').toLowerCase()]?.[lang === 'ar' ? 0 : 1] ?? ''
export const PARTIAL_TONE = '#0E7490'
export const partialLabel = (percent: number, lang: Lang) => (lang === 'ar' ? `شغالة جزئي \u200e${percent}%` : `Running at ${percent}%`)

async function call<T = unknown>(name: string, params: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await supabase!.rpc(name, params)
  if (error) throw error
  return data as T
}

/** 1 to 99: it runs in part. null: it stopped again. */
export const setRunning = (woId: string, percent: number | null, note = '') =>
  call('rpc_set_running', { p_command_id: safeRandomUUID(), p_wo_id: woId, p_percent: percent, p_note: note.trim() || null })
export const setHelpers = (woId: string, users: string[]) => call('rpc_set_order_helpers', { p_wo_id: woId, p_users: users })
export const setKind = (woId: string, kind: string) => call('rpc_set_order_kind', { p_wo_id: woId, p_kind: kind })
export const holdOrder = (order: { id: string; version: number }, reason: string, note = '') =>
  call('rpc_set_pending_parts', { p_command_id: safeRandomUUID(), p_wo_id: order.id, p_expected_version: order.version, p_reason: reason, p_note: note.trim() || holdLabel(reason, 'ar') })

export type TechnicianLoad = { id: string; full_name: string; role: string; specialty: string; orders: number; working_on: string }
/** Free people first. Empty for whoever does not give out work. */
export const fetchTechniciansLoad = () => call<TechnicianLoad[]>('rpc_technicians_load')
export async function fetchHelpers(woId: string): Promise<string[]> {
  const { data, error } = await supabase!.from('work_order_helpers').select('user_id').eq('work_order_id', woId)
  if (error) throw error
  return (data ?? []).map((r) => r.user_id as string)
}
export function loadText(t: Pick<TechnicianLoad, 'orders' | 'working_on'>, lang: Lang): string {
  if (t.working_on) return lang === 'ar' ? `مشغول على ${t.working_on}` : `Busy on ${t.working_on}`
  if (t.orders) return lang === 'ar' ? t.orders === 1 ? 'عليه بلاغ واحد' : t.orders === 2 ? 'عليه بلاغين' : `عليه ${t.orders} ${t.orders < 11 ? 'بلاغات' : 'بلاغ'}` : `${t.orders} order${t.orders === 1 ? '' : 's'} waiting`
  return lang === 'ar' ? 'فاضي' : 'Free'
}

export type ShiftSummary = {
  day: string; shift: string; from: string; to: string; now: boolean
  crew: number | null; worked: number; opened: number; finished: number; closed: number; open_now: number; stopped_now: number
  back_in_part: number; outside_minutes: number; inside_minutes: number
  waiting: { id: string; code: string; title: string; machine: string; machine_id: string; reason: string; since: string; outside: boolean; note: string }[]
  partial: { id: string; code: string; title: string; machine: string; machine_id: string; percent: number; since: string }[]
  people: { id: string; name: string; specialty: string; finished: number; orders: number; working_on: string }[]
}
export const fetchShift = (day: string | null, shift: string | null, factory: string | null) =>
  call<ShiftSummary>('rpc_shift_summary', { p_day: day, p_shift: shift, p_factory: factory })
export async function saveCrew(day: string, shift: string, factory: string, technicians: number, by: string) {
  const { error } = await supabase!.from('shift_crew').upsert({ day, shift, factory_code: factory, technicians, saved_by: by, saved_at: new Date().toISOString() })
  if (error) throw error
}
export type ShiftNote = { id: string; body: string; author: string; created_at: string; work_order_id: string | null; order: { code: string } | null }
export async function fetchNotes(day: string, shift: string, factory: string | null): Promise<ShiftNote[]> {
  let q = supabase!.from('shift_notes').select('id, body, author, created_at, work_order_id, order:work_orders(code)').eq('day', day).eq('shift', shift).order('created_at', { ascending: false })
  if (factory) q = q.eq('factory_code', factory)
  const { data, error } = await q
  if (error) throw error
  return (data ?? []) as unknown as ShiftNote[]
}
/** The server writes the day and the shift itself; what is sent only satisfies the table. */
export async function addNote(body: string, factory: string, woId: string | null, day: string, shift: string) {
  const { error } = await supabase!.from('shift_notes').insert({ body: body.trim(), factory_code: factory, work_order_id: woId, day, shift })
  if (error) throw error
}
export async function deleteNote(id: string) {
  const { error } = await supabase!.from('shift_notes').delete().eq('id', id)
  if (error) throw error
}

const step: Record<string, string> = { shift1: 'shift3', shift2: 'shift1', shift3: 'shift2' }
/** The shift before this one; the first shift of a day follows last night's. */
export function shiftBefore(day: string, shift: string): { day: string; shift: string } {
  if (shift !== 'shift1') return { day, shift: step[shift] }
  const d = new Date(`${day}T12:00:00Z`)
  d.setUTCDate(d.getUTCDate() - 1)
  return { day: d.toISOString().slice(0, 10), shift: 'shift3' }
}
export function shiftAfter(day: string, shift: string): { day: string; shift: string } {
  if (shift !== 'shift3') return { day, shift: shift === 'shift1' ? 'shift2' : 'shift3' }
  const d = new Date(`${day}T12:00:00Z`)
  d.setUTCDate(d.getUTCDate() + 1)
  return { day: d.toISOString().slice(0, 10), shift: 'shift1' }
}
