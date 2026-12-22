import { computed, ref, watch } from 'vue'
import { defineStore } from 'pinia'
import { useAuthStore } from './auth'
import { useFactoryStore } from './factory'
import { isProductionScoped } from '../lib/roles'
import {
  canActInDepartment,
  filterByDeptScope,
  isOtherDepartment,
  loadShowOtherDepts,
  saveShowOtherDepts,
} from '../lib/deptScope'

export const useDeptScopeStore = defineStore('deptScope', () => {
  const auth = useAuthStore()
  const factory = useFactoryStore()
  // Acting (create/close/…) is restricted to own departments for production roles only.
  const isActionScoped = computed(() => isProductionScoped(auth.role))
  // Viewing is also narrowed for maintenance engineers that were given departments;
  // they can still act on any department's work orders.
  const isScoped = computed(
    () => isActionScoped.value || (auth.role.toUpperCase() === 'MAINTENANCE_ENGINEER' && auth.allDepartments.length > 0),
  )
  const userDept = computed(() => auth.department)
  const userDepts = computed(() => auth.allDepartments)
  const showOther = ref(loadShowOtherDepts(auth.user?.id))

  watch(
    () => auth.user?.id,
    (id) => {
      showOther.value = loadShowOtherDepts(id)
    },
  )

  function setShowOther(next: boolean) {
    showOther.value = next
    saveShowOtherDepts(auth.user?.id, next)
  }

  function toggleShowOther() {
    setShowOther(!showOther.value)
  }

  function filterItems<T>(
    items: readonly T[],
    getDept: (item: T) => string | null | undefined,
  ): T[] {
    // Factory switcher first (only narrows for users who can see several factories).
    const inFactory = factory.selected === 'all' ? items : items.filter((item) => factory.matchesDept(getDept(item)))
    return filterByDeptScope(inFactory, getDept, {
      isScoped: isScoped.value,
      userDept: userDept.value,
      userDepts: userDepts.value,
      showOther: showOther.value,
    })
  }

  function isOtherDept(itemDept: string | null | undefined): boolean {
    if (!isScoped.value) return false
    return isOtherDepartment(itemDept, userDept.value, userDepts.value)
  }

  function canActOnDept(targetDept: string | null | undefined): boolean {
    return canActInDepartment({
      isScoped: isActionScoped.value,
      userDept: userDept.value,
      userDepts: userDepts.value,
      targetDept,
    })
  }

  function isCoverDept(targetDept: string | null | undefined): boolean {
    return auth.isCoverDept(targetDept)
  }

  return {
    isScoped,
    userDept,
    userDepts,
    showOther,
    setShowOther,
    toggleShowOther,
    filterItems,
    isOtherDept,
    canActOnDept,
    isCoverDept,
  }
})
