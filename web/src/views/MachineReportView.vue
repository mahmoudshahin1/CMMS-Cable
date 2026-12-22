<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { RouterLink } from 'vue-router'
import { ChevronDown, ChevronLeft, ChevronRight, CircleCheck, TriangleAlert } from 'lucide-vue-next'
import { useLocaleStore } from '../stores/locale'
import { useDeptScopeStore } from '../stores/deptScope'
import { fetchMachineReport, type MachineReportRow } from '../lib/machineReports'
import { hadStop, runningPercent, stoppedMachines, summarize, unexplainedStops } from '../lib/machineReportStats'
import { departmentLabel } from '../lib/workOrders'
import MachineStopList from '../components/reports/MachineStopList.vue'
import RunSummary from '../components/reports/RunSummary.vue'

const locale = useLocaleStore()
const deptScope = useDeptScopeStore()
const ar = computed(() => locale.locale === 'ar')
const tx = (a: string, e: string) => (ar.value ? a : e)
const label = (code: string) => departmentLabel(code, locale.locale)

const now = new Date()
const month = ref(new Date(now.getFullYear(), now.getMonth(), 1))
const dept = ref('')
const rows = ref<MachineReportRow[]>([])
const loading = ref(true)
const error = ref('')
let request = 0

const isCurrentMonth = computed(() => month.value.getFullYear() === now.getFullYear() && month.value.getMonth() === now.getMonth())
const monthLabel = computed(() => month.value.toLocaleDateString(ar.value ? 'ar-EG-u-nu-latn' : 'en-GB', { month: 'long', year: 'numeric' }))

const scoped = computed(() => deptScope.filterItems(rows.value, (r) => r.department))
const departments = computed(() => [...new Set(scoped.value.map((r) => r.department))]
  .map((code) => ({ code, percent: runningPercent(summarize(scoped.value.filter((r) => r.department === code))) })))
const visible = computed(() => scoped.value.filter((r) => !dept.value || r.department === dept.value))
const summary = computed(() => summarize(visible.value))
const stopped = computed(() => stoppedMachines(visible.value))
// The status is today's, so it can only be compared with the month that is still running.
const unexplained = computed(() => (isCurrentMonth.value ? unexplainedStops(visible.value) : []))
const healthy = computed(() => visible.value.filter((r) => !hadStop(r) && !unexplained.value.includes(r)))

async function load() {
  const mine = ++request
  loading.value = true
  error.value = ''
  try {
    const next = new Date(month.value.getFullYear(), month.value.getMonth() + 1, 1)
    const data = await fetchMachineReport(month.value, next)
    if (mine === request) rows.value = data
  } catch (e) {
    if (mine === request) error.value = e instanceof Error ? e.message : String(e)
  } finally {
    if (mine === request) loading.value = false
  }
}
const shift = (by: number) => { month.value = new Date(month.value.getFullYear(), month.value.getMonth() + by, 1) }
onMounted(load)
watch(month, load)
watch(departments, (list) => { if (dept.value && !list.some((d) => d.code === dept.value)) dept.value = '' })
</script>

<template>
  <section class="space-y-4">
    <header class="page-head !mb-0">
      <div>
        <h1>{{ tx('تقرير الماكينات', 'Machine report') }}</h1>
        <p class="sub">{{ tx('الماكينات اشتغلت قد إيه في الشهر، ومين وقف أكتر.', 'How much the machines ran this month, and which stopped the most.') }}</p>
      </div>
      <div class="flex items-center gap-1 rounded-xl border border-slate-300 bg-white p-1">
        <button type="button" class="step" :aria-label="tx('الشهر اللي قبله', 'Previous month')" @click="shift(-1)"><component :is="ar ? ChevronRight : ChevronLeft" :size="18" /></button>
        <b class="min-w-32 text-center text-sm text-brand-navy" aria-live="polite">{{ monthLabel }}</b>
        <button type="button" class="step" :disabled="isCurrentMonth" :aria-label="tx('الشهر اللي بعده', 'Next month')" @click="shift(1)"><component :is="ar ? ChevronLeft : ChevronRight" :size="18" /></button>
      </div>
    </header>

    <div v-if="departments.length > 1" class="dept-chips">
      <button type="button" class="chip" :class="{ 'is-on': !dept }" :aria-pressed="!dept" @click="dept = ''">{{ tx('كل الأقسام', 'All departments') }}</button>
      <button v-for="d in departments" :key="d.code" type="button" class="chip" :class="{ 'is-on': dept === d.code }" :aria-pressed="dept === d.code" :data-testid="`dept-chip-${d.code}`" @click="dept = dept === d.code ? '' : d.code">{{ label(d.code) }} <b>{{ d.percent }}%</b></button>
    </div>

    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <div v-else-if="loading" class="space-y-4" aria-busy="true"><div class="skeleton h-44 rounded-xl" /><div class="skeleton h-72 rounded-xl" /></div>
    <p v-else-if="!visible.length" class="surface-card p-10 text-center text-sm text-slate-500">{{ tx('مفيش ماكينات في القسم ده.', 'No machines to show.') }}</p>

    <template v-else>
      <RunSummary :summary="summary" :title="dept ? label(dept) : tx('كل الماكينات', 'All machines')" />

      <article class="surface-card overflow-hidden">
        <h2 class="flex items-center justify-between gap-3 px-5 py-4 font-extrabold text-brand-navy">{{ tx('ماكينات وقفت', 'Machines that stopped') }}<span class="text-sm font-bold text-slate-500">{{ stopped.length }}</span></h2>
        <MachineStopList v-if="stopped.length" :rows="stopped" :show-department="!dept && departments.length > 1" :show-status="isCurrentMonth" class="border-t border-slate-100" />
        <p v-else class="border-t border-slate-100 px-5 py-8 text-center text-sm text-slate-500">{{ tx('مفيش توقفات متسجلة في الشهر ده.', 'No stops were recorded this month.') }}</p>
      </article>

      <details v-if="unexplained.length" class="surface-card group" open>
        <summary class="fold"><TriangleAlert :size="18" class="shrink-0 text-amber-600" /><span class="flex-1">{{ tx('واقفة دلوقتي من غير بلاغ', 'Stopped now without a report') }} <span class="font-bold text-slate-500">({{ unexplained.length }})</span><small class="block text-xs font-normal text-slate-500">{{ tx('ساعات وقوفها مش محسوبة، لأن محدش سجّل بلاغ أو توقف.', 'Their stopped hours are not counted, because nobody recorded a breakdown or a stop.') }}</small></span><ChevronDown :size="18" class="shrink-0 text-slate-400 transition group-open:rotate-180" /></summary>
        <div class="codes"><RouterLink v-for="r in unexplained" :key="r.machine_id" :to="`/machines/${encodeURIComponent(r.machine_id)}`" class="chip" :title="r.name">{{ r.code }}</RouterLink></div>
      </details>

      <details v-if="healthy.length" class="surface-card group">
        <summary class="fold"><CircleCheck :size="18" class="shrink-0 text-emerald-600" /><span class="flex-1">{{ tx('شغالة من غير توقف', 'Ran without a stop') }} <span class="font-bold text-slate-500">({{ healthy.length }})</span></span><ChevronDown :size="18" class="shrink-0 text-slate-400 transition group-open:rotate-180" /></summary>
        <div class="codes"><RouterLink v-for="r in healthy" :key="r.machine_id" :to="`/machines/${encodeURIComponent(r.machine_id)}`" class="chip" :title="r.name">{{ r.code }}</RouterLink></div>
      </details>

      <p class="px-1 text-xs text-slate-500">{{ tx('الساعات محسوبة على مدار اليوم كله (24 ساعة)، من بلاغات الأعطال والتوقفات المتسجلة.', 'Hours cover the full 24-hour day and come from recorded breakdowns and stops.') }}</p>
    </template>
  </section>
</template>

<style scoped>
.dept-chips { display: flex; gap: .5rem; overflow-x: auto; scrollbar-width: none; }
.dept-chips .chip { flex-shrink: 0; }
@media (min-width: 640px) { .dept-chips { flex-wrap: wrap; } }
.step { display: grid; height: 2.25rem; width: 2.25rem; place-items: center; border-radius: .5rem; color: #0C4595; transition: background-color .15s ease; }
.step:hover:not(:disabled) { background: #eef4fc; }
.step:disabled { opacity: .3; cursor: not-allowed; }
.fold { display: flex; cursor: pointer; align-items: center; gap: .75rem; padding: .9rem 1.25rem; font-weight: 800; color: #082957; list-style: none; }
.fold::-webkit-details-marker { display: none; }
.codes { display: flex; flex-wrap: wrap; gap: .5rem; border-top: 1px solid #f1f5f9; padding: 1rem 1.25rem; }
</style>
