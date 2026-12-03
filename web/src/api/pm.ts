import { supabase } from './supabase'

export type PmItemType = 'numeric' | 'pass_fail'

export interface PmTemplate {
  id: string
  name_ar: string
  name_en: string
  department: string | null
  machine_id: string | null
  frequency_days: number
  is_active: boolean
  last_generated_at: string | null
  created_at: string
}

export interface PmTemplateItem {
  id: string
  template_id: string
  position: number
  label_ar: string
  label_en: string
  item_type: PmItemType
  unit: string | null
  min_value: number | null
  max_value: number | null
  is_required: boolean
}

export interface PmReading {
  id: string
  work_order_id: string
  item_id: string
  numeric_value: number | null
  pass: boolean | null
  comment: string | null
  is_exception: boolean
  recorded_by: string
  recorded_at: string
}

export interface PmItemDraft {
  label_ar: string
  label_en: string
  item_type: PmItemType
  unit: string | null
  min_value: number | null
  max_value: number | null
  is_required: boolean
}

export type PmItemValidationError = 'label_required' | 'bounds_required' | 'min_gt_max'

const PM_EDITOR_ROLES = new Set([
  'ADMIN',
  'MAINTENANCE_SUPERVISOR',
  'SUPERVISOR',
  'PLANT_MANAGER',
])

export function canEditPmTemplates(role: string | null | undefined): boolean {
  if (!role) return false
  return PM_EDITOR_ROLES.has(role.trim().toUpperCase())
}

export function nextDueAt(
  lastGeneratedAt: string | null | undefined,
  frequencyDays: number,
): string | null {
  if (!lastGeneratedAt || !Number.isFinite(frequencyDays) || frequencyDays <= 0) {
    return null
  }
  const baseMs = Date.parse(lastGeneratedAt)
  if (Number.isNaN(baseMs)) return null
  return new Date(baseMs + frequencyDays * 86_400_000).toISOString()
}

export function validateItem(item: PmItemDraft): PmItemValidationError | null {
  if (!item.label_ar.trim() || !item.label_en.trim()) {
    return 'label_required'
  }
  if (item.item_type === 'numeric') {
    const min = item.min_value
    const max = item.max_value
    if (
      min === null ||
      max === null ||
      typeof min !== 'number' ||
      typeof max !== 'number' ||
      Number.isNaN(min) ||
      Number.isNaN(max)
    ) {
      return 'bounds_required'
    }
    if (min > max) {
      return 'min_gt_max'
    }
  }
  return null
}

function requireClient() {
  if (!supabase) throw new Error('Supabase client is not configured.')
  return supabase
}

export async function listPmTemplates(): Promise<PmTemplate[]> {
  const client = requireClient()
  const { data, error } = await client
    .from('pm_templates')
    .select('*')
    .order('created_at', { ascending: true })
  if (error) throw error
  return (data ?? []) as PmTemplate[]
}

export async function listPmTemplateItems(templateId: string): Promise<PmTemplateItem[]> {
  const client = requireClient()
  const { data, error } = await client
    .from('pm_template_items')
    .select('*')
    .eq('template_id', templateId)
    .order('position', { ascending: true })
  if (error) throw error
  return (data ?? []).map((row) => ({
    ...(row as PmTemplateItem),
    min_value: row.min_value !== null && row.min_value !== undefined ? Number(row.min_value) : null,
    max_value: row.max_value !== null && row.max_value !== undefined ? Number(row.max_value) : null,
  }))
}

export async function createPmTemplate(input: {
  name_ar: string
  name_en: string
  department: string | null
  machine_id: string | null
  frequency_days: number
  is_active?: boolean
}): Promise<PmTemplate> {
  const client = requireClient()
  const { data, error } = await client
    .from('pm_templates')
    .insert({
      name_ar: input.name_ar.trim(),
      name_en: input.name_en.trim(),
      department: input.department || null,
      machine_id: input.machine_id || null,
      frequency_days: input.frequency_days,
      is_active: input.is_active ?? true,
    })
    .select('*')
    .single()
  if (error) throw error
  return data as PmTemplate
}

export async function updatePmTemplate(
  id: string,
  patch: Partial<Pick<PmTemplate, 'name_ar' | 'name_en' | 'department' | 'machine_id' | 'frequency_days' | 'is_active'>>,
): Promise<PmTemplate> {
  const client = requireClient()
  const { data, error } = await client
    .from('pm_templates')
    .update(patch)
    .eq('id', id)
    .select('*')
    .single()
  if (error) throw error
  return data as PmTemplate
}

export async function deletePmTemplate(id: string): Promise<void> {
  const client = requireClient()
  const { error } = await client.from('pm_templates').delete().eq('id', id)
  if (error) throw error
}

export async function addPmTemplateItem(
  templateId: string,
  position: number,
  draft: PmItemDraft,
): Promise<PmTemplateItem> {
  const validation = validateItem(draft)
  if (validation) throw new Error(validation)
  const client = requireClient()
  const { data, error } = await client
    .from('pm_template_items')
    .insert({
      template_id: templateId,
      position,
      label_ar: draft.label_ar.trim(),
      label_en: draft.label_en.trim(),
      item_type: draft.item_type,
      unit: draft.item_type === 'numeric' ? (draft.unit?.trim() || null) : null,
      min_value: draft.item_type === 'numeric' ? draft.min_value : null,
      max_value: draft.item_type === 'numeric' ? draft.max_value : null,
      is_required: draft.is_required,
    })
    .select('*')
    .single()
  if (error) throw error
  return data as PmTemplateItem
}

export async function updatePmTemplateItem(
  id: string,
  patch: Partial<Pick<PmTemplateItem, 'position' | 'label_ar' | 'label_en' | 'item_type' | 'unit' | 'min_value' | 'max_value' | 'is_required'>>,
): Promise<PmTemplateItem> {
  const client = requireClient()
  const { data, error } = await client
    .from('pm_template_items')
    .update(patch)
    .eq('id', id)
    .select('*')
    .single()
  if (error) throw error
  return data as PmTemplateItem
}

export async function deletePmTemplateItem(id: string): Promise<void> {
  const client = requireClient()
  const { error } = await client.from('pm_template_items').delete().eq('id', id)
  if (error) throw error
}

export async function generateDuePm(): Promise<number> {
  const client = requireClient()
  const { data, error } = await client.rpc('rpc_generate_due_pm')
  if (error) throw error
  return typeof data === 'number' ? data : Number(data ?? 0)
}

export async function listPmReadingsForWorkOrder(workOrderId: string): Promise<PmReading[]> {
  const client = requireClient()
  const { data, error } = await client
    .from('pm_readings')
    .select('*')
    .eq('work_order_id', workOrderId)
    .order('recorded_at', { ascending: true })
  if (error) throw error
  return (data ?? []).map((row) => ({
    ...(row as PmReading),
    numeric_value:
      row.numeric_value !== null && row.numeric_value !== undefined
        ? Number(row.numeric_value)
        : null,
  }))
}
