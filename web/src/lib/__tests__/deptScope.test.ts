import { beforeEach, describe, expect, it } from 'vitest'
import {
  canActInDepartment,
  filterByDeptScope,
  isOtherDepartment,
  loadShowOtherDepts,
  saveShowOtherDepts,
  storageKeyForUser,
} from '../deptScope'

describe('deptScope', () => {
  beforeEach(() => {
    const store = new Map<string, string>()
    Object.defineProperty(globalThis, 'localStorage', {
      configurable: true,
      value: {
        getItem: (k: string) => store.get(k) ?? null,
        setItem: (k: string, v: string) => { store.set(k, v) },
        removeItem: (k: string) => { store.delete(k) },
        clear: () => { store.clear() },
      },
    })
  })

  it('defaults showOther to false and persists per user id', () => {
    expect(loadShowOtherDepts('u1')).toBe(false)
    saveShowOtherDepts('u1', true)
    expect(loadShowOtherDepts('u1')).toBe(true)
    expect(loadShowOtherDepts('u2')).toBe(false)
    expect(storageKeyForUser('u1')).toBe('cmms-show-other-depts:u1')
  })

  it('filters to user department when scoped and showOther is false', () => {
    const rows = [
      { id: '1', dept: 'drawing' },
      { id: '2', dept: 'ccv' },
      { id: '3', dept: 'drawing' },
    ]
    const out = filterByDeptScope(rows, (r) => r.dept, {
      isScoped: true,
      userDept: 'drawing',
      showOther: false,
    })
    expect(out.map((r) => r.id)).toEqual(['1', '3'])
  })

  it('returns all rows when showOther is true or user is not scoped', () => {
    const rows = [
      { id: '1', dept: 'drawing' },
      { id: '2', dept: 'ccv' },
    ]
    expect(
      filterByDeptScope(rows, (r) => r.dept, {
        isScoped: true,
        userDept: 'drawing',
        showOther: true,
      }).map((r) => r.id),
    ).toEqual(['1', '2'])

    expect(
      filterByDeptScope(rows, (r) => r.dept, {
        isScoped: false,
        userDept: 'drawing',
        showOther: false,
      }).map((r) => r.id),
    ).toEqual(['1', '2'])
  })

  it('blocks actions on other departments for scoped users even when toggle is on', () => {
    expect(isOtherDepartment('ccv', 'drawing')).toBe(true)
    expect(isOtherDepartment('drawing', 'drawing')).toBe(false)
    expect(canActInDepartment({ isScoped: true, userDept: 'drawing', targetDept: 'drawing' })).toBe(true)
    expect(canActInDepartment({ isScoped: true, userDept: 'drawing', targetDept: 'ccv' })).toBe(false)
    expect(canActInDepartment({ isScoped: false, userDept: 'drawing', targetDept: 'ccv' })).toBe(true)
  })
})
