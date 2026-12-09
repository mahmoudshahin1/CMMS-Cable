import { computed, ref, watch } from 'vue'
import { defineStore } from 'pinia'
import { useAuthStore } from './auth'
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
  const isScoped = computed(() => isProductionScoped(auth.role))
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
    return filterByDeptScope(items, getDept, {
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
      isScoped: isScoped.value,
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
