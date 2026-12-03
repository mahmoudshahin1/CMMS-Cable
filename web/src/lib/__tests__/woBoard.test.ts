import { describe, expect, it } from 'vitest'
import { allowedTargets, BOARD_COLUMNS, boardDropAction, calendarMonthGrid, cairoDateKey } from '../woBoard'

const sup = { canAssign: true, isSupervisor: true, isAssignee: false }
const supAssignee = { canAssign: true, isSupervisor: true, isAssignee: true }
const viewer = { canAssign: false, isSupervisor: false, isAssignee: false }

describe('boardDropAction', () => {
  it('open → assigned opens the assign flow for assigners', () => {
    expect(boardDropAction('open', 'assigned', sup)).toBe('assign')
    expect(boardDropAction('open', 'assigned', viewer)).toBeNull()
  })
  it('re-assigning an assigned WO by dropping on assigned is allowed', () => {
    expect(boardDropAction('assigned', 'assigned', sup)).toBeNull() // same column = no-op
  })
  it('completed/verified → verifiedClosed closes only for a non-assignee supervisor', () => {
    expect(boardDropAction('completed', 'verifiedClosed', sup)).toBe('close')
    expect(boardDropAction('verified', 'verifiedClosed', sup)).toBe('close')
    expect(boardDropAction('completed', 'verifiedClosed', supAssignee)).toBeNull()
    expect(boardDropAction('completed', 'verifiedClosed', viewer)).toBeNull()
  })
  it('completed/verified → inProgress rejects for a non-assignee supervisor', () => {
    expect(boardDropAction('completed', 'inProgress', sup)).toBe('reject')
    expect(boardDropAction('verified', 'inProgress', sup)).toBe('reject')
    expect(boardDropAction('verified', 'inProgress', supAssignee)).toBeNull()
  })
  it('every other move is not allowed from the board', () => {
    expect(boardDropAction('open', 'inProgress', sup)).toBeNull()
    expect(boardDropAction('assigned', 'completed', sup)).toBeNull()
    expect(boardDropAction('inProgress', 'completed', sup)).toBeNull()
    expect(boardDropAction('verifiedClosed', 'open', sup)).toBeNull()
    expect(boardDropAction('open', 'open', sup)).toBeNull()
  })
  it('allowedTargets lists exactly the columns boardDropAction accepts', () => {
    expect(allowedTargets('open', sup)).toEqual(['assigned'])
    expect(allowedTargets('completed', sup)).toEqual(['inProgress', 'verifiedClosed'])
    expect(allowedTargets('completed', supAssignee)).toEqual([])
    expect(allowedTargets('inProgress', sup)).toEqual([])
    for (const from of BOARD_COLUMNS) {
      for (const to of allowedTargets(from, sup)) expect(boardDropAction(from, to, sup)).not.toBeNull()
    }
  })
})

describe('calendarMonthGrid', () => {
  it('builds 6 Saturday-first weeks and places WOs on their Cairo due date', () => {
    const wos = [
      { id: 'a', due_at: '2026-12-05T10:00:00Z' },
      { id: 'late-night', due_at: '2026-12-05T22:30:00Z' }, // 00:30 on Dec 6 in Cairo (UTC+2)
      { id: 'none', due_at: null },
    ]
    const grid = calendarMonthGrid(2026, 12, wos)
    expect(grid).toHaveLength(42)
    // 1 Dec 2026 is a Tuesday → Saturday-first grid starts on Sat 28 Nov.
    expect(grid[0].date).toBe('2026-11-28')
    expect(grid[0].inMonth).toBe(false)
    expect(grid[3].date).toBe('2026-12-01')
    const dec5 = grid.find((c) => c.date === '2026-12-05')!
    expect(dec5.items.map((w) => w.id)).toEqual(['a'])
    const dec6 = grid.find((c) => c.date === '2026-12-06')!
    expect(dec6.items.map((w) => w.id)).toEqual(['late-night'])
    expect(grid.flatMap((c) => c.items).some((w) => w.id === 'none')).toBe(false)
  })

  it('a month that starts on Saturday has no leading days', () => {
    // 1 August 2026 is a Saturday.
    const grid = calendarMonthGrid(2026, 8, [])
    expect(grid[0].date).toBe('2026-08-01')
    expect(grid[0].inMonth).toBe(true)
  })

  it('cairoDateKey converts an instant to the Cairo calendar day', () => {
    expect(cairoDateKey(new Date('2026-12-05T21:59:00Z'))).toBe('2026-12-05')
    expect(cairoDateKey(new Date('2026-12-05T22:01:00Z'))).toBe('2026-12-06')
  })
})

describe('isOverdue', () => {
  const now = new Date('2026-12-04T10:00:00Z')
  it('open WO past its due date is overdue; closed or future ones are not', async () => {
    const { isOverdue } = await import('../woBoard')
    expect(isOverdue({ due_at: '2026-12-04T09:59:00Z', status: 'assigned' }, now)).toBe(true)
    expect(isOverdue({ due_at: '2026-12-04T10:00:00Z', status: 'assigned' }, now)).toBe(false)
    expect(isOverdue({ due_at: '2026-12-01T00:00:00Z', status: 'verifiedClosed' }, now)).toBe(false)
    expect(isOverdue({ due_at: null, status: 'open' }, now)).toBe(false)
  })
})
