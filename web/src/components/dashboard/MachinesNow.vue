<script setup lang="ts">
import { computed } from 'vue'
import { RouterLink } from 'vue-router'
import { countMachineGroups, stopsByDepartment, type MachineGroup } from '../../lib/dashboard'
import { departmentLabel } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'

// The plant in one card: how many machines run or stand, then where. Everything opens the plant floor already filtered.
const props = defineProps<{ machines: readonly { status: string; department: string }[] }>()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)

const counts = computed(() => countMachineGroups(props.machines))
const groups = computed(() => ([
  { key: 'down', label: tx('واقفة', 'Stopped'), dot: 'bg-red-500' },
  { key: 'repair', label: tx('بتتصلح', 'Under repair'), dot: 'bg-amber-500' },
  { key: 'idle', label: tx('مش شغالة', 'Idle'), dot: 'bg-slate-400' },
  { key: 'running', label: tx('شغالة', 'Running'), dot: 'bg-emerald-500' },
] satisfies { key: MachineGroup; label: string; dot: string }[])
  .map((g) => ({ ...g, count: counts.value[g.key] }))
  .filter((g) => g.key !== 'idle' || g.count > 0))
const departments = computed(() => stopsByDepartment(props.machines))
const stopped = computed(() => departments.value.filter((d) => d.stopped > 0))
const quiet = computed(() => departments.value.length - stopped.value.length)
</script>

<template>
  <article class="surface-card min-w-0 overflow-hidden">
    <header class="flex items-center justify-between gap-3 px-4 py-3.5 sm:px-5">
      <h2 class="font-extrabold text-brand-navy">{{ tx('الماكينات دلوقتي', 'Machines now') }}</h2>
      <RouterLink to="/plant-floor" class="text-sm font-bold text-brand hover:underline">{{ tx(`كل الـ ${machines.length} ماكينة`, `All ${machines.length}`) }}</RouterLink>
    </header>
    <div class="flex h-2.5 gap-0.5 px-4 sm:px-5" aria-hidden="true">
      <template v-for="g in groups" :key="g.key"><i v-if="g.count" class="block h-full rounded-sm" :class="g.dot" :style="{ flexGrow: g.count }" /></template>
    </div>
    <div class="grid auto-cols-fr grid-flow-col gap-1 p-3 sm:px-4">
      <RouterLink v-for="g in groups" :key="g.key" :to="{ path: '/plant-floor', query: { status: g.key } }" class="rounded-lg px-1 py-2 text-center transition-colors hover:bg-brand-50" :data-testid="`machines-${g.key}`">
        <b class="block text-2xl font-extrabold tabular-nums text-brand-navy">{{ g.count }}</b>
        <span class="inline-flex items-center gap-1.5 text-xs font-semibold text-slate-600"><i class="h-2 w-2 rounded-full" :class="g.dot" />{{ g.label }}</span>
      </RouterLink>
    </div>

    <template v-if="departments.length > 1 && stopped.length">
      <h3 class="border-t border-slate-100 px-4 pb-1 pt-3 text-xs font-bold text-slate-500 sm:px-5">{{ tx('واقفة فين؟', 'Where they stand') }}</h3>
      <ul class="pb-2">
        <li v-for="d in stopped" :key="d.code">
          <RouterLink :to="{ path: '/plant-floor', query: { dept: d.code } }" class="dept" :data-testid="`dept-${d.code}`">
            <span class="truncate text-sm font-semibold text-slate-700">{{ departmentLabel(d.code, locale.locale) }}</span>
            <span class="h-1.5 overflow-hidden rounded-full bg-slate-100"><i class="block h-full rounded-full bg-red-500" :style="{ width: `${(d.stopped / d.total) * 100}%` }" /></span>
            <span class="text-end text-xs tabular-nums text-slate-500"><b class="text-sm text-brand-navy">{{ d.stopped }}</b> {{ tx('من', 'of') }} {{ d.total }}</span>
          </RouterLink>
        </li>
      </ul>
      <p v-if="quiet" class="px-4 pb-3 text-xs text-slate-500 sm:px-5">{{ tx(`${quiet} أقسام كل ماكيناتها شغالة`, `${quiet} departments with nothing stopped`) }}</p>
    </template>
  </article>
</template>

<style scoped>
.dept { display: grid; grid-template-columns: minmax(0, 1fr) 4.5rem 4rem; align-items: center; gap: .75rem; padding: .45rem 1rem; transition: background-color .15s ease; }
.dept:hover, .dept:focus-visible { background: #f5f8fd; }
@media (min-width: 640px) { .dept { padding-inline: 1.25rem; } }
</style>
