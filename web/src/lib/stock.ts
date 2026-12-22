import { supabase } from '../api/supabase'

// The store room. Quantities only change through these calls: every one of them
// leaves a line in stock_movements, so what is on hand always adds up.

export type Part = {
  id: string; code: string; name: string; description: string | null; unit: string; category: string | null; location: string | null; supplier: string | null
  on_hand: number; reorder: number; max: number | null; cost: number | null; lead_days: number | null; critical: boolean; active: boolean
  low_since: string | null; counted_at: string | null; moved_at: string | null; machines: number
  opening: number; received: number; used: number; returned: number; other: number; scrapped: number; counted: number
  balanced: boolean; short: number; per_month: number; days_left: number | null
}
export type MoveKind = 'opening' | 'receive' | 'issue' | 'return' | 'issue_other' | 'scrap' | 'count'
export type Movement = {
  id: number; spare_part_id: string; kind: MoveKind; quantity: number; balance: number; unit_cost: number | null; work_order_id: string | null; order_code: string | null
  machine_id: string | null; reference: string; reason: string; actor_id: string | null; created_at: string
}
export type Level = 'ok' | 'low' | 'out'

export const KINDS: Record<MoveKind, { ar: string; en: string; tone: string }> = {
  opening: { ar: 'أول رصيد', en: 'First stock', tone: 'bg-slate-100 text-slate-700' },
  receive: { ar: 'وارد', en: 'Received', tone: 'bg-emerald-50 text-emerald-800' },
  issue: { ar: 'صرف على بلاغ', en: 'Used on an order', tone: 'bg-sky-50 text-sky-800' },
  return: { ar: 'مرتجع من بلاغ', en: 'Returned from an order', tone: 'bg-emerald-50 text-emerald-800' },
  issue_other: { ar: 'صرف من غير بلاغ', en: 'Given out', tone: 'bg-sky-50 text-sky-800' },
  scrap: { ar: 'تالف', en: 'Scrapped', tone: 'bg-red-50 text-red-800' },
  count: { ar: 'فرق جرد', en: 'Count difference', tone: 'bg-amber-50 text-amber-900' },
}

export const level = (p: Pick<Part, 'on_hand' | 'low_since'>): Level => (p.on_hand <= 0 ? 'out' : p.low_since ? 'low' : 'ok')

/** The lowest safe stock: what is used while the next delivery is on its way, and half as much again. */
export const suggestedReorder = (p: Pick<Part, 'per_month' | 'lead_days'>) => (p.per_month > 0 ? Math.max(1, Math.ceil((p.per_month / 30) * (p.lead_days ?? 30) * 1.5)) : 0)

/** How many to buy: up to the highest level, or twice the lowest one and never less than a month of use. */
export function toOrder(p: Pick<Part, 'on_hand' | 'reorder' | 'max' | 'per_month' | 'lead_days'>): number {
  const target = p.max ?? Math.max(p.reorder * 2, suggestedReorder(p) + p.per_month, 1)
  return Math.max(0, Math.ceil(target - p.on_hand))
}

export function lasts(days: number | null, ar: boolean): string {
  if (days === null) return '—'
  if (days < 1) return ar ? 'خلصت' : 'none left'
  if (days < 60) return ar ? `${days} يوم` : `${days} days`
  const months = Math.round(days / 30)
  if (months > 24) return ar ? 'أكتر من سنتين' : 'over 2 years'
  return ar ? `${months} شهر` : `${months} months`
}

const db = () => { if (!supabase) throw new Error('Supabase is not configured'); return supabase }
async function call<T>(name: string, params?: Record<string, unknown>): Promise<T> {
  const { data, error } = await db().rpc(name, params)
  if (error) throw error
  return data as T
}
export const fetchStock = () => call<Part[]>('rpc_stock_overview')
export const moveStock = (p: { part: string; kind: 'receive' | 'issue_other' | 'scrap'; quantity: number; cost?: number | null; reference?: string; reason?: string; machine?: string | null }) =>
  call<number>('rpc_stock_move', { p_part_id: p.part, p_kind: p.kind, p_quantity: p.quantity, p_unit_cost: p.cost ?? null, p_reference: p.reference ?? '', p_reason: p.reason ?? '', p_machine_id: p.machine || null })
export const countStock = (rows: { id: string; counted: number }[], note: string) => call<{ same: number; changed: number }>('rpc_stock_count', { p_rows: rows, p_note: note })

export type QuantityMeaning = 'opening' | 'count' | 'receive' | 'keep'
export type ImportRow = Partial<Record<ImportField, string>>
export type ImportCheck = { new: number; updated: number; moved: number; bad: number; rows: { row: number; code: string | null; name: string | null; new: boolean; have: number | null; change: number; errors: string[] }[] }
export const importStock = (rows: ImportRow[], meaning: QuantityMeaning, note: string, check: boolean) => call<ImportCheck>('rpc_stock_import', { p_rows: rows, p_quantity: meaning, p_note: note, p_check: check })

export async function fetchMovements(filter: { part?: string; kind?: MoveKind | ''; from?: string }, limit: number): Promise<Movement[]> {
  let q = db().from('stock_movements').select('*').order('id', { ascending: false }).limit(limit)
  if (filter.part) q = q.eq('spare_part_id', filter.part)
  if (filter.kind) q = q.eq('kind', filter.kind)
  if (filter.from) q = q.gte('created_at', filter.from)
  const { data, error } = await q
  if (error) throw error
  return (data as Movement[]).map((m) => ({ ...m, quantity: Number(m.quantity), balance: Number(m.balance) }))
}

export type PartForm = { part_code: string; name: string; unit: string; category: string; location: string; supplier: string; description: string; reorder_level: number | ''; max_level: number | ''; lead_days: number | ''; unit_cost: number | ''; is_critical: boolean; is_active: boolean }
/** Everything about a part except its quantity. */
export async function savePart(id: string | null, form: PartForm): Promise<string> {
  const text = (v: string) => v.trim() || null
  const number = (v: number | '') => (v === '' ? null : Number(v))
  const row = { ...form, part_code: form.part_code.trim(), name: form.name.trim(), unit: form.unit.trim() || 'piece', category: text(form.category), location: text(form.location), supplier: text(form.supplier),
    description: text(form.description), reorder_level: number(form.reorder_level) ?? 0, max_level: number(form.max_level), lead_days: number(form.lead_days), unit_cost: number(form.unit_cost) }
  const q = id ? db().from('spare_parts').update(row).eq('id', id) : db().from('spare_parts').insert(row)
  const { data, error } = await q.select('id').single()
  if (error) throw error
  return data.id as string
}

// ---------------------------------------------------------------------------
// Reading a file from any system: the columns are recognised by their names
// ---------------------------------------------------------------------------
export type ImportField = 'code' | 'name' | 'quantity' | 'reorder' | 'max' | 'location' | 'category' | 'unit' | 'cost' | 'supplier' | 'lead_days' | 'description'
export const FIELDS: { key: ImportField; ar: string; en: string; names: string[] }[] = [
  { key: 'code', ar: 'كود القطعة', en: 'Part code', names: ['كود القطعة', 'الكود', 'كود', 'كود الصنف', 'رقم الصنف', 'رقم القطعة', 'part_code', 'part code', 'part no', 'part number', 'item code', 'item no', 'material', 'material number', 'sku', 'code'] },
  { key: 'name', ar: 'الاسم', en: 'Name', names: ['الاسم', 'اسم القطعة', 'اسم الصنف', 'الصنف', 'البيان', 'القطعة', 'name', 'part name', 'item name', 'item', 'material description', 'part'] },
  { key: 'quantity', ar: 'الكمية', en: 'Quantity', names: ['الكمية', 'الرصيد', 'الموجود', 'الرصيد الحالي', 'الكمية الموجودة', 'العدد', 'quantity', 'qty', 'on hand', 'quantity_on_hand', 'quantity on hand', 'stock', 'balance', 'unrestricted'] },
  { key: 'reorder', ar: 'الحد الأدنى', en: 'Lowest level', names: ['الحد الادنى', 'حد الطلب', 'نقطة اعادة الطلب', 'حد ادنى', 'اقل كمية', 'min', 'minimum', 'min level', 'reorder', 'reorder_level', 'reorder level', 'reorder point', 'min_stock_level'] },
  { key: 'max', ar: 'الحد الأقصى', en: 'Highest level', names: ['الحد الاقصى', 'حد اقصى', 'اكبر كمية', 'max', 'maximum', 'max level', 'max_level', 'max stock'] },
  { key: 'location', ar: 'المكان', en: 'Place', names: ['المكان', 'الموقع', 'الرف', 'مكان التخزين', 'مكان', 'location', 'bin', 'shelf', 'storage bin', 'bin location'] },
  { key: 'category', ar: 'النوع', en: 'Category', names: ['النوع', 'الفئة', 'المجموعة', 'التصنيف', 'category', 'group', 'type', 'material group'] },
  { key: 'unit', ar: 'الوحدة', en: 'Unit', names: ['الوحدة', 'وحدة القياس', 'unit', 'uom', 'unit of measure'] },
  { key: 'cost', ar: 'سعر الوحدة', en: 'Unit price', names: ['سعر الوحدة', 'السعر', 'التكلفة', 'سعر', 'price', 'unit price', 'cost', 'unit_cost', 'unit cost'] },
  { key: 'supplier', ar: 'المورد', en: 'Supplier', names: ['المورد', 'الشركة', 'supplier', 'vendor', 'manufacturer'] },
  { key: 'lead_days', ar: 'مدة التوريد (يوم)', en: 'Delivery time (days)', names: ['مدة التوريد (يوم)', 'مدة التوريد', 'ايام التوريد', 'lead_days', 'lead time', 'lead days', 'delivery time (days)'] },
  { key: 'description', ar: 'الوصف', en: 'Description', names: ['الوصف', 'وصف', 'ملاحظات', 'المواصفات', 'description', 'details', 'notes', 'specification'] },
]
const NUMBERS: ImportField[] = ['quantity', 'reorder', 'max', 'cost', 'lead_days']

const plain = (v: unknown) => String(v ?? '').toLowerCase().normalize('NFKC').replace(/[\u064B-\u065F\u0640]/g, '').replace(/[أإآ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/[^\p{L}\p{N}]+/gu, ' ').trim()
const NAMES = new Map(FIELDS.flatMap((f) => f.names.map((n) => [plain(n), f.key] as const)))

/** 1,250.5 and ١٢٥٠٫٥ and "12,5" as the number people meant; anything else is returned as it was. */
export function readNumber(v: unknown): string {
  const text = String(v ?? '').trim().replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x660)).replace(/[۰-۹]/g, (d) => String(d.charCodeAt(0) - 0x6f0)).replace(/٫/g, '.').replace(/[٬\s]/g, '')
  if (/^\d{1,3}(,\d{3})+(\.\d+)?$/.test(text)) return text.replace(/,/g, '')
  return /^\d+,\d+$/.test(text) ? text.replace(',', '.') : text
}

export type Sheet = { heads: string[]; body: unknown[][]; first: number; map: Partial<Record<ImportField, number>> }
/** Finds the row with the column names (it is not always the first) and which column is which. */
export function readSheet(rows: unknown[][]): Sheet {
  let best = 0
  let most = -1
  for (let i = 0; i < Math.min(rows.length, 15); i++) {
    const known = new Set((rows[i] ?? []).map((c) => NAMES.get(plain(c))).filter(Boolean)).size
    if (known > most) { most = known; best = i }
  }
  const heads = (rows[best] ?? []).map((h) => String(h ?? '').trim())
  const map: Sheet['map'] = {}
  heads.forEach((h, i) => { const key = NAMES.get(plain(h)); if (key && map[key] === undefined) map[key] = i })
  return { heads, body: rows.slice(best + 1), first: best + 2, map }
}
/** Rows for the server, with the number each one has in the file. */
export function sheetRows(sheet: Sheet, map: Sheet['map']): { row: number; data: ImportRow }[] {
  return sheet.body.map((cells, i) => {
    const data: ImportRow = {}
    for (const { key } of FIELDS) {
      const at = map[key]
      if (at === undefined) continue
      const value = NUMBERS.includes(key) ? readNumber(cells[at]) : String(cells[at] ?? '').trim()
      if (value !== '') data[key] = value
    }
    return { row: sheet.first + i, data }
  }).filter((r) => Object.keys(r.data).length > 0)
}
