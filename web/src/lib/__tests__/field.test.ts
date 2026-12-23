import { describe, expect, it } from 'vitest'
import { HOLDS, holdLabel, loadText, partialLabel, shiftAfter, shiftBefore } from '../field'

describe('field facts', () => {
  it('goes from one shift to the next and back over midnight and the end of a month', () => {
    expect(shiftBefore('2026-12-01', 'shift1')).toEqual({ day: '2026-11-30', shift: 'shift3' })
    expect(shiftAfter('2026-11-30', 'shift3')).toEqual({ day: '2026-12-01', shift: 'shift1' })
    for (const s of ['shift1', 'shift2', 'shift3']) expect(shiftBefore(...(Object.values(shiftAfter('2026-12-10', s)) as [string, string]))).toEqual({ day: '2026-12-10', shift: s })
  })
  it('says which waiting is not maintenance, and every reason has both names', () => {
    expect(HOLDS.filter((h) => h.outside).map((h) => h.code)).toEqual(['spare_part', 'purchase', 'making', 'material'])
    expect(HOLDS.every((h) => h.ar && h.en)).toBe(true)
    expect(holdLabel('nothing', 'ar')).toBe('')
  })
  it('says who is free and who is busy on what', () => {
    expect(loadText({ orders: 0, working_on: '' }, 'ar')).toBe('فاضي')
    expect(loadText({ orders: 2, working_on: '' }, 'ar')).toBe('عليه بلاغين')
    expect(loadText({ orders: 2, working_on: 'DR01-016' }, 'ar')).toBe('مشغول على DR01-016')
    expect(partialLabel(50, 'ar')).toBe('شغالة جزئي \u200e50%')
  })
})
