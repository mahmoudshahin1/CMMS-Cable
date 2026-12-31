import { describe, expect, it } from 'vitest'
import { firstPassword, holderOf, readPeople, sameName } from '../peopleImport'

const head = ['المصنع', 'القسم', 'الوظيفة', 'الوردية', 'الاسم', 'الكود', 'إيميل الدخول', 'إيميل التقرير', 'الموبايل', 'role', 'department', 'specialty']
const line = (name: string, code: string, extra: Partial<Record<'shift' | 'email' | 'contact' | 'phone' | 'role', string>> = {}) =>
  ['Power', 'السحب', 'مشرف وردية', extra.shift ?? '1', name, code, extra.email ?? '', extra.contact ?? '', extra.phone ?? '', extra.role ?? 'PRODUCTION_SUPERVISOR', 'drawing', '']

describe('people file', () => {
  it('reads the rows the file holds', () => {
    const rows = readPeople([head, line('A', '٥٧', { phone: '10 1234-5678', email: 'A@energya.local' }), ['', '', '', '', '', '', '', '', '', '', '', '']])!
    expect(rows).toHaveLength(1)
    expect(rows[0]).toMatchObject({ name: 'A', code: '0057', phone: '01012345678', email: 'a@energya.local', department: 'drawing', line: 2, problem: '' })
    // Direction marks are dropped, and an address made of a code is left to the code.
    expect(readPeople([head, line('B', '1009', { phone: '\u200f01012345678\u200e', email: '57@energya.local' })])![0]).toMatchObject({ phone: '01012345678', email: '', problem: '' })
  })
  it('points at what is wrong', () => {
    const rows = readPeople([head, line('', '1001'), line('B', '12345'), line('C', '1002', { contact: 'x' }), line('D', '1003', { phone: '12' }),
      line('E', '1004', { shift: '4' }), line('F', '1005'), line('G', '1005'), line('H', '1006', { role: '' })])!
    expect(rows.map((r) => r.problem)).toEqual(['name', 'code', 'email', 'phone', 'shift', '', 'twice', 'role'])
  })
  it('refuses another sheet', () => {
    expect(readPeople([['الاسم', 'الوظيفة'], ['x', 'y']])).toBeNull()
  })
  it('knows who has an account already, and gives 8 digits', () => {
    const rows = readPeople([head, line('A', '1001'), line('B', '1002', { email: 'boss@energya.local' }), line('C', '1003')])!
    const users = [{ email: '1001@energya.local', employee_code: '1001', full_name: 'A' }, { email: 'Boss@energya.local', employee_code: null, full_name: 'Someone' }]
    expect(rows.map((r) => holderOf(r, users)?.full_name)).toEqual(['A', 'Someone', undefined])
    const old = readPeople([head, line('D', '57')])![0]!
    expect(holderOf(old, [{ email: '57@energya.local', employee_code: '57', full_name: 'D' }])).toBeDefined()
    expect(sameName(' A  B', 'A B ')).toBe(true)
    for (let i = 0; i < 50; i++) expect(firstPassword()).toMatch(/^[1-9][0-9]{7}$/)
  })
})
