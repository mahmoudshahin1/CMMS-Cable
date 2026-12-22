import { describe, expect, it } from 'vitest'
import { cellKey, monthDays, monthStart, shiftMonth, totalsOf } from '../attendance'
import type { DayKind } from '../../stores/config'

const KINDS: DayKind[] = [
  { code: 'present', ar: '', en: '', group: 'present' }, { code: 'annual', ar: '', en: '', group: 'leave' }, { code: 'absent', ar: '', en: '', group: 'absent' }, { code: 'rest', ar: '', en: '', group: 'rest' },
]
describe('company month', () => {
  it('runs from day 17 to day 16', () => {
    expect(monthStart('2026-12-22', 17)).toBe('2026-12-17')
    expect(monthStart('2026-12-17', 17)).toBe('2026-12-17')
    expect(monthStart('2026-12-16', 17)).toBe('2026-11-17')
    expect(monthStart('2027-01-05', 17)).toBe('2026-12-17')
    const days = monthDays('2026-12-17')
    expect([days[0], days.at(-1), days.length]).toEqual(['2026-12-17', '2027-01-16', 31])
    expect(monthDays('2027-02-17')).toHaveLength(28)
    expect(shiftMonth('2027-01-17', -1)).toBe('2026-12-17')
  })
  it('adds up a worker’s month', () => {
    const days = monthDays('2026-12-17')
    const cells = {
      [cellKey('a', '2026-12-17')]: { kind: 'present', overtime_hours: 2, note: '' },
      [cellKey('a', '2026-12-19')]: { kind: 'annual', overtime_hours: 0, note: '' },
      [cellKey('a', '2026-12-20')]: { kind: '', overtime_hours: 1.5, note: '' },
      [cellKey('b', '2026-12-17')]: { kind: 'absent', overtime_hours: 0, note: '' },
    }
    // 18 Dec 2026 is a Friday (day off); the 20th has overtime only; the 21st is empty.
    const t = totalsOf('a', days, cells, KINDS, [5], '2026-12-21')
    expect(t).toMatchObject({ present: 1, leave: 1, absent: 0, overtime: 3.5, missing: 2, byKind: { present: 1, annual: 1 } })
  })
})
