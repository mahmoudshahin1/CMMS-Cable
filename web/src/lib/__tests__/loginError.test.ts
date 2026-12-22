import { describe, expect, it } from 'vitest'
import { loginErrorText, readLock } from '../loginError'

describe('login errors', () => {
  it('reads the lock the server answered with', () => {
    expect(readLock('LOGIN_LOCKED:15:5 الحساب اتقفل')).toEqual({ minutes: 15, tries: 5 })
    expect(readLock('Invalid login credentials')).toBeNull()
  })
  it('says it in words people know, in their language', () => {
    expect(loginErrorText(new Error('LOGIN_LOCKED:7:5 ...'), true)).toContain('7')
    expect(loginErrorText(new Error('Invalid login credentials'), true)).toContain('كلمة السر غلط')
    expect(loginErrorText(new Error('User is banned'), false)).toContain('switched off')
    expect(loginErrorText(new Error('Failed to fetch'), false)).toContain('No connection')
    expect(loginErrorText(new Error('something else'), true)).toBe('something else')
  })
})
