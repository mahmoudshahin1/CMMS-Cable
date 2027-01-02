import { flushPromises, mount } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { createMemoryHistory, createRouter } from 'vue-router'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { useAuthStore } from '../../stores/auth'
import { useConfigStore } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'

vi.mock('../../api/supabase', () => {
  const rows = { data: [{ id: 'DR01', code: 'DR01', name: 'Drawing 1', department: 'drawing', status: 'running' }], error: null }
  return { supabase: { from: () => ({ select: () => ({ order: () => Promise.resolve(rows) }) }) }, liveChannel: vi.fn() }
})
import { takeSavedStop } from '../../lib/savedStop'
import InternalStopForm from '../../components/reports/InternalStopForm.vue'
import CreateWorkOrderView from '../CreateWorkOrderView.vue'

const at = (id: string) => `[data-testid="${id}"]`
async function open(permissions: string[], feature = 'on') {
  setActivePinia(createPinia())
  useLocaleStore().locale = 'en'
  useAuthStore()
  useConfigStore().data = { role: 'ADMIN', acts_as: 'ADMIN', is_admin: true, permissions, can_do_work: [], attendance: false, settings: { features: JSON.stringify({ internal_stops: feature }), internal_stop_reasons: '["Break"]' } }
  const router = createRouter({ history: createMemoryHistory(), routes: [{ path: '/:all(.*)*', component: { template: '<i/>' } }] })
  await router.push('/work-orders/new?machine=DR01')
  const w = mount(CreateWorkOrderView, { global: { plugins: [router] } })
  await flushPromises()
  return w
}

describe('reporting from a machine', () => {
  beforeEach(() => localStorage.clear())

  it('asks first: a fault for maintenance, or an internal stop', async () => {
    const w = await open(['order_create', 'stop_log'])
    expect(w.get(at('picked-machine')).text()).toContain('DR01')
    expect(w.find(at('create-wo-submit')).exists() || w.find(at('internal-stop-form')).exists()).toBe(false)
    await w.get(at('report-kind-fault')).trigger('click')
    expect([w.find(at('breakdown-type-mechanical')).exists(), w.find(at('breakdown-type-electrical')).exists(), w.find(at('create-wo-submit')).exists()]).toEqual([true, true, true])
    await w.get(at('report-kind-stop')).trigger('click')
    expect([w.find(at('internal-stop-form')).exists(), w.find(at('create-wo-submit')).exists()]).toEqual([true, false])
  })
  it('goes to the machine after a stop, which says once that it is saved', async () => {
    const w = await open(['order_create', 'stop_log'])
    await w.get(at('report-kind-stop')).trigger('click')
    w.getComponent(InternalStopForm).vm.$emit('saved', 'DR01')
    await flushPromises()
    expect(w.vm.$router.currentRoute.value.fullPath).toBe('/machines/DR01?stops=internal')
    expect([takeSavedStop(), takeSavedStop()]).toEqual([true, false])
  })
  it('goes straight to the fault for whoever may not log stops, or when they are off', async () => {
    for (const w of [await open(['order_create']), await open(['order_create', 'stop_log'], 'off')]) {
      expect(w.find(at('report-kind-stop')).exists()).toBe(false)
      expect(w.find(at('create-wo-submit')).exists()).toBe(true)
    }
  })
})
