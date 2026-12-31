// Reads the reviewed people file (deploy/factory/build_people.py writes it) so the accounts
// can be made from the admin page. The column titles are the same as COLUMNS there.
import { EMPLOYEE_LOGIN_DOMAIN, latinDigits } from './loginId'

export const PEOPLE_SHEET = 'الأشخاص'
const COLUMNS: Record<string, keyof Cells> = {
  'القسم': 'departmentName', 'الوظيفة': 'job', 'الوردية': 'shift', 'الاسم': 'name', 'الكود': 'code',
  'إيميل الدخول': 'email', 'إيميل التقرير': 'contactEmail', 'الموبايل': 'phone',
  role: 'role', department: 'department', specialty: 'specialty',
}
type Cells = { departmentName: string; job: string; shift: string; name: string; code: string; email: string; contactEmail: string; phone: string; role: string; department: string; specialty: string }
export type ImportRow = Cells & {
  /** The line in the sheet, for finding it again. */
  line: number
  problem: '' | 'name' | 'role' | 'code' | 'email' | 'phone' | 'shift' | 'twice'
}

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/
const PHONE = /^\+?[0-9]{8,15}$/

/** `table` is the sheet as rows of text, the titles first. Null when the titles are not the file's. */
export function readPeople(table: readonly (readonly unknown[])[]): ImportRow[] | null {
  const head = (table[0] ?? []).map((title) => COLUMNS[String(title ?? '').trim()])
  if (!head.includes('name') || !head.includes('role') || !head.includes('code')) return null
  const seen = new Set<string>()
  const rows: ImportRow[] = []
  table.slice(1).forEach((values, index) => {
    const row: ImportRow = { departmentName: '', job: '', shift: '', name: '', code: '', email: '', contactEmail: '', phone: '', role: '', department: '', specialty: '', line: index + 2, problem: '' }
    // Text copied from a chat often carries invisible direction marks.
    head.forEach((key, i) => { if (key) row[key] = String(values[i] ?? '').replace(/[\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, '').trim() })
    if (!row.name && !row.code && !row.role) return
    row.code = latinDigits(row.code)
    if (/^[0-9]{1,3}$/.test(row.code)) row.code = row.code.padStart(4, '0')
    row.shift = latinDigits(row.shift)
    row.email = row.email.toLowerCase()
    // An address made of a code follows the code column, which may have been changed by hand.
    const [user, domain] = row.email.split('@')
    if (domain === EMPLOYEE_LOGIN_DOMAIN && /^[0-9]+$/.test(user!)) row.email = ''
    row.contactEmail = row.contactEmail.toLowerCase()
    row.role = row.role.toUpperCase()
    row.phone = latinDigits(row.phone).replace(/[\s()-]/g, '')
    // A spreadsheet that took the number for a figure drops its first zero.
    if (/^1[0125][0-9]{8}$/.test(row.phone)) row.phone = `0${row.phone}`
    const keys = [row.code && `c:${row.code}`, row.email && `e:${row.email}`].filter(Boolean) as string[]
    row.problem = !row.name ? 'name'
      : !row.role ? 'role'
        : row.code && !/^[0-9]{4}$/.test(row.code) ? 'code'
          : (row.email && !EMAIL.test(row.email)) || (row.contactEmail && !EMAIL.test(row.contactEmail)) ? 'email'
            : row.phone && !PHONE.test(row.phone) ? 'phone'
              : row.shift && !['1', '2', '3'].includes(row.shift) ? 'shift'
                : keys.some((k) => seen.has(k)) ? 'twice' : ''
    keys.forEach((k) => seen.add(k))
    rows.push(row)
  })
  return rows
}

type Holder = { email: string; employee_code: string | null; full_name: string }

/** Who already holds this row's code or sign-in address. Old short codes count with their zeros. */
export function holderOf<T extends Holder>(row: ImportRow, users: readonly T[]): T | undefined {
  return users.find((u) => (!!row.code && u.employee_code?.trim().padStart(4, '0') === row.code) || (!!row.email && u.email.toLowerCase() === row.email))
}

export const sameName = (a: string, b: string) => a.replace(/\s+/g, ' ').trim() === b.replace(/\s+/g, ' ').trim()

/** A first password of 8 digits: easy to type on a phone, and each person gets their own. */
export function firstPassword(): string {
  // No leading 0: a spreadsheet would drop it.
  return Array.from(crypto.getRandomValues(new Uint32Array(8)), (n, i) => (i ? n % 10 : 1 + (n % 9))).join('')
}
