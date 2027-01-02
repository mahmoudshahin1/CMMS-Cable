import { describe, expect, it } from 'vitest'
import { CHOICE_KEYS, choicesInWords, crewText, noChoices, NOBODY, optionsOf, pickStops, searchable, splitsTime, stopTotals, totalsColumns, totalsNote, type ChoiceContext, type Choices, type GroupKey } from '../stopChoices'
import type { StopEvent } from '../stopReport'

const ctx: ChoiceContext = { locale: 'ar', shifts: { shift1: '07:30', shift2: '15:30', shift3: '23:00' }, names: { op1: 'محمد على', op2: 'هدى', ahmed: 'أحمد سمير', sayed: 'سيد', ali: 'علي' } }
const machines = { DR01: 'DR01 · السحب 1', DR02: 'DR02', ST10: 'ST10', ST9: 'ST9' }
const stop = (id: string, over: Partial<StopEvent> = {}): StopEvent => ({
  event_id: id, work_order_id: `w${id}`, work_order_code: `DR01-${id}`, machine_id: 'DR01', code: 'DR01', name: 'السحب 1', department: 'drawing', kind: 'mechanical', title: 'كسر في السِّير', cause: '', action_taken: '',
  technician: '', status: 'completed', started_at: '2027-01-01T08:00:00+02:00', ended_at: '2027-01-01T10:00:00+02:00', hours: 2, reporter: 'op1', people: ['ahmed'], people_hours: [1.5], helpers: [], repair_hours: 1.5, ...over,
  repaired_at: 'repaired_at' in over ? over.repaired_at : over.kind === 'internal' ? null : 'ended_at' in over ? over.ended_at : '2027-01-01T10:00:00+02:00',
})
const events = [
  stop('1'),
  // Began in the morning, finished by the afternoon; two men and a helper.
  stop('2', { kind: 'electrical', reporter: 'op2', ended_at: '2027-01-01T17:00:00+02:00', hours: 9, people: ['ahmed', 'sayed'], people_hours: [1, 2.5], helpers: ['ali'], repair_hours: 3.5 }),
  stop('3', { machine_id: 'DR02', code: 'DR02', name: 'DR02', started_at: '2027-01-02T01:00:00+02:00', ended_at: null, hours: 5, people: [], people_hours: [], repair_hours: null, status: 'open', title: 'صوت عالى' }),
  stop('4', { machine_id: 'DR02', code: 'DR02', name: 'DR02', people_hours: [null], repair_hours: null }),
  stop('5', { kind: 'internal', work_order_id: null, work_order_code: null, title: 'تغيير مقاس', cause: 'internal', started_at: '2027-01-02T10:00:00+02:00', ended_at: '2027-01-02T11:00:00+02:00', shift: 'shift3', shift_day: '2027-01-01', people: [], people_hours: [], repair_hours: null, reporter: null, hours: 1 }),
]
const choose = (over: Partial<Choices>): Choices => ({ ...noChoices(), ...over })
const ids = (c: Partial<Choices>) => pickStops(events, choose(c), ctx).map((e) => e.event_id).join('')
const period = { from: new Date('2027-01-01T00:00:00+02:00'), to: new Date('2027-01-03T00:00:00+02:00') }

describe('the choices of the report', () => {
  it('each narrows, and all hold together', () => {
    expect(ids({})).toBe('12345')
    expect(ids({ machine: ['DR02'] })).toBe('34')
    expect(ids({ machine: ['DR01', 'DR02'], kind: ['electrical', 'internal'] })).toBe('25')
    expect(ids({ reporter: ['op1'], shift: ['shift1'] })).toBe('14')
    expect(ids({ shift: ['shift3'] })).toBe('35') // By the clock, and by the shift it was logged on.
    expect(ids({ fixed: ['shift2'] })).toBe('2')
    expect(ids({ state: ['on'] })).toBe('3')
    expect(ids({ cause: ['تغيير مقاس'] })).toBe('5')
    expect(ids({ dept: ['stranding'] })).toBe('')
  })
  it('finds a person by what he repaired and by what he helped with', () => {
    expect(ids({ person: ['sayed'] })).toBe('2')
    expect(ids({ person: ['ali'] })).toBe('2')
    expect(ids({ person: ['ahmed'], kind: ['mechanical'] })).toBe('14')
    expect(ids({ person: [NOBODY] })).toBe('3') // A fault nobody took; an internal stop is not one.
    expect(ids({ reporter: [NOBODY] })).toBe('5')
  })
  it('searches every word, however it is spelled', () => {
    expect(ids({ search: 'السير' })).toBe('124')
    expect(ids({ search: 'صوت عالي' })).toBe('3')
    expect(ids({ search: 'احمد dr02' })).toBe('4')
    expect(ids({ search: 'سمير غير موجود' })).toBe('')
    expect(searchable('أُولى ٣ خَزّان')).toBe('اولي 3 خزان')
  })
  it('counts what every list still holds next to the other choices, and keeps what is picked', () => {
    const list = (key: Parameters<typeof optionsOf>[1], c: Partial<Choices>, always?: string[]) => optionsOf(events, key, choose(c), ctx, machines, always).map((o) => `${o.label}=${o.count}`)
    expect(list('kind', { kind: ['mechanical'] })).toEqual(['ميكانيكا=3', 'كهرباء=1', 'توقفات داخلية=1'])
    expect(list('person', {})).toEqual(['أحمد سمير=3', 'سيد=1', 'علي=1', 'من غير اسم من الصيانة=1'])
    expect(list('person', { machine: ['DR02'], person: ['sayed'] })).toEqual(['أحمد سمير=1', 'سيد=0', 'من غير اسم من الصيانة=1'])
    expect(list('machine', { kind: ['internal'] }, ['ST10', 'ST9', 'DR01'])).toEqual(['DR01 · السحب 1=1', 'ST9=0', 'ST10=0'])
    expect(list('shift', {})).toEqual(['وردية الصبح=3', 'وردية الليل=2'])
  })
  it('says in words what was picked', () => {
    expect(choicesInWords(choose({ machine: ['DR01'], person: ['ahmed', 'sayed'], search: ' سير ' }), ctx, machines).map((c) => `${c.title}: ${c.values.join('، ')}`))
      .toEqual(['الماكينة: DR01 · السحب 1', 'شخص الصيانة: أحمد سمير، سيد', 'كلمة البحث: سير'])
    expect([splitsTime(choose({ machine: ['x'], dept: ['d'], kind: ['internal'] })), splitsTime(choose({ person: ['x'] })), splitsTime(choose({ search: ' ' }))]).toEqual([false, true, false])
  })
  it('names the crew', () => {
    expect(crewText(events[1]!, ctx)).toBe('أحمد سمير، سيد (مساعد: علي)')
    expect(crewText(stop('x', { people: [], helpers: ['ali'] }), ctx)).toBe('مساعد: علي')
    expect(crewText(events[4]!, ctx)).toBe('')
  })
})

describe('how much each of them did', () => {
  const rows = (by: GroupKey, c: Partial<Choices> = {}, context = ctx) => stopTotals(events, choose(c), by, period, context, machines)
  const totals = (by: GroupKey, c: Partial<Choices> = {}) => Object.fromEntries(rows(by, c).map((r) => [r.value, r]))
  it('of a person: his faults, those that are over, his own hours, and those he only helped with', () => {
    const t = totals('person')
    expect(t.ahmed).toMatchObject({ count: 3, finished: 3, repair: 2.5, unknown: 1, helped: 0, kinds: { mechanical: 2, electrical: 1 } })
    expect(t.sayed).toMatchObject({ count: 1, finished: 1, repair: 2.5, helped: 0 })
    expect(t.ali).toMatchObject({ count: 1, finished: 1, repair: null, helped: 1, unknown: 0 }) // Over, and his hours are not recorded.
    expect(t[NOBODY]).toMatchObject({ count: 1, finished: 0, repair: null })
    expect(rows('person').at(-1)!.value).toBe(NOBODY)
    expect(totalsNote('person', 'en')).toContain('nobody recorded the time')
    expect(stopTotals([events[3]!], noChoices(), 'person', period, ctx, machines)).toMatchObject([{ count: 1, repair: null, unknown: 1 }])
  })
  it('of a shift: what began on it, and apart from that what it finished', () => {
    const t = totals('shift')
    expect(t.shift1).toMatchObject({ count: 3, finished: 2, repair: 1.5, unknown: 1 })
    expect(t.shift2).toMatchObject({ count: 0, hours: 0, finished: 1, repair: 3.5 })
    expect(t.shift3).toMatchObject({ count: 2, finished: 0 })
    expect(rows('shift').map((r) => r.value)).toEqual(['shift1', 'shift2', 'shift3'])
  })
  it('of one that was picked: that one alone, with all it did', () => {
    // The afternoon began nothing, and finished what began in the morning.
    expect(rows('shift', { shift: ['shift2'] })).toMatchObject([{ value: 'shift2', count: 0, finished: 1, repair: 3.5 }])
    expect(rows('shift', { fixed: ['shift1'] })).toMatchObject([{ value: 'shift1', count: 3, finished: 2 }])
    expect(rows('person', { person: ['ahmed'] }).map((r) => r.value)).toEqual(['ahmed'])
    expect(rows('shift', { shift: ['shift1'], person: ['sayed'] })).toMatchObject([{ value: 'shift1', count: 1, finished: 0 }])
  })
  it('gives a shift only the hours of the person that was picked', () => {
    expect(rows('shift', { person: ['sayed'] }).find((r) => r.value === 'shift2')).toMatchObject({ finished: 1, repair: 2.5 })
    expect(rows('shift', { person: ['ali'] }).find((r) => r.value === 'shift2')).toMatchObject({ finished: 1, repair: null, unknown: 1 })
  })
  it('counts a fault once, when it was repaired for good', () => {
    // It ran in part at ten in the morning; the afternoon finished it.
    const part = [stop('p', { ended_at: '2027-01-01T10:00:00+02:00', repaired_at: '2027-01-01T18:00:00+02:00' }), stop('q', { repaired_at: null })]
    const t = stopTotals(part, noChoices(), 'shift', period, ctx, machines)
    expect(t).toMatchObject([{ value: 'shift1', count: 2, finished: 0 }, { value: 'shift2', count: 0, finished: 1 }])
  })
  it('counts a repair that ended after the period as not finished in it', () => {
    const until = new Date('2027-01-01T12:00:00+02:00')
    expect(rows('shift', {}, { ...ctx, until }).find((r) => r.value === 'shift2')).toBeUndefined()
    expect(rows('person', {}, { ...ctx, until }).find((r) => r.value === 'sayed')).toMatchObject({ count: 1, finished: 0 })
    expect(pickStops(events, choose({ fixed: ['shift2'] }), { ...ctx, until })).toEqual([])
  })
  it('of a period with five thousand stops is quick', () => {
    const many = Array.from({ length: 5000 }, (_, i) => ({ ...events[i % 5]!, event_id: `n${i}` }))
    const c = choose({ shift: ['shift1'], fixed: ['shift1'], search: 'dr0' })
    const began = performance.now()
    for (const key of CHOICE_KEYS) optionsOf(many, key, c, ctx, machines)
    stopTotals(many, c, 'person', period, ctx, machines)
    for (const key of CHOICE_KEYS) optionsOf(many, key, { ...c, search: 'dr01' }, ctx, machines)
    expect(performance.now() - began).toBeLessThan(3000)
  })
  it('of a machine and an operator: stops and hours, an hour with two stops counted once', () => {
    expect(totals('machine').DR01).toMatchObject({ count: 3, hours: 10, kinds: { mechanical: 1, electrical: 1, internal: 1 } })
    expect(totals('reporter').op1).toMatchObject({ count: 3 })
    expect(totals('reporter')[NOBODY]).toMatchObject({ count: 1, label: 'مش متسجّل' })
  })
  it('has a column for each type only when there is more than one', () => {
    expect(totalsColumns('machine', ['mechanical'], 'en').map((c) => c.title)).toEqual(['Stops', 'Stopped hours'])
    expect(totalsColumns('person', ['mechanical', 'electrical', 'internal'], 'en').map((c) => c.title)).toEqual(['Faults they were on', 'Of them finished in the period', 'Their hours of repair', 'Mechanical', 'Electrical', 'Helper on'])
  })
})
