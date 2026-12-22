import { describe, expect, it } from 'vitest'
import type { Plan, ScheduleLine } from '../../api/pm'
import { addEvery, bucketOf, dueText, everyText, marksOf, missingParts, onTime, readChecks } from '../pmPlans'

const line = (due: string, run_hours: number | null = null) => ({ due, run_hours }) as ScheduleLine

describe('preventive plans', () => {
  it('says how often in words', () => {
    expect(everyText({ every_count: 1, every_unit: 'week', run_hours: null }, true)).toBe('كل أسبوع')
    expect(everyText({ every_count: 2, every_unit: 'month', run_hours: 500 }, true)).toBe('كل شهرين أو كل 500 ساعة تشغيل')
    expect(everyText({ every_count: 3, every_unit: 'day', run_hours: null }, true)).toBe('كل 3 أيام')
    expect(everyText({ every_count: 15, every_unit: 'day', run_hours: null }, false)).toBe('every 15 days')
  })
  it('sorts dates into late, this week, this month and later', () => {
    const today = '2026-12-23'
    expect(bucketOf(line('2026-12-20'), undefined, today)).toBe('late')
    expect(bucketOf(line('2026-12-30'), undefined, today)).toBe('week')
    expect(bucketOf(line('2027-01-20'), undefined, today)).toBe('month')
    expect(bucketOf(line('2036-01-20'), undefined, today)).toBe('later')
    expect(bucketOf(line('2036-01-20', 460), { run_hours: 500 } as Plan, today)).toBe('week')
    expect(dueText('2026-12-20', today, true)).toBe('متأخر 3 يوم')
    expect(dueText('2026-12-24', today, true)).toBe('بكرة')
  })
  it('turns pasted lines into checks', () => {
    expect(readChecks('1. حالة السيور\n- حرارة الموتور 20-80 C\n\nضغط الزيت: 2 إلى 6 bar')).toEqual([
      { label: 'حالة السيور', type: 'pass_fail', unit: null, min: null, max: null, required: true },
      { label: 'حرارة الموتور', type: 'numeric', unit: 'C', min: 20, max: 80, required: true },
      { label: 'ضغط الزيت', type: 'numeric', unit: 'bar', min: 2, max: 6, required: true },
    ])
  })
  it('knows what the shelf is short of and how much is done on time', () => {
    expect(missingParts({ parts: [{ on_hand: 1, quantity: 2 }, { on_hand: 5, quantity: 2 }] } as Plan)).toHaveLength(1)
    expect(onTime({ due: 8, done: 7, on_time: 6 })).toBe(75)
    expect(onTime({ due: 0, done: 0, on_time: 0 })).toBeNull()
  })
  it('steps months without skipping the short ones', () => {
    expect(addEvery('2027-01-31', 1, 'month')).toBe('2027-02-28')
    expect(addEvery('2027-01-31', 2, 'month')).toBe('2027-03-31')
    expect(addEvery('2026-12-15', -1, 'month')).toBe('2026-11-15')
    expect(addEvery('2026-12-23', 2, 'week')).toBe('2027-01-06')
  })
  it('draws the last time, the next date and what follows', () => {
    const plan = { every_count: 1, every_unit: 'week', from_completion: false } as Plan
    const l = { due: '2026-12-28', done_at: '2026-12-21T09:00:00Z', order: null } as ScheduleLine
    expect(marksOf(l, plan, '2026-12-23', '2026-12-19', '2027-01-08')).toEqual([{ day: '2026-12-21', kind: 'done' }, { day: '2026-12-28', kind: 'due' }, { day: '2027-01-04', kind: 'expected' }])
    // Late and counted from the day it is done: the next one follows today, not the missed date.
    expect(marksOf({ ...l, done_at: null, due: '2026-12-20' }, { ...plan, from_completion: true }, '2026-12-23', '2026-12-19', '2027-01-02')).toEqual([{ day: '2026-12-20', kind: 'late' }, { day: '2026-12-30', kind: 'expected' }])
    expect(marksOf(l, { ...plan, every_count: null }, '2026-12-23', '2026-12-22', '2027-01-08')).toEqual([])
  })
})
