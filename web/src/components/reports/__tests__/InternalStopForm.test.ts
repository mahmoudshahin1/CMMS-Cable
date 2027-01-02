import { flushPromises, mount } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { useAuthStore } from '../../../stores/auth'
import { useConfigStore } from '../../../stores/config'
import { useLocaleStore } from '../../../stores/locale'

const logShiftStop = vi.fn().mockResolvedValue('id')
const logInternalStop = vi.fn().mockResolvedValue('id')
vi.mock('../../../lib/machineReports', () => ({ logShiftStop: (x: unknown) => logShiftStop(x), logInternalStop: (x: unknown) => logInternalStop(x) }))
import InternalStopForm from '../InternalStopForm.vue'

const form = () => mount(InternalStopForm, { props: { machineId: 'DR01' } })
const at = (id: string) => `[data-testid="${id}"]`
const open = async (w: ReturnType<typeof form>) => { const b = w.find(at('internal-change-shift')); if (b.exists()) await b.trigger('click') }
const choose = async (w: ReturnType<typeof form>, shift: string) => { await open(w); await w.get(at(`internal-${shift}`)).trigger('click') }

describe('the internal stop form', () => {
  beforeEach(() => {
    vi.useFakeTimers({ now: new Date('2027-01-02T10:00:00+02:00'), toFake: ['Date', 'setInterval', 'clearInterval'] })
    localStorage.clear()
    setActivePinia(createPinia())
    useLocaleStore().locale = 'en'
    useConfigStore().data = { role: 'OPERATOR', acts_as: 'OPERATOR', is_admin: false, permissions: ['stop_log'], can_do_work: [], attendance: false, settings: { internal_stop_reasons: '["Size change","Break"]' } }
    logShiftStop.mockClear().mockResolvedValue('id')
    logInternalStop.mockClear().mockResolvedValue('id')
  })

  afterEach(() => vi.useRealTimers())

  it('logs the cause, the shift and the length without asking for a clock time', async () => {
    const w = form()
    await w.get(at('internal-reason')).setValue('Size change')
    await choose(w, 'shift3')
    await w.get(at('internal-quick-120')).trigger('click')
    await w.trigger('submit')
    await flushPromises()
    expect(logShiftStop).toHaveBeenCalledWith(expect.objectContaining({ machineId: 'DR01', reason: 'Size change', shift: 'shift3', day: '2027-01-01', minutes: 120 }))
    expect(w.emitted('saved')).toEqual([['DR01']])
    expect(w.emitted('busy')).toEqual([[true], [false]])
  })
  it('follows the clock on a page left open, until somebody chooses', async () => {
    const w = form()
    await open(w)
    const day = () => (w.get(at('internal-day')).element as HTMLInputElement).value
    vi.setSystemTime(new Date('2027-01-03T16:00:00+02:00')); vi.advanceTimersByTime(30_000); await flushPromises()
    expect([day(), w.get(at('internal-shift2')).attributes('aria-checked')]).toEqual(['2027-01-03', 'true'])
    await choose(w, 'shift1')
    vi.setSystemTime(new Date('2027-01-04T01:00:00+02:00')); vi.advanceTimersByTime(30_000); await flushPromises()
    expect([day(), w.get(at('internal-shift1')).attributes('aria-checked')]).toEqual(['2027-01-03', 'true'])
  })
  const later = async (time: string) => { vi.setSystemTime(new Date(time)); vi.advanceTimersByTime(30_000); await flushPromises() }
  const fill = async (w: ReturnType<typeof form>, length = 30) => { await w.get(at('internal-reason')).setValue('Break'); await w.get(at(`internal-quick-${length}`)).trigger('click') }

  it("fills in the person's own shift and its last day, and leaves the change to them", async () => {
    useAuthStore().shift = 3
    const w = form()
    expect(w.find(at('internal-shift3')).exists()).toBe(false)
    expect(w.get(at('internal-shift-line')).text()).toContain('Night shift · 1 Jan')
    expect(w.get(at('internal-shift-line')).text()).toContain('your shift')
    expect(w.find(at('internal-not-running')).exists()).toBe(true)
    await fill(w); await w.trigger('submit'); await flushPromises()
    await choose(w, 'shift1')
    expect(w.find(at('internal-not-running')).exists()).toBe(false)
    await fill(w); await w.trigger('submit'); await flushPromises()
    expect(logShiftStop.mock.calls.map(([x]) => [x.shift, x.day])).toEqual([['shift3', '2027-01-01'], ['shift1', '2027-01-02']])
  })
  it('keeps to their own shift when the running one changes, on its new day', async () => {
    useAuthStore().shift = 1
    const w = form()
    await later('2027-01-02T16:00:00+02:00')
    expect(w.get(at('internal-shift-line')).text()).toContain('Morning shift · 2 Jan')
    await later('2027-01-03T08:00:00+02:00')
    expect(w.get(at('internal-shift-line')).text()).toContain('Morning shift · 3 Jan')
  })
  it('takes a shift that arrives after the page, and the running one for whoever has none', async () => {
    const w = form()
    expect(w.get(at('internal-shift-line')).text()).toContain('Morning shift')
    expect(w.get(at('internal-shift-line')).text()).not.toContain('your shift')
    useAuthStore().shift = 2
    await flushPromises()
    expect(w.get(at('internal-shift-line')).text()).toContain('Afternoon shift · 1 Jan')
  })
  it('keeps the chosen shift for the next stop, whatever the clock says', async () => {
    const w = form()
    await choose(w, 'shift3')
    await fill(w); await w.trigger('submit'); await flushPromises()
    await later('2027-01-02T16:00:00+02:00')
    await fill(w, 60); await w.trigger('submit'); await flushPromises()
    expect(logShiftStop.mock.calls.map(([x]) => [x.shift, x.day, x.minutes])).toEqual([['shift3', '2027-01-01', 30], ['shift3', '2027-01-01', 60]])
  })
  it('sends a lost stop again as it was, even in the next shift', async () => {
    logShiftStop.mockRejectedValueOnce(new Error('Failed to fetch'))
    const w = form()
    await fill(w); await w.trigger('submit'); await flushPromises()
    await later('2027-01-02T16:00:00+02:00')
    await w.trigger('submit'); await flushPromises()
    const [a, b] = logShiftStop.mock.calls.map(([x]) => x)
    expect(b).toEqual(a)
    expect(b.shift).toBe('shift1')
  })
  it('keeps a day picked before the shift', async () => {
    const w = form()
    await open(w)
    await w.get(at('internal-day')).setValue('2026-12-30')
    await choose(w, 'shift2')
    expect((w.get(at('internal-day')).element as HTMLInputElement).value).toBe('2026-12-30')
  })
  it('cannot be changed while it is being saved', async () => {
    let answer = (_: unknown) => {}
    logShiftStop.mockReturnValueOnce(new Promise((done) => { answer = done }))
    const w = form()
    await fill(w); await w.trigger('submit')
    expect(w.get('fieldset').attributes('disabled')).toBeDefined()
    answer('id'); await flushPromises()
    expect(w.get('fieldset').attributes('disabled')).toBeUndefined()
  })
  it('takes a cause people write and a length they type', async () => {
    const w = form()
    await w.get(at('internal-reason')).setValue('…')
    await w.get(at('internal-reason-text')).setValue(' Wire break ')
    await w.get(at('internal-hours')).setValue(1)
    await w.get(at('internal-minutes')).setValue(20)
    await w.trigger('submit')
    expect(logShiftStop).toHaveBeenCalledWith(expect.objectContaining({ reason: 'Wire break', shift: 'shift1', day: '2027-01-02', minutes: 80 }))
  })
  it('keeps exact times for whoever knows them, inside the shift only', async () => {
    const w = form()
    await w.get(at('internal-reason')).setValue('Break')
    await w.get(at('internal-exact')).trigger('click')
    await w.get(at('internal-from')).setValue('16:00')
    await w.get(at('internal-to')).setValue('16:30')
    await w.trigger('submit')
    expect(w.get('[role=alert]').text()).toContain('inside the morning shift')
    await w.get(at('internal-from')).setValue('08:00')
    await w.get(at('internal-to')).setValue('08:30')
    await w.trigger('submit')
    expect(logInternalStop).toHaveBeenCalledWith(expect.objectContaining({ startedAt: new Date('2027-01-02T08:00:00+02:00'), endedAt: new Date('2027-01-02T08:30:00+02:00') }))
    expect(logShiftStop).not.toHaveBeenCalled()
  })
  it('asks for what is missing and sends nothing', async () => {
    const w = form()
    await w.trigger('submit')
    expect(w.get('[role=alert]').text()).toBe('Choose the cause or write it')
    await w.get(at('internal-reason')).setValue('Break')
    await w.trigger('submit')
    expect(w.get('[role=alert]').text()).toBe('Type how long it took')
    expect(logShiftStop).not.toHaveBeenCalled()
  })
  it('sends the same press under the same name, and a changed one under another', async () => {
    logShiftStop.mockRejectedValue(new Error('Failed to fetch'))
    const w = form()
    await w.get(at('internal-reason')).setValue('Break')
    await w.get(at('internal-quick-30')).trigger('click')
    await w.trigger('submit'); await flushPromises()
    await w.trigger('submit'); await flushPromises()
    await w.get(at('internal-quick-60')).trigger('click')
    await w.trigger('submit'); await flushPromises()
    const [a, b, c] = logShiftStop.mock.calls.map(([x]) => x.command)
    expect(a).toBe(b)
    expect(c).not.toBe(a)
  })
})
