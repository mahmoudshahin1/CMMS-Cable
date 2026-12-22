import { reactive } from 'vue'
import { liveChannel, supabase } from '../api/supabase'

// Department names as the admin set them in the control panel, kept live over realtime.
// departmentLabel() reads this first, so a rename shows up on every open screen.
export const liveDepartmentNames = reactive<Record<string, { ar: string; en: string }>>({})
// Department code -> factory code ('power' | 'telecom' | ...), used by the factory switcher.
export const liveDepartmentFactory = reactive<Record<string, string>>({})

type DepartmentRow = { code: string; name_ar: string | null; name_en: string | null; factory_code?: string | null }
let channel: ReturnType<NonNullable<typeof supabase>['channel']> | null = null

function put(row: DepartmentRow | null | undefined) {
  if (!row?.code) return
  liveDepartmentNames[row.code] = { ar: row.name_ar?.trim() ?? '', en: row.name_en?.trim() ?? '' }
  if (row.factory_code) liveDepartmentFactory[row.code] = row.factory_code
}

export async function startDepartmentSync() {
  if (!supabase || channel) return
  channel = liveChannel('web-factory-departments')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'factory_departments' }, (payload) => {
      if (payload.eventType === 'DELETE') {
        const code = (payload.old as Partial<DepartmentRow>)?.code
        if (code) {
          delete liveDepartmentNames[code]
          delete liveDepartmentFactory[code]
        }
      } else {
        put(payload.new as DepartmentRow)
      }
    })
    .subscribe()
  const { data } = await supabase.from('factory_departments').select('code, name_ar, name_en, factory_code')
  for (const row of (data ?? []) as DepartmentRow[]) put(row)
}

export function stopDepartmentSync() {
  if (supabase && channel) void supabase.removeChannel(channel)
  channel = null
}
