import { flushPromises, mount } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { createMemoryHistory, createRouter } from 'vue-router'
import type { StopEvent } from '../../lib/stopReport'
import { useAuthStore } from '../../stores/auth'
import { useDeptScopeStore } from '../../stores/deptScope'
import { useLocaleStore } from '../../stores/locale'

const stop = (id: string, kind: StopEvent['kind'], over: Partial<StopEvent> = {}): StopEvent => ({
  event_id: id, work_order_id: kind === 'internal' ? null : `w-${id}`, work_order_code: kind === 'internal' ? null : `DR01-${id}`, machine_id: 'DR01', code: 'DR01', name: 'Drawing 1',
  department: 'drawing', kind, title: kind === 'internal' ? 'Size change' : 'fault', cause: kind === 'internal' ? 'internal' : '', action_taken: '', technician: '', status: 'completed',
  started_at: '2027-01-01T08:00:00Z', ended_at: '2027-01-01T09:00:00Z', hours: 1, ...over,
})
const machines = vi.fn<() => object[]>()
const row = (code: string, over: object = {}) => ({
  machine_id: code, code, name: code, department: 'drawing', status: 'running', calendar_hours: 24, running_hours: 23, downtime_hours: 1, breakdown_count: 1,
  mechanical_count: 1, electrical_count: 0, both_count: 0, internal_stop_hours: 0, internal_stop_count: 0, finished_count: 0, finished_hours: 0, ...over,
})
const events = vi.fn<() => Promise<StopEvent[]>>()
let more = false
vi.mock('../../lib/machineReports', () => ({
  fetchStopDays: async () => [{ day: '2027-01-01', department: 'drawing', breakdown_hours: 1, other_hours: 0 }],
  fetchMachineReport: async () => machines(),
}))
vi.mock('../../lib/stopReport', async (original) => ({ ...(await original<object>()), fetchReportStops: async () => ({ events: await events(), more }) }))
import MachineReportView from '../MachineReportView.vue'

const at = (id: string) => `[data-testid="${id}"]`
async function page(role: string, url = '/reports/machines?from=2027-01-01&to=2027-01-01') {
  useAuthStore().role = role
  const router = createRouter({ history: createMemoryHistory(), routes: [{ path: '/:all(.*)*', component: { template: '<i/>' } }] })
  await router.push(url)
  const w = mount(MachineReportView, { global: { plugins: [router], stubs: { StopDaysChart: true } } })
  await flushPromises()
  return w
}

describe('the report page', () => {
  beforeEach(() => {
    vi.useFakeTimers({ now: new Date('2027-01-02T10:00:00+02:00'), toFake: ['Date'] })
    localStorage.clear()
    more = false
    setActivePinia(createPinia())
    useLocaleStore().locale = 'en'
    machines.mockReturnValue([row('DR01', { running_hours: 22, internal_stop_hours: 1, internal_stop_count: 1 })])
    events.mockResolvedValue([...Array.from({ length: 12 }, (_, i) => stop(`m${i}`, 'mechanical')), stop('i1', 'internal')])
  })
  afterEach(() => vi.useRealTimers())

  it('gives each type a part with its count, hours and own stops', async () => {
    const w = await page('MAINTENANCE_ENGINEER')
    expect(w.findAll('section.type').map((s) => s.attributes('data-testid'))).toEqual(['section-mechanical', 'section-electrical', 'section-internal'])
    expect(w.get(at('section-mechanical')).text()).toContain('12 stops · 1 h')
    expect(w.get(at('section-electrical')).text()).toContain('None in this period')
    const internal = w.get(at('section-internal'))
    expect(internal.findAll('a.event')).toHaveLength(1)
    expect(internal.text()).toContain('By cause')
    expect(internal.text()).toContain('Morning shift')
    expect(internal.text()).not.toContain('Work done')
  })

  it('shows ten of a long part on the screen and all of it on paper, and opens the rest', async () => {
    const w = await page('MAINTENANCE_ENGINEER')
    const part = w.get(at('section-mechanical'))
    expect(part.findAll('a.event')).toHaveLength(10)
    window.dispatchEvent(new Event('beforeprint'))
    await flushPromises()
    expect(part.findAll('a.event')).toHaveLength(12)
    window.dispatchEvent(new Event('afterprint'))
    await flushPromises()
    expect(part.findAll('a.event')).toHaveLength(10)
    await part.get(at('section-all-mechanical')).trigger('click')
    expect(w.findAll('section.type')).toHaveLength(1)
    expect(w.findAll('a.event')).toHaveLength(12)
    await w.get(at('kind-all')).trigger('click')
    expect(w.findAll('section.type')).toHaveLength(3)
  })

  it('shows no zero for internal stops to whoever is not shown them', async () => {
    events.mockResolvedValue([stop('m', 'mechanical')])
    machines.mockReturnValue([row('DR01')])
    const w = await page('MAINTENANCE_SUPERVISOR', '/reports/machines?from=2027-01-01&to=2027-01-01&kind=internal')
    expect(w.find(at('section-internal')).exists()).toBe(false)
    expect(w.find(at('kind-internal')).exists()).toBe(false)
    expect(w.findAll('section.type')).toHaveLength(2)
    expect(w.get(at('run-summary')).text()).not.toContain('Internal stops')
    expect(w.text()).toContain('not shown to your account')
  })

  it('keeps the name of internal hours that are there, and says they are only some', async () => {
    const w = await page('MAINTENANCE_SUPERVISOR')
    expect(w.get(at('run-summary')).text()).toContain('Internal stops')
    expect(w.get(at('section-internal')).text()).toContain('only some of the internal stops')
  })

  it('says on every tab that production is shown its own departments only', async () => {
    useAuthStore().department = 'drawing'
    useDeptScopeStore().setShowOther(true)
    machines.mockReturnValue([row('DR01'), row('ST01', { department: 'stranding' })])
    const w = await page('PRODUCTION_ENGINEER')
    expect(w.get(at('section-internal')).text()).toContain('your departments only')
    await w.get(at('kind-mechanical')).trigger('click')
    expect(w.text()).toContain('your departments only')
    await w.get(at('tab-machines')).trigger('click')
    expect(w.text()).toContain('your departments only')
  })

  it('claims no zero when the period has more stops than it got', async () => {
    more = true
    events.mockResolvedValue(Array.from({ length: 50 }, (_, i) => stop(`i${i}`, 'internal', { title: `cause ${i % 40}` })))
    const w = await page('MAINTENANCE_ENGINEER')
    expect(w.get(at('section-mechanical')).text()).toContain('None in the part shown')
    expect(w.get(at('section-internal')).findAll('.groups li')).toHaveLength(8 + 1 + 1)
    await w.get(at('tab-machines')).trigger('click')
    expect(w.get(at('report-limited')).text()).toContain('latest 50 stops')
  })
})
