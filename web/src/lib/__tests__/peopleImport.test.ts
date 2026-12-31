import { describe, expect, it } from 'vitest'
import { alreadyThere, firstPassword, readPeople } from '../peopleImport'

const head = ['المصنع', 'القسم', 'الوظيفة', 'الوردية', 'الاسم', 'الكود', 'إيميل الدخول', 'إيميل التقرير', 'الموبايل', 'role', 'department', 'specialty']
const line = (name: string, code: string, extra: Partial<Record<'shift' | 'email' | 'contact' | 'phone' | 'role', string>> = {}) =>
  ['Power', 'السحب', 'مشرف وردية', extra.shift ?? '1', name, code, extra.email ?? '', extra.contact ?? '', extra.phone ?? '', extra.role ?? 'PRODUCTION_SUPERVISOR', 'drawing', '']

describe('people file', () => {
  it('reads the rows the file holds', () => {
    const rows = readPeople([head, line('A', '٥٧', { phone: '10 1234-5678', email: 'A@energya.local' }), ['', '', '', '', '', '', '', '', '', '', '', '']])!
    expect(rows).toHaveLength(1)
    expect(rows[0]).toMatchObject({ name: 'A', code: '0057', phone: '01012345678', email: 'a@energya.local', department: 'drawing', line: 2, problem: '' })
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
    const users = [{ email: '1001@energya.local', employee_code: '1001' }, { email: 'Boss@energya.local', employee_code: null }]
    expect(rows.map((r) => alreadyThere(r, users))).toEqual([true, true, false])
    expect(firstPassword()).toMatch(/^[0-9]{8}$/)
  })
})
