import { describe, expect, it } from 'vitest'
import { EMPLOYEE_LOGIN_DOMAIN, isEmployeeCode, toLoginEmail } from '../loginId'

describe('employee-code sign-in', () => {
  it('turns a bare employee code into the internal sign-in address', () => {
    expect(toLoginEmail('830')).toBe(`830@${EMPLOYEE_LOGIN_DOMAIN}`)
    expect(toLoginEmail(' 93 ')).toBe(`93@${EMPLOYEE_LOGIN_DOMAIN}`)
  })

  it('leaves real email addresses unchanged', () => {
    expect(toLoginEmail('someone@example.com')).toBe('someone@example.com')
    expect(toLoginEmail(' someone@example.com ')).toBe('someone@example.com')
  })

  it('only treats digits as a code', () => {
    expect(isEmployeeCode('9388')).toBe(true)
    expect(isEmployeeCode('A830')).toBe(false)
    expect(isEmployeeCode('')).toBe(false)
  })
})
