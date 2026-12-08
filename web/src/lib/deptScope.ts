const STORAGE_PREFIX = 'cmms-show-other-depts'

export function storageKeyForUser(userId: string | null | undefined): string {
  return userId ? `${STORAGE_PREFIX}:${userId}` : STORAGE_PREFIX
}

export function loadShowOtherDepts(userId: string | null | undefined): boolean {
  try {
    return globalThis.localStorage?.getItem(storageKeyForUser(userId)) === '1'
  } catch {
    return false
  }
}

export function saveShowOtherDepts(userId: string | null | undefined, value: boolean): void {
  try {
    globalThis.localStorage?.setItem(storageKeyForUser(userId), value ? '1' : '0')
  } catch {
    /* private mode: keep in-memory state */
  }
}

export type DeptScopeOptions = {
  isScoped: boolean
  userDept: string | null | undefined
  showOther: boolean
}

export function isOtherDepartment(
  itemDept: string | null | undefined,
  userDept: string | null | undefined,
): boolean {
  if (!userDept || !itemDept) return false
  return itemDept !== userDept
}

export function filterByDeptScope<T>(
  items: readonly T[],
  getDept: (item: T) => string | null | undefined,
  opts: DeptScopeOptions,
): T[] {
  if (!opts.isScoped || opts.showOther || !opts.userDept) {
    return [...items]
  }
  return items.filter((item) => getDept(item) === opts.userDept)
}

export function canActInDepartment(opts: {
  isScoped: boolean
  userDept: string | null | undefined
  targetDept: string | null | undefined
}): boolean {
  if (!opts.isScoped) return true
  if (!opts.userDept || !opts.targetDept) return false
  return opts.userDept === opts.targetDept
}
