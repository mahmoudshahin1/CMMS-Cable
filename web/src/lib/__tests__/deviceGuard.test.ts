import { describe, expect, it } from 'vitest'
import { minutesLeft, TRIES, wrongPassword } from '../deviceGuard'
import { loginErrorText } from '../loginError'

describe('device guard', () => {
  it('makes this browser wait after ten wrong passwords, then opens again', () => {
    const at = 1_800_000_000_000
    for (let i = 0; i < TRIES - 1; i++) wrongPassword(at)
    expect(minutesLeft(at)).toBe(0)
    wrongPassword(at)
    expect(minutesLeft(at)).toBe(10)
    expect(minutesLeft(at + 9.5 * 60_000)).toBe(1)
    expect(minutesLeft(at + 10 * 60_000)).toBe(0)
  })
  it('says so in words', () => {
    expect(loginErrorText(new Error('DEVICE_WAIT:4'), true)).toContain('على الجهاز ده')
    expect(loginErrorText(new Error('DEVICE_WAIT:4'), false)).toContain('4 min')
  })
})
