import { computed, ref, watch } from 'vue'
import { defineStore } from 'pinia'
import { supabase } from '../api/supabase'
import { useAuthStore } from './auth'
import { liveDepartmentFactory } from '../lib/departmentSync'

export type Factory = { code: string; name_en: string; name_ar: string; sort_order: number }

// Which factory the screens show. The database already limits each user to the factories
// they may access (RLS); this store only lets users who can see more than one factory
// (admins, maintenance) switch between them. 'all' shows every accessible factory.
const STORAGE_PREFIX = 'cmms-factory'

function storageKey(userId: string | null | undefined) {
  return userId ? `${STORAGE_PREFIX}:${userId}` : STORAGE_PREFIX
}

function loadSelected(userId: string | null | undefined): string {
  try {
    return globalThis.localStorage?.getItem(storageKey(userId)) || 'all'
  } catch {
    return 'all'
  }
}

export const useFactoryStore = defineStore('factory', () => {
  const auth = useAuthStore()
  const factories = ref<Factory[]>([])
  const selected = ref<string>(loadSelected(auth.user?.id))
  const isMulti = computed(() => factories.value.length > 1)
  const current = computed(() => factories.value.find((f) => f.code === selected.value) ?? null)

  // Machines this user supervises (Telecom general/shift supervisors); shown first.
  const assignedMachines = ref<Set<string>>(new Set())
  const isAssigned = (machineId: string | null | undefined) => Boolean(machineId && assignedMachines.value.has(machineId))

  async function load() {
    if (!supabase || !auth.user) {
      factories.value = []
      assignedMachines.value = new Set()
      return
    }
    const [{ data, error }, { data: assigned }] = await Promise.all([
      supabase.rpc('rpc_my_factories'),
      supabase.from('user_machine_assignments').select('machine_id').eq('user_id', auth.user.id),
    ])
    assignedMachines.value = new Set(((assigned ?? []) as { machine_id: string }[]).map((r) => r.machine_id))
    if (error) return
    factories.value = (data ?? []) as Factory[]
    if (selected.value !== 'all' && !factories.value.some((f) => f.code === selected.value)) {
      selected.value = 'all'
    }
  }

  function select(code: string) {
    selected.value = code
    try {
      globalThis.localStorage?.setItem(storageKey(auth.user?.id), code)
    } catch {
      /* private mode: keep in-memory state */
    }
  }

  function factoryOfDept(dept: string | null | undefined): string | null {
    return dept ? liveDepartmentFactory[dept] ?? null : null
  }

  /** True when an item from this department belongs on screen for the selected factory. */
  function matchesDept(dept: string | null | undefined): boolean {
    if (selected.value === 'all' || !isMulti.value) return true
    const f = factoryOfDept(dept)
    return !f || f === selected.value
  }

  function factoryName(code: string | null | undefined, lang: 'ar' | 'en'): string {
    const f = factories.value.find((x) => x.code === code)
    if (!f) return code ?? ''
    return lang === 'ar' ? f.name_ar : f.name_en
  }

  watch(
    () => auth.user?.id,
    (id) => {
      selected.value = loadSelected(id)
      void load()
    },
    { immediate: true },
  )

  return { factories, selected, isMulti, current, assignedMachines, isAssigned, load, select, matchesDept, factoryOfDept, factoryName }
})
