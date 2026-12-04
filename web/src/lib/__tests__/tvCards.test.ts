import { describe, expect, it } from 'vitest'
import { buildTvRows, TV_DEPARTMENT_ORDER, TV_WINDOW_HOURS, tvCardColor, type TvWorkOrder } from '../tvCards'

const now = new Date('2026-12-04T12:00:00Z')
const hoursAgo = (h: number) => new Date(now.getTime() - h * 3_600_000).toISOString()

function wo(over: Partial<TvWorkOrder>): TvWorkOrder {
  return {
    id: 'x', title: 't', type: 'breakdown', status: 'open', department: 'drawing', machineCode: 'DR01',
    created_at: hoursAgo(1), completed_at: null, due_at: null, hasPmException: false, ...over,
  }
}

describe('tvCardColor', () => {
  it('red: an active breakdown, however old (it is still the current situation)', () => {
    expect(tvCardColor(wo({ status: 'open' }), now)).toBe('red')
    expect(tvCardColor(wo({ status: 'inProgress', created_at: hoursAgo(40) }), now)).toBe('red')
    expect(tvCardColor(wo({ type: 'corrective', status: 'pendingParts' }), now)).toBe('red')
  })

  it('grey: a finished non-PM job within the last 12 h; older ones drop off', () => {
    expect(tvCardColor(wo({ status: 'verifiedClosed', completed_at: hoursAgo(2) }), now)).toBe('grey')
    expect(tvCardColor(wo({ status: 'completed', completed_at: hoursAgo(TV_WINDOW_HOURS - 0.1) }), now)).toBe('grey')
    expect(tvCardColor(wo({ status: 'completed', completed_at: hoursAgo(TV_WINDOW_HOURS + 0.1) }), now)).toBeNull()
  })

  it('green: a PM finished in the window with no exceptions; with exceptions it is grey', () => {
    expect(tvCardColor(wo({ type: 'preventive', status: 'verifiedClosed', completed_at: hoursAgo(3) }), now)).toBe('green')
    expect(tvCardColor(wo({ type: 'preventive', status: 'completed', completed_at: hoursAgo(3), hasPmException: true }), now)).toBe('grey')
  })

  it('black: a PM past its due date and still open, however old', () => {
    expect(tvCardColor(wo({ type: 'preventive', status: 'assigned', due_at: hoursAgo(1) }), now)).toBe('black')
    expect(tvCardColor(wo({ type: 'preventive', status: 'assigned', due_at: hoursAgo(200) }), now)).toBe('black')
    // not yet due → no card
    expect(tvCardColor(wo({ type: 'preventive', status: 'assigned', due_at: new Date(now.getTime() + 3_600_000).toISOString() }), now)).toBeNull()
  })
})

describe('buildTvRows', () => {
  it('one row per department in the fixed order, counts, newest first, max 8 cards', () => {
    const many = Array.from({ length: 10 }, (_, i) => wo({ id: `b${i}`, created_at: hoursAgo(i + 1) }))
    const rows = buildTvRows([
      ...many,
      wo({ id: 'old-done', status: 'verifiedClosed', completed_at: hoursAgo(30), created_at: hoursAgo(31) }),
      wo({ id: 's1', department: 'stranding', status: 'completed', completed_at: hoursAgo(1) }),
    ], now)
    expect(rows.map((r) => r.department)).toEqual([...TV_DEPARTMENT_ORDER])
    const drawing = rows[0]
    expect(drawing.openCount).toBe(10)
    expect(drawing.cards).toHaveLength(8)
    expect(drawing.cards[0].wo.id).toBe('b0') // newest first
    expect(drawing.hiddenCount).toBe(2)
    expect(rows[1].cards.map((c) => c.wo.id)).toEqual(['s1'])
    expect(rows.find((r) => r.department === 'ccv')!.cards).toEqual([])
  })

  it('breakdownsToday counts breakdowns created since Cairo midnight', () => {
    // 2026-12-04 00:00 Cairo = 2026-12-03T22:00Z
    const rows = buildTvRows([
      wo({ id: 'today', created_at: '2026-12-03T22:30:00Z' }),
      wo({ id: 'yesterday', created_at: '2026-12-03T21:30:00Z' }),
    ], now)
    expect(rows[0].breakdownsToday).toBe(1)
  })
})
