import { describe, expect, it } from 'vitest'
import { causeText, mergedHours, periodRange, reportSheets, type StopEvent } from '../stopReport'

const event = (over: Partial<StopEvent>): StopEvent => ({
  event_id: 'e', work_order_id: 'w', work_order_code: 'DR01-007', machine_id: 'm1', code: 'DR01', name: 'Drawing 1', department: 'drawing', kind: 'mechanical',
  title: 'bearing', cause: 'worn', action_taken: 'replaced', technician: '', status: 'completed',
  started_at: '2026-12-01T08:00:00Z', ended_at: '2026-12-01T10:00:00Z', hours: 2, ...over,
})
const from = new Date('2026-12-01T00:00:00Z')
const to = new Date('2026-12-02T00:00:00Z')

describe('mergedHours', () => {
  it('counts overlapping stops of one machine once, and other machines on their own', () => {
    expect(mergedHours([
      event({}),
      event({ started_at: '2026-12-01T09:00:00Z', ended_at: '2026-12-01T11:00:00Z' }),
      event({ machine_id: 'm2' }),
    ], from, to)).toBe(5)
  })
  it('cuts a stop to the period', () => {
    expect(mergedHours([event({ started_at: '2026-11-30T20:00:00Z', ended_at: '2026-12-01T01:00:00Z' })], from, to)).toBe(1)
  })
})

describe('periodRange', () => {
  it('gives the whole previous month, also across a year', () => {
    expect(periodRange('lastMonth', new Date('2026-12-22T10:00:00Z'))).toMatchObject({ fromDate: '2026-11-01', toDate: '2026-11-30' })
    const jan = periodRange('lastMonth', new Date('2027-01-05T10:00:00Z'))
    expect([jan.fromDate, jan.toDate, jan.from.toISOString()]).toEqual(['2026-12-01', '2026-12-31', '2026-11-30T22:00:00.000Z'])
  })
})

describe('reportSheets', () => {
  const sheets = reportSheets({
    events: [event({}), event({ event_id: 'i', work_order_id: null, machine_id: 'm2', kind: 'internal', title: 'size change', cause: 'internal', action_taken: '' })],
    machines: [], period: { from, to, fromDate: '2026-12-01', toDate: '2026-12-01' }, scope: 'All', locale: 'en', departmentName: (code) => code,
  })
  it('puts each type on its own summary line', () => {
    expect(sheets[0]!.rows).toContainEqual(['Mechanical', 1, 2])
    expect(sheets[0]!.rows).toContainEqual(['Internal stops', 1, 2])
    expect(sheets[0]!.rows).toContainEqual(['Total', 2, 4])
  })
  it('lists every stop with the same number of columns as the heading', () => {
    expect(sheets[1]!.rows).toHaveLength(3)
    expect(new Set(sheets[1]!.rows.map((row) => row.length)).size).toBe(1)
  })
  it('writes the shift, not a made-up clock time, for a stop logged without one', () => {
    const [, details] = reportSheets({
      events: [event({ work_order_id: null, work_order_code: null, kind: 'internal', cause: 'internal', shift: 'shift3', shift_day: '2026-11-30' })],
      machines: [], period: { from, to, fromDate: '2026-12-01', toDate: '2026-12-01' }, scope: 'All', locale: 'en', departmentName: (code) => code,
    })
    expect(details!.rows[1]!.slice(1, 3)).toEqual(['Night shift · 30 Nov', ''])
  })
  it('does not repeat "internal" as the cause of an internal stop', () => {
    expect(causeText(event({ kind: 'internal', cause: 'internal' }), 'en')).toBe('')
    expect(causeText(event({ kind: 'internal', cause: 'electrical' }), 'en')).toBe('Electrical')
  })
})
