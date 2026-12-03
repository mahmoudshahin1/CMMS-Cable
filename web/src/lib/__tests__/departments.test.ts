import { describe, expect, it, vi } from 'vitest'
import { setActivePinia, createPinia } from 'pinia'
import { departmentLabel } from '../workOrders'
import { useLocaleStore } from '../../stores/locale'

// Every department code that exists in factory_departments / machines.department.
const FACTORY_DEPARTMENTS = ['drawing', 'ccv', 'stranding', 'tapeArmour', 'extrusion', 'assembly', 'screening']

describe('department labels', () => {
  it('departmentLabel has a real (non-key) label for every factory department in ar and en', () => {
    for (const code of FACTORY_DEPARTMENTS) {
      for (const locale of ['ar', 'en'] as const) {
        const label = departmentLabel(code, locale)
        expect(label, `${locale}:${code}`).not.toBe(code)
        expect(label.length).toBeGreaterThan(1)
      }
    }
  })

  it('locale dictionaries (downtime + analytics departments) cover every factory department', () => {
    const mem = new Map<string, string>()
    vi.stubGlobal('localStorage', { getItem: (k: string) => mem.get(k) ?? null, setItem: (k: string, v: string) => void mem.set(k, v) })
    window.localStorage ??= globalThis.localStorage
    setActivePinia(createPinia())
    const store = useLocaleStore()
    for (const locale of ['ar', 'en'] as const) {
      store.setLocale(locale)
      for (const section of ['downtime', 'analytics']) {
        for (const code of FACTORY_DEPARTMENTS) {
          const key = `${section}.departments.${code}`
          expect(store.t(key), `${locale}:${key}`).not.toBe(key)
        }
      }
    }
  })
})
