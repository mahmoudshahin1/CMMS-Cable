// Staff without a mailbox (e.g. Telecom supervisors) sign in with their employee code.
// Their Supabase account uses a fixed internal address: <code>@energya.local.
// Must match deploy/telecom/provision-telecom-users.ps1 and the mobile app.
export const EMPLOYEE_LOGIN_DOMAIN = 'energya.local'

export function isEmployeeCode(value: string): boolean {
  return /^\d{1,10}$/.test(value.trim())
}

export function toLoginEmail(value: string): string {
  const id = value.trim()
  return isEmployeeCode(id) ? `${id}@${EMPLOYEE_LOGIN_DOMAIN}` : id
}
