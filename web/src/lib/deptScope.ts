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
  userDepts?: readonly string[]
  showOther: boolean
}

function resolveOwnedDepts(userDept: string | null | undefined, userDepts?: readonly string[]): string[] {
  const list = userDepts && userDepts.length ? [...userDepts] : []
  if (userDept && !list.includes(userDept)) list.unshift(userDept)
  return list
}

export function isOtherDepartment(
  itemDept: string | null | undefined,
  userDept: string | null | undefined,
  userDepts?: readonly string[],
): boolean {
  if (!itemDept) return false
  const owned = resolveOwnedDepts(userDept, userDepts)
  if (!owned.length) return false
  return !owned.includes(itemDept)
}

export function filterByDeptScope<T>(
  items: readonly T[],
  getDept: (item: T) => string | null | undefined,
  opts: DeptScopeOptions,
): T[] {
  const owned = resolveOwnedDepts(opts.userDept, opts.userDepts)
  if (!opts.isScoped || opts.showOther || !owned.length) {
    return [...items]
  }
  return items.filter((item) => {
    const d = getDept(item)
    return Boolean(d && owned.includes(d))
  })
}

export function canActInDepartment(opts: {
  isScoped: boolean
  userDept: string | null | undefined
  userDepts?: readonly string[]
  targetDept: string | null | undefined
}): boolean {
  if (!opts.isScoped) return true
  const owned = resolveOwnedDepts(opts.userDept, opts.userDepts)
  if (!owned.length || !opts.targetDept) return false
  return owned.includes(opts.targetDept)
}
