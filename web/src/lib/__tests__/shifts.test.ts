import { describe, expect, it } from 'vitest'
import { SHIFT_DEFAULTS } from '../../stores/config'
import { friendlyError } from '../adminUi'
import { lastDayOf, minutesText, shiftAndDay, shiftHours, shiftNow, timesInShift } from '../shifts'

const times = SHIFT_DEFAULTS
// Cairo is two hours ahead in winter.
const cairo = (text: string) => new Date(`${text}:00+02:00`)

describe('which shift', () => {
  it('follows the hours the admin set, and after midnight it is still the night shift', () => {
    expect(shiftNow(times, cairo('2027-01-02T07:29'))).toBe('shift3')
    expect(shiftNow(times, cairo('2027-01-02T07:30'))).toBe('shift1')
    expect(shiftNow(times, cairo('2027-01-02T14:00'))).toBe('shift1')
    expect(shiftNow(times, cairo('2027-01-02T22:59'))).toBe('shift2')
    expect(shiftNow(times, cairo('2027-01-02T23:00'))).toBe('shift3')
    expect(shiftNow(times, cairo('2027-01-02T02:00'))).toBe('shift3')
    expect(shiftNow({ ...times, shift3: '00:30' }, cairo('2027-01-02T00:10'))).toBe('shift2')
  })
  it('belongs to the day it began', () => {
    expect(lastDayOf('shift3', times, cairo('2027-01-02T02:00'))).toBe('2027-01-01')
    expect(lastDayOf('shift1', times, cairo('2027-01-02T10:00'))).toBe('2027-01-02')
    // Not begun yet today: yesterday's.
    expect(lastDayOf('shift2', times, cairo('2027-01-01T10:00'))).toBe('2026-12-31')
  })
  it('reads as a name, its hours and its day', () => {
    expect(shiftHours('shift3', times)).toBe('23:00 - 07:30')
    expect(shiftAndDay('shift1', '2027-01-02', 'en')).toBe('Morning shift · 2 Jan')
  })
})

describe('exact times inside a shift', () => {
  it('puts the hours after midnight on the next day', () => {
    const t = timesInShift('2027-01-01', 'shift3', '23:45', '01:15', times)!
    expect([t.from, t.to]).toEqual([cairo('2027-01-01T23:45'), cairo('2027-01-02T01:15')])
    expect(timesInShift('2027-01-01', 'shift3', '02:00', '03:00', times)!.from).toEqual(cairo('2027-01-02T02:00'))
  })
  it('knows summer time', () => {
    expect(timesInShift('2026-07-01', 'shift1', '08:00', '09:00', times)!.from.toISOString()).toBe('2026-07-01T05:00:00.000Z')
  })
  it('refuses times out of order or past the end of the shift', () => {
    for (const [from, to] of [['08:00', '08:00'], ['14:00', '13:30'], ['15:00', '15:31']]) expect(timesInShift('2027-01-01', 'shift1', from!, to!, times)).toBeNull()
    expect(timesInShift('2027-01-01', 'shift1', '07:30', '15:30', times)).not.toBeNull()
    expect(timesInShift('', 'shift1', '08:00', '09:00', times)).toBeNull()
  })
  it('refuses a time of another shift', () => {
    expect(timesInShift('2027-01-01', 'shift1', '15:30', '16:00', times)).toBeNull()
    expect(timesInShift('2027-01-01', 'shift1', '07:29', '08:00', times)).toBeNull()
  })
})

describe('words', () => {
  it('writes a length the way people say it', () => {
    expect(minutesText(119.8, 'en')).toBe('2 h')
    expect([15, 60, 90, 0].map((m) => minutesText(m, 'en'))).toEqual(['15 min', '1 h', '1 h 30 min', '0 min'])
  })
  it('says what is left of a full shift', () => {
    expect(friendlyError(new Error('VALIDATION: shift_full 90'), false)).toContain('1 h 30 min')
    expect(friendlyError(new Error('VALIDATION: shift_full 0'), false)).toBe('No time is left in this shift. If the stop was in the shift before, choose that one')
  })
})
