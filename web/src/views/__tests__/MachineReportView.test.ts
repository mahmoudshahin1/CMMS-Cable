import { readFileSync } from 'node:fs'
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
  repaired_at: kind === 'internal' ? null : over.ended_at ?? '2027-01-01T09:00:00Z',
})
const machines = vi.fn<() => object[]>()
const row = (code: string, over: object = {}) => ({
  machine_id: code, code, name: code, department: 'drawing', status: 'running', calendar_hours: 24, running_hours: 23, downtime_hours: 1, breakdown_count: 1,
  mechanical_count: 1, electrical_count: 0, both_count: 0, internal_stop_hours: 0, internal_stop_count: 0, finished_count: 0, finished_hours: 0, ...over,
})
const events = vi.fn<() => Promise<StopEvent[]>>()
let more = false
const excel = vi.fn()
const pdf = vi.fn()
vi.mock('../../lib/machineReports', () => ({
  fetchStopDays: async () => [{ day: '2027-01-01', department: 'drawing', breakdown_hours: 1, other_hours: 0 }],
  fetchMachineReport: async () => machines(),
}))
vi.mock('../../lib/stopReport', async (original) => ({ ...(await original<object>()), fetchReportStops: async () => ({ events: await events(), more }), downloadExcel: (...args: unknown[]) => excel(...args), saveFile: (...args: unknown[]) => pdf(...args) }))
vi.mock('../../lib/reportFonts', () => ({ reportFonts: async () => ({ regular: readFileSync('src/assets/fonts/Cairo-Regular.ttf'), bold: readFileSync('src/assets/fonts/Cairo-Bold.ttf') }) }))
vi.mock('../../lib/people', () => ({ fetchNames: async (ids: string[]) => Object.fromEntries(ids.filter(Boolean).map((id) => [id, `Name ${id}`])) }))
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
    window.history.replaceState(null, '')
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
    await w.get(at('tab-machine')).trigger('click')
    expect(w.text()).toContain('your departments only')
  })

  it('claims no zero when the period has more stops than it got', async () => {
    more = true
    events.mockResolvedValue(Array.from({ length: 50 }, (_, i) => stop(`i${i}`, 'internal', { title: `cause ${i % 40}` })))
    const w = await page('MAINTENANCE_ENGINEER')
    expect(w.get(at('section-mechanical')).text()).toContain('None in the part shown')
    expect(w.get(at('section-internal')).findAll('.groups li')).toHaveLength(8 + 1 + 1)
    await w.get(at('tab-machine')).trigger('click')
    expect(w.get(at('report-limited')).text()).toContain('latest 50 stops')
  })

  const pick = async (w: Awaited<ReturnType<typeof page>>, key: string, value: string) => {
    if (!w.find(at(`pick-${key}-${value}`)).exists()) await w.get(at(`choice-${key}`)).trigger('click')
    await w.get(at(`pick-${key}-${value}`)).setValue(true)
  }
  const crew = { reporter: 'op1', people: ['ahmed'], people_hours: [1], helpers: [], repair_hours: 1 }
  const mixed = () => [
    stop('a', 'mechanical', crew), stop('b', 'electrical', { ...crew, people: ['sayed'], helpers: ['ahmed'], reporter: 'op2', ended_at: '2027-01-01T14:30:00Z' }),
    stop('c', 'mechanical', { ...crew, people: ['sayed'], started_at: '2027-01-01T15:00:00Z', ended_at: '2027-01-01T16:00:00Z' }), stop('i', 'internal', { reporter: 'op1' }),
  ]

  it('narrows by everything that is picked together, and takes each off again', async () => {
    events.mockResolvedValue(mixed())
    const w = await page('MAINTENANCE_ENGINEER')
    await pick(w, 'person', 'ahmed')
    expect(w.findAll('a.event')).toHaveLength(2)
    expect(w.text()).toContain('Maintenance: Name sayed (helper: Name ahmed)')
    await pick(w, 'kind', 'electrical')
    expect(w.findAll('a.event').map((e) => e.attributes('data-testid'))).toEqual(['event-b'])
    expect(w.get(at('picked')).text()).toContain('Maintenance person: Name ahmed')
    await w.get('[aria-label="Remove Electrical"]').trigger('click')
    expect(w.findAll('a.event')).toHaveLength(2)
    await w.get(at('clear-choices')).trigger('click')
    expect(w.findAll('a.event')).toHaveLength(4)
    expect(w.find(at('picked')).exists()).toBe(false)
  })

  it('leaves out the running share once the choice is a person or a shift, as it cannot be divided by them', async () => {
    events.mockResolvedValue(mixed())
    const w = await page('MAINTENANCE_ENGINEER')
    expect(w.find(at('run-summary')).exists()).toBe(true)
    await pick(w, 'shift', 'shift2')
    expect(w.find(at('run-summary')).exists()).toBe(false)
    await w.get(at('tab-machine')).trigger('click')
    expect(w.get(at('totals-machine')).text()).toContain('1 h')
    expect(w.text()).not.toContain('Running 9')
  })

  it('adds up by person, shift and operator, and a line opens its stops', async () => {
    events.mockResolvedValue(mixed())
    const w = await page('MAINTENANCE_ENGINEER')
    await w.get(at('tab-person')).trigger('click')
    expect(w.get(at('total-ahmed')).findAll('td').map((c) => c.text())).toEqual(['2', '2', '1 h', '1', '1', '1'])
    await w.get(at('tab-shift')).trigger('click')
    expect(w.get(at('total-shift2')).findAll('td').map((c) => c.text())).toEqual(['1', '1 h', '1', '0', '0', '2', '2 h'])
    await w.get(at('total-shift2')).findAll('button')[1]!.trigger('click')
    expect(w.findAll('a.event').map((e) => e.attributes('data-testid'))).toEqual(['event-c', 'event-b'])
    await w.get(at('clear-choices')).trigger('click')
    await w.get(at('tab-reporter')).trigger('click')
    await w.get(at('total-op2')).get('button').trigger('click')
    expect(w.findAll('a.event').map((e) => e.attributes('data-testid'))).toEqual(['event-b'])
  })

  it('exports exactly what was picked, as Excel and as PDF', async () => {
    events.mockResolvedValue(mixed())
    const w = await page('MAINTENANCE_ENGINEER')
    await pick(w, 'person', 'ahmed')
    await pick(w, 'kind', 'electrical')
    await w.get(at('export-excel')).trigger('click')
    await vi.waitFor(() => expect(excel).toHaveBeenCalledOnce())
    const sheets = excel.mock.calls[0]![0] as { name: string; rows: unknown[][] }[]
    expect(sheets.map((s) => s.name)).toEqual(['Summary', 'Electrical', 'By machine', 'By shift', 'By operator', 'By maintenance person'])
    expect(sheets[0]!.rows).toContainEqual(['Maintenance person', 'Name ahmed'])
    expect(sheets[0]!.rows.some((r) => r[0] === 'Running %')).toBe(false)
    const [head, row, ...rest] = sheets[1]!.rows.slice(4) as string[][]
    expect(rest).toEqual([])
    const cell = (title: string) => row![head!.indexOf(title)]
    expect([cell('Order'), cell('Operator (reported by)'), cell('Maintenance'), cell('Helpers'), cell('Shift it began on'), cell('Shift that finished it'), cell('Repair hours')]).toEqual(['DR01-b', 'Name op2', 'Name sayed', 'Name ahmed', 'Morning shift', 'Afternoon shift', 1])
    expect(sheets[5]!.rows.map((r) => r[0]).slice(0, 2)).toEqual(['Maintenance person', 'Name ahmed'])
    await vi.waitFor(() => expect(w.get(at('export-pdf')).attributes('disabled')).toBeUndefined())
    await w.get(at('export-pdf')).trigger('click')
    await vi.waitFor(() => expect(pdf).toHaveBeenCalledOnce())
    expect(pdf.mock.calls[0]!.slice(1)).toEqual(['application/pdf', 'stops-2027-01-01_2027-01-01.pdf'])
    expect(Buffer.from(pdf.mock.calls[0]![0] as Uint8Array).toString('latin1', 0, 8)).toBe('%PDF-1.7')
  })

  it('is as it was left when the reader comes back from a stop', async () => {
    events.mockResolvedValue(mixed())
    const w = await page('MAINTENANCE_ENGINEER')
    await pick(w, 'reporter', 'op2')
    await w.get(at('report-search')).setValue('fault')
    await w.get(at('report-search')).trigger('change')
    w.unmount()
    const again = await page('MAINTENANCE_ENGINEER')
    expect(again.findAll('a.event')).toHaveLength(1)
    expect((again.get(at('report-search')).element as HTMLInputElement).value).toBe('fault')
    again.unmount()
    useAuthStore().user = { id: 'somebody-else' } as never
    expect((await page('MAINTENANCE_ENGINEER')).findAll('a.event')).toHaveLength(4)
  })

  it('keeps the name of somebody picked who has no stops in the next period, and says none fit', async () => {
    events.mockResolvedValue(mixed())
    const w = await page('MAINTENANCE_ENGINEER')
    await pick(w, 'person', 'ahmed')
    events.mockResolvedValue([stop('i', 'internal')])
    await w.get(at('period-daily')).trigger('click')
    await flushPromises()
    expect(w.get(at('picked')).text()).toContain('Name ahmed')
    expect(w.get(at('section-internal')).text()).toContain('None with these choices')
    await w.get(at('tab-person')).trigger('click')
    expect(w.text()).toContain('Nobody from maintenance')
  })
})
