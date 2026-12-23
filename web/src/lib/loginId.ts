// Staff without a mailbox (e.g. Telecom supervisors) sign in with their employee code.
// Their Supabase account uses a fixed internal address: <code>@energya.local.
// Must match deploy/telecom/provision-telecom-users.ps1 and the mobile app.
export const EMPLOYEE_LOGIN_DOMAIN = 'energya.local'

/** Arabic and Persian digits as the English ones the codes are kept in. */
export const latinDigits = (value: string): string => value.replace(/[\u0660-\u0669\u06f0-\u06f9]/g, (d) => String(d.charCodeAt(0) & 0xf))

/** What the code box keeps of what was typed: digits, four at most. */
export const codeDigits = (value: string): string => latinDigits(value).replace(/\D/g, '').slice(0, 4)

export function isEmployeeCode(value: string): boolean {
  return /^\d{1,10}$/.test(latinDigits(value).trim())
}

export function toLoginEmail(value: string): string {
  const id = latinDigits(value).trim()
  return isEmployeeCode(id) ? `${id}@${EMPLOYEE_LOGIN_DOMAIN}` : id
}
