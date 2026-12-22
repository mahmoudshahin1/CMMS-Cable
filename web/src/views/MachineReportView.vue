<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { useLocaleStore } from '../stores/locale'
import { useDeptScopeStore } from '../stores/deptScope'
import { currentMonthKey, fetchMachineMonthReport, fmtHours, type MachineMonthRow } from '../lib/machineReports'
import { departmentLabel } from '../lib/workOrders'

const locale = useLocaleStore()
const deptScope = useDeptScopeStore()
const ar = computed(() => locale.locale === 'ar')
const tx = (a: string, e: string) => (ar.value ? a : e)

const month = ref(currentMonthKey())
const dept = ref('')
const rows = ref<MachineMonthRow[]>([])
const loading = ref(true)
const error = ref('')

const scoped = computed(() => deptScope.filterItems(rows.value, (r) => r.department))
const departments = computed(() => Array.from(new Set(scoped.value.map((r) => r.department))))
const visible = computed(() => scoped.value.filter((r) => !dept.value || r.department === dept.value))
const label = (code: string) => departmentLabel(code, locale.locale)

const summary = computed(() => departments.value
  .filter((d) => !dept.value || d === dept.value)
  .map((d) => {
    const list = scoped.value.filter((r) => r.department === d)
    const sum = (f: (r: MachineMonthRow) => number) => list.reduce((a, r) => a + f(r), 0)
    return { dept: d, machines: list.length, running: sum((r) => r.running_hours), down: sum((r) => r.downtime_hours), internal: sum((r) => r.internal_stop_hours), breakdowns: sum((r) => r.breakdown_count) }
  }))

async function load() {
  loading.value = true; error.value = ''
  try { rows.value = await fetchMachineMonthReport(month.value) } catch (e) { error.value = e instanceof Error ? e.message : String(e) } finally { loading.value = false }
}
const pct = (r: MachineMonthRow) => (r.calendar_hours > 0 ? Math.round((r.running_hours / r.calendar_hours) * 100) : 0)
onMounted(load)
watch(month, load)
</script>

<template>
  <section class="space-y-5">
    <header class="flex flex-wrap items-end justify-between gap-3">
      <div>
        <h1 class="text-2xl font-extrabold text-brand-navy">{{ tx('تقرير الماكينات', 'Machine report') }}</h1>
        <p class="mt-1 text-sm text-slate-500">{{ tx('كل ماكينة اشتغلت قد إيه في الشهر، والأعطال والتوقفات الداخلية.', 'How long each machine ran this month, with breakdowns and internal stops.') }}</p>
      </div>
      <div class="flex flex-wrap gap-2">
        <input v-model="month" type="month" class="form-control !w-auto" :aria-label="tx('الشهر', 'Month')" />
        <select v-model="dept" class="form-control !w-auto" :aria-label="tx('القسم', 'Department')">
          <option value="">{{ tx('كل الأقسام', 'All departments') }}</option>
          <option v-for="d in departments" :key="d" :value="d">{{ label(d) }}</option>
        </select>
      </div>
    </header>

    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <p v-else-if="loading" class="text-sm text-slate-500">{{ tx('جارٍ التحميل…', 'Loading…') }}</p>

    <template v-else>
      <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
        <article v-for="s in summary" :key="s.dept" class="surface-card p-4" :data-testid="`dept-summary-${s.dept}`">
          <h2 class="font-extrabold text-brand-navy">{{ label(s.dept) }} <small class="font-normal text-slate-400">· {{ s.machines }} {{ tx('ماكينة', 'machines') }}</small></h2>
          <dl class="mt-3 grid grid-cols-2 gap-2 text-sm">
            <div><dt class="text-xs text-slate-500">{{ tx('ساعات التشغيل', 'Running hours') }}</dt><dd class="text-lg font-extrabold text-emerald-700">{{ fmtHours(s.running) }}</dd></div>
            <div><dt class="text-xs text-slate-500">{{ tx('ساعات الأعطال', 'Breakdown hours') }}</dt><dd class="text-lg font-extrabold text-red-600">{{ fmtHours(s.down) }}</dd></div>
            <div><dt class="text-xs text-slate-500">{{ tx('توقفات داخلية (ساعة)', 'Internal stops (h)') }}</dt><dd class="text-lg font-extrabold text-amber-600">{{ fmtHours(s.internal) }}</dd></div>
            <div><dt class="text-xs text-slate-500">{{ tx('عدد الأعطال', 'Breakdowns') }}</dt><dd class="text-lg font-extrabold">{{ s.breakdowns }}</dd></div>
          </dl>
        </article>
      </div>

      <div class="surface-card overflow-x-auto">
        <table class="w-full min-w-[820px] text-sm">
          <thead class="bg-slate-50 text-xs text-slate-500">
            <tr>
              <th class="px-4 py-3 text-start font-bold">{{ tx('الماكينة', 'Machine') }}</th>
              <th class="px-3 py-3 text-start font-bold">{{ tx('القسم', 'Department') }}</th>
              <th class="px-3 py-3 text-end font-bold">{{ tx('ساعات التشغيل', 'Running h') }}</th>
              <th class="px-3 py-3 text-end font-bold">%</th>
              <th class="px-3 py-3 text-end font-bold">{{ tx('ساعات الأعطال', 'Breakdown h') }}</th>
              <th class="px-3 py-3 text-end font-bold">{{ tx('الأعطال', 'Breakdowns') }}</th>
              <th class="px-3 py-3 text-end font-bold">{{ tx('ميكانيكا', 'Mech') }}</th>
              <th class="px-3 py-3 text-end font-bold">{{ tx('كهرباء', 'Elec') }}</th>
              <th class="px-3 py-3 text-end font-bold">{{ tx('الاتنين', 'Both') }}</th>
              <th class="px-4 py-3 text-end font-bold">{{ tx('توقف داخلي (س)', 'Internal stop h') }}</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-slate-100">
            <tr v-if="!visible.length"><td colspan="10" class="px-4 py-8 text-center text-slate-400">{{ tx('مفيش ماكينات في القسم ده.', 'No machines to show.') }}</td></tr>
            <tr v-for="r in visible" :key="r.machine_id" class="hover:bg-slate-50">
              <td class="px-4 py-2.5"><RouterLink :to="`/machines/${r.machine_id}`" class="font-bold text-brand-navy hover:underline">{{ r.code }}</RouterLink><small class="block text-xs text-slate-400">{{ r.name }}</small></td>
              <td class="px-3 py-2.5 text-xs text-slate-600">{{ label(r.department) }}</td>
              <td class="px-3 py-2.5 text-end font-semibold text-emerald-700">{{ fmtHours(r.running_hours) }}</td>
              <td class="px-3 py-2.5 text-end text-slate-600">{{ pct(r) }}%</td>
              <td class="px-3 py-2.5 text-end font-semibold text-red-600">{{ fmtHours(r.downtime_hours) }}</td>
              <td class="px-3 py-2.5 text-end">{{ r.breakdown_count }}</td>
              <td class="px-3 py-2.5 text-end">{{ r.mechanical_count }}</td>
              <td class="px-3 py-2.5 text-end">{{ r.electrical_count }}</td>
              <td class="px-3 py-2.5 text-end">{{ r.both_count }}</td>
              <td class="px-4 py-2.5 text-end text-amber-600">{{ fmtHours(r.internal_stop_hours) }} <small v-if="r.internal_stop_count" class="text-slate-400">({{ r.internal_stop_count }})</small></td>
            </tr>
          </tbody>
        </table>
      </div>
    </template>
  </section>
</template>
