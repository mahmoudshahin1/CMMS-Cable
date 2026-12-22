import { describe, expect, it } from 'vitest'
import { lasts, level, readNumber, readSheet, sheetRows, suggestedReorder, toOrder } from '../stock'

describe('store room', () => {
  it('finds the columns of a file by name, in either language, wherever the names start', () => {
    const sheet = readSheet([['تقرير المخزن 2026'], [], ['كود الصنف', 'اسم الصنف', 'الرصيد', 'الحد الأدنى', 'الرف', 'عمود تاني'], ['B-1', 'سير', '١٬٢٥٠', 4, 'A1', 'x'], ['', '', '', '', '', ''], ['B-2', 'رولمان', '12,5', '', '', '']])
    expect(sheet.map).toEqual({ code: 0, name: 1, quantity: 2, reorder: 3, location: 4 })
    expect(sheetRows(sheet, sheet.map)).toEqual([
      { row: 4, data: { code: 'B-1', name: 'سير', quantity: '1250', reorder: '4', location: 'A1' } },
      { row: 6, data: { code: 'B-2', name: 'رولمان', quantity: '12.5' } },
    ])
    expect(readSheet([['Material', 'Material Description', 'Unrestricted', 'Storage Bin']]).map).toEqual({ code: 0, name: 1, quantity: 2, location: 3 })
  })
  it('leaves what is not a number for the check to name', () => {
    expect(readNumber('1,200.50')).toBe('1200.50')
    expect(readNumber('عشرة')).toBe('عشرة')
    expect(readNumber(3)).toBe('3')
  })
  it('says what to buy and what the lowest level should be', () => {
    const p = { on_hand: 2, reorder: 4, max: 20, per_month: 6, lead_days: 30 }
    expect(toOrder(p)).toBe(18)
    expect(toOrder({ ...p, max: null })).toBe(13)
    expect(suggestedReorder(p)).toBe(9)
    expect(suggestedReorder({ per_month: 0, lead_days: 30 })).toBe(0)
  })
  it('names the level and how long it lasts', () => {
    expect(level({ on_hand: 0, low_since: null })).toBe('out')
    expect(level({ on_hand: 3, low_since: '2026-01-01' })).toBe('low')
    expect(level({ on_hand: 3, low_since: null })).toBe('ok')
    expect(lasts(12, true)).toBe('12 يوم')
    expect(lasts(null, true)).toBe('—')
  })
})
