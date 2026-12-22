<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { Download, RefreshCw, Timer, TriangleAlert, Wrench } from 'lucide-vue-next'
import * as XLSX from 'xlsx'
import { supabase } from '../api/supabase'
import { fetchDepartments, type FactoryDepartment } from '../api/adminUsers'
import BlockBar from '../components/reports/BlockBar.vue'
import StatTile from '../components/StatTile.vue'
import { computePresetRange, dateInputsToRange, reportToExcelSheets, type BreakdownReport, type ReportPreset } from '../lib/breakdownReport'
import { departmentLabel } from '../lib/workOrders'
import { useLocaleStore } from '../stores/locale'
import { useFactoryStore } from '../stores/factory'

const locale = useLocaleStore()
const factory = useFactoryStore()
const t = (key: string) => locale.t(`reports.${key}`)
const catLabel = (cat: string) => locale.t(`workOrders.categories.${cat}`) || cat
const deptLabel = (code: string) => {
  const match = departments.value.find((d) => d.code === code)
  return match ? (locale.locale === 'ar' ? match.name_ar : match.name_en) || code : departmentLabel(code, locale.locale)
}

const preset = ref<ReportPreset>('monthly')
const initRange = computePresetRange('monthly')
const fromDate = ref(initRange.fromDate)
const toDate = ref(initRange.toDate)
const selectedDepartment = ref('')
const departments = ref<FactoryDepartment[]>([])
const report = ref<BreakdownReport | null>(null)
const loading = ref(true)
const error = ref('')

function applyPreset(next: Exclude<ReportPreset, 'custom'>) {
  preset.value = next
  const r = computePresetRange(next)
  fromDate.value = r.fromDate
  toDate.value = r.toDate
  void loadReport()
}

function onCustomDateChange() {
  preset.value = 'custom'
}

async function loadReport() {
  if (!supabase) { error.value = locale.t('workOrders.supabaseMissing'); loading.value = false; return }
  const range = dateInputsToRange(fromDate.value, toDate.value)
  if (!range) {
    error.value = locale.locale === 'ar' ? 'تاريخ البداية يجب أن يسبق تاريخ النهاية.' : 'Start date must be before or equal to end date.'
    return
  }
  loading.value = true
  error.value = ''
  try {
    const { data, error: rpcError } = await supabase.rpc('rpc_breakdown_report', {
      p_from: range.from.toISOString(),
      p_to: range.to.toISOString(),
      p_department: selectedDepartment.value || null,
    })
    if (rpcError) throw rpcError
    report.value = data as BreakdownReport
  } catch (cause) {
    error.value = cause instanceof Error ? cause.message : String(cause)
  } finally {
    loading.value = false
  }
}

function exportExcel() {
  if (!report.value) return
  const sheets = reportToExcelSheets(report.value, {
    categoryName: catLabel,
    departmentName: deptLabel,
    locale: locale.locale,
  })
  const wb = XLSX.utils.book_new()
  for (const s of sheets) {
    const ws = XLSX.utils.json_to_sheet(s.rows)
    XLSX.utils.book_append_sheet(wb, ws, s.name)
  }
  XLSX.writeFile(wb, `breakdown-report-${fromDate.value}_to_${toDate.value}.xlsx`)
}

const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const most = <T,>(list: readonly T[], pick: (row: T) => number) => Math.max(1, ...list.map(pick))
const hours = (minutes: number) => num(Number(minutes) / 60, 1)

const num = (v: number | string | null | undefined, digits = 0) =>
  v === null || v === undefined ? '—' : Number(v).toLocaleString(locale.locale === 'ar' ? 'ar-EG' : 'en-US', { maximumFractionDigits: digits })

onMounted(async () => {
  try { departments.value = await fetchDepartments() } catch { /* fallback to departmentLabel */ }
  await loadReport()
})
</script>

<template>
  <section class="space-y-6" :dir="locale.direction">
    <header class="page-head !mb-0 !block">
      <div class="flex w-full flex-wrap items-end justify-between gap-4">
        <div>
          <h1>{{ t('title') }}</h1>
          <p class="sub">{{ t('subtitle') }}</p>
        </div>
        <button
          type="button"
          class="btn-blue"
          :disabled="!report || loading"
          @click="exportExcel"
        >
          <Download :size="15" /> {{ t('exportExcel') }}
        </button>
      </div>
    </header>

    <div class="surface-card flex flex-wrap items-end gap-3 p-4">
      <div class="flex flex-wrap gap-1.5" role="group">
        <button
          v-for="p in (['daily', 'weekly', 'monthly'] as const)"
          :key="p"
          type="button"
          class="chip"
          :class="{ 'is-on': preset === p }"
          @click="applyPreset(p)"
        >{{ t(p) }}</button>
      </div>
      <label class="text-xs font-bold text-slate-600">{{ t('from') }}<input v-model="fromDate" type="date" class="form-control mt-1 !min-h-9 !py-1.5 !text-sm" @change="onCustomDateChange" /></label>
      <label class="text-xs font-bold text-slate-600">{{ t('to') }}<input v-model="toDate" type="date" class="form-control mt-1 !min-h-9 !py-1.5 !text-sm" @change="onCustomDateChange" /></label>
      <label class="text-xs font-bold text-slate-600">{{ t('department') }}
        <select v-model="selectedDepartment" class="form-control mt-1 !min-h-9 !py-1.5 !text-sm">
          <option value="">{{ t('allDepartments') }}</option>
          <option v-for="d in departments.filter((x) => factory.matchesDept(x.code))" :key="d.code" :value="d.code">{{ locale.locale === 'ar' ? d.name_ar : d.name_en }}</option>
        </select>
      </label>
      <button type="button" class="inline-flex h-9 items-center gap-1.5 rounded-xl bg-brand px-4 text-xs font-bold text-white hover:bg-brand-dark disabled:opacity-50" :disabled="loading" @click="loadReport">
        <RefreshCw :size="14" :class="loading ? 'animate-spin' : ''" /> {{ t('apply') }}
      </button>
    </div>

    <p v-if="error" class="rounded-xl bg-red-50 p-4 text-sm text-red-700" role="alert">{{ error }}</p>
    <p v-else-if="loading" class="surface-card p-6 text-sm text-slate-500" role="status">{{ t('loading') }}</p>
    <template v-else-if="report">
      <div class="grid gap-3 sm:grid-cols-2">
        <StatTile :icon="TriangleAlert" tone="red" :value="num(report.total_breakdowns)" :label="t('totalBreakdowns')" :hint="tx('في الفترة دي', 'in this period')" />
        <StatTile :icon="Timer" :value="report.mttr_minutes === null ? '—' : `${num(report.mttr_minutes, 0)} ${t('minuteUnit')}`" :label="t('mttrMinutes')" :hint="tx('من البلاغ لحد الإصلاح', 'from report to repair')" />
      </div>

      <div class="grid items-start gap-4 xl:grid-cols-2">
        <article class="chart-card"><h2 class="mb-3 font-extrabold text-brand-navy">{{ t('byCategory') }}</h2>
          <p v-if="!report.by_category.length" class="py-8 text-center text-sm text-slate-500">{{ t('noData') }}</p>
          <ul v-else class="space-y-3"><li v-for="r in report.by_category" :key="r.category" class="rank"><span>{{ catLabel(r.category) }}</span><BlockBar :share="r.count / most(report.by_category, (x) => x.count)" /><b>{{ num(r.count) }}</b></li></ul></article>
        <article class="chart-card"><h2 class="mb-3 font-extrabold text-brand-navy">{{ t('byDepartment') }}</h2>
          <p v-if="!report.by_department.length" class="py-8 text-center text-sm text-slate-500">{{ t('noData') }}</p>
          <ul v-else class="space-y-3"><li v-for="r in report.by_department" :key="r.department" class="rank"><span>{{ deptLabel(r.department) }}</span><BlockBar :share="r.count / most(report.by_department, (x) => x.count)" /><b>{{ num(r.count) }}<small class="block text-xs font-normal text-slate-500">{{ hours(r.downtime_minutes) }} {{ tx('س', 'h') }}</small></b></li></ul></article>
      </div>

      <div class="grid gap-4 xl:grid-cols-2">
        <article class="surface-card overflow-hidden p-0">
          <h2 class="p-5 pb-3 font-extrabold text-brand-navy">{{ t('topFailureCodes') }}</h2>
          <p v-if="!report.top_failure_codes.length" class="p-6 text-center text-sm text-slate-400">{{ t('noData') }}</p>
          <table v-else class="w-full text-start text-sm">
            <thead class="bg-slate-50 text-xs text-slate-500"><tr><th class="px-5 py-2.5 text-start">{{ t('code') }}</th><th class="px-4 py-2.5 text-start">{{ t('name') }}</th><th class="px-4 py-2.5 text-start">{{ t('category') }}</th><th class="px-5 py-2.5 text-start">{{ t('count') }}</th></tr></thead>
            <tbody>
              <tr v-for="r in report.top_failure_codes" :key="r.code" class="border-t border-slate-100">
                <td class="px-5 py-2.5 font-mono text-xs font-bold text-brand-navy" dir="ltr">{{ r.code }}</td>
                <td class="px-4 py-2.5">{{ locale.locale === 'ar' ? r.name_ar : r.name_en }}</td>
                <td class="px-4 py-2.5 text-xs">{{ catLabel(r.category) }}</td>
                <td class="px-5 py-2.5 font-bold tabular-nums">{{ num(r.count) }}</td>
              </tr>
            </tbody>
          </table>
        </article>

        <article class="surface-card overflow-hidden p-0">
          <h2 class="flex items-center gap-2 p-5 pb-3 font-extrabold text-brand-navy"><Wrench :size="16" class="text-brand" />{{ t('topSpareParts') }}</h2>
          <p v-if="!report.top_spare_parts.length" class="p-6 text-center text-sm text-slate-400">{{ t('noData') }}</p>
          <table v-else class="w-full text-start text-sm">
            <thead class="bg-slate-50 text-xs text-slate-500"><tr><th class="px-5 py-2.5 text-start">{{ t('partCode') }}</th><th class="px-4 py-2.5 text-start">{{ t('partName') }}</th><th class="px-4 py-2.5 text-start">{{ t('quantity') }}</th><th class="px-5 py-2.5 text-start">{{ t('cost') }}</th></tr></thead>
            <tbody>
              <tr v-for="(r, idx) in report.top_spare_parts" :key="`${r.part_code}-${idx}`" class="border-t border-slate-100">
                <td class="px-5 py-2.5 font-mono text-xs" dir="ltr">{{ r.part_code || '—' }}</td>
                <td class="px-4 py-2.5 font-semibold">{{ r.part_name }}</td>
                <td class="px-4 py-2.5 tabular-nums">{{ num(r.quantity, 2) }}</td>
                <td class="px-5 py-2.5 tabular-nums">{{ num(r.cost, 2) }}</td>
              </tr>
            </tbody>
          </table>
        </article>
      </div>

      <article class="surface-card overflow-hidden p-0">
        <h2 class="p-5 pb-3 font-extrabold text-brand-navy">{{ t('byDeptCategory') }}</h2>
        <p v-if="!report.by_department_category.length" class="p-6 text-center text-sm text-slate-400">{{ t('noData') }}</p>
        <table v-else class="w-full text-start text-sm">
          <thead class="bg-slate-50 text-xs text-slate-500"><tr><th class="px-5 py-2.5 text-start">{{ t('department') }}</th><th class="px-4 py-2.5 text-start">{{ t('category') }}</th><th class="px-5 py-2.5 text-start">{{ t('count') }}</th></tr></thead>
          <tbody>
            <tr v-for="(r, idx) in report.by_department_category" :key="`${r.department}-${r.category}-${idx}`" class="border-t border-slate-100">
              <td class="px-5 py-2.5 font-semibold">{{ deptLabel(r.department) }}</td>
              <td class="px-4 py-2.5">{{ catLabel(r.category) }}</td>
              <td class="px-5 py-2.5 font-bold tabular-nums">{{ num(r.count) }}</td>
            </tr>
          </tbody>
        </table>
      </article>
    </template>
  </section>
</template>

<style scoped>
.rank { display: grid; grid-template-columns: minmax(6rem, 9rem) minmax(0, 1fr) 3.5rem; align-items: end; gap: .75rem; font-size: .875rem; color: #334155; }
.rank b { text-align: end; font-variant-numeric: tabular-nums; color: #082957; }
</style>
