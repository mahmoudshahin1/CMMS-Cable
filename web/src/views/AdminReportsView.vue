<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import VChart from 'vue-echarts'
import { use } from 'echarts/core'
import { BarChart } from 'echarts/charts'
import { GridComponent, TooltipComponent } from 'echarts/components'
import { CanvasRenderer } from 'echarts/renderers'
import { Download, FileSpreadsheet, RefreshCw, Timer, TriangleAlert, Wrench } from 'lucide-vue-next'
import * as XLSX from 'xlsx'
import { supabase } from '../api/supabase'
import { fetchDepartments, type FactoryDepartment } from '../api/adminUsers'
import { computePresetRange, dateInputsToRange, reportToExcelSheets, type BreakdownReport, type ReportPreset } from '../lib/breakdownReport'
import { departmentLabel } from '../lib/workOrders'
import { useLocaleStore } from '../stores/locale'

use([BarChart, GridComponent, TooltipComponent, CanvasRenderer])

const locale = useLocaleStore()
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

const categoryChartOption = computed<Record<string, unknown>>(() => {
  const rows = report.value?.by_category ?? []
  return {
    color: ['#0C4595'],
    tooltip: { trigger: 'axis', axisPointer: { type: 'shadow' } },
    grid: { top: 14, left: 12, right: 20, bottom: 8, containLabel: true },
    xAxis: { type: 'category', data: rows.map((r) => catLabel(r.category)), axisLabel: { color: '#475569', fontFamily: locale.locale === 'ar' ? 'Cairo Variable' : 'Inter Variable' } },
    yAxis: { type: 'value', minInterval: 1, splitLine: { lineStyle: { color: '#edf2f7' } }, axisLabel: { color: '#94a3b8' } },
    series: [{ type: 'bar', barMaxWidth: 42, itemStyle: { borderRadius: [8, 8, 0, 0], color: '#0C4595' }, data: rows.map((r) => r.count) }],
  }
})

const num = (v: number | string | null | undefined, digits = 0) =>
  v === null || v === undefined ? '—' : Number(v).toLocaleString(locale.locale === 'ar' ? 'ar-EG' : 'en-US', { maximumFractionDigits: digits })

onMounted(async () => {
  try { departments.value = await fetchDepartments() } catch { /* fallback to departmentLabel */ }
  await loadReport()
})
</script>

<template>
  <section class="space-y-6" :dir="locale.direction">
    <header class="page-hero enter !items-start">
      <div class="flex w-full flex-wrap items-end justify-between gap-4">
        <div>
          <div class="mb-2 flex items-center gap-2 text-xs font-bold text-accent-light"><FileSpreadsheet :size="16" /> {{ t('eyebrow') }}</div>
          <h1 class="text-2xl font-extrabold md:text-3xl">{{ t('title') }}</h1>
          <p class="mt-2 max-w-2xl text-sm text-white/60">{{ t('subtitle') }}</p>
        </div>
        <button
          type="button"
          class="inline-flex items-center gap-2 rounded-xl bg-white px-4 py-2.5 text-xs font-extrabold text-brand-navy shadow-sm transition hover:bg-slate-100 disabled:opacity-50"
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
          <option v-for="d in departments" :key="d.code" :value="d.code">{{ locale.locale === 'ar' ? d.name_ar : d.name_en }}</option>
        </select>
      </label>
      <button type="button" class="inline-flex h-9 items-center gap-1.5 rounded-xl bg-brand px-4 text-xs font-bold text-white hover:bg-brand-dark disabled:opacity-50" :disabled="loading" @click="loadReport">
        <RefreshCw :size="14" :class="loading ? 'animate-spin' : ''" /> {{ t('apply') }}
      </button>
    </div>

    <p v-if="error" class="rounded-xl bg-red-50 p-4 text-sm text-red-700" role="alert">{{ error }}</p>
    <p v-else-if="loading" class="surface-card p-6 text-sm text-slate-500" role="status">{{ t('loading') }}</p>
    <template v-else-if="report">
      <div class="grid gap-4 sm:grid-cols-2">
        <article class="surface-card p-5">
          <div class="flex items-start justify-between">
            <div>
              <p class="text-xs font-bold text-slate-500">{{ t('totalBreakdowns') }}</p>
              <p class="mt-2 text-3xl font-extrabold text-brand-navy">{{ num(report.total_breakdowns) }}</p>
            </div>
            <span class="grid h-10 w-10 place-items-center rounded-xl bg-red-50 text-red-600"><TriangleAlert :size="20" /></span>
          </div>
        </article>
        <article class="surface-card p-5">
          <div class="flex items-start justify-between">
            <div>
              <p class="text-xs font-bold text-slate-500">{{ t('mttrMinutes') }}</p>
              <p class="mt-2 text-3xl font-extrabold text-brand-navy">
                {{ report.mttr_minutes === null ? '—' : num(report.mttr_minutes, 1) }}
                <span v-if="report.mttr_minutes !== null" class="text-sm font-semibold text-slate-400">{{ t('minuteUnit') }}</span>
              </p>
            </div>
            <span class="grid h-10 w-10 place-items-center rounded-xl bg-violet-50 text-violet-600"><Timer :size="20" /></span>
          </div>
        </article>
      </div>

      <div class="grid gap-4 xl:grid-cols-2">
        <article class="chart-card">
          <h2 class="mb-3 font-extrabold text-brand-navy">{{ t('byCategory') }}</h2>
          <VChart v-if="report.by_category.length" :option="categoryChartOption" autoresize class="h-[260px] w-full" />
          <p v-else class="grid h-[260px] place-items-center text-sm text-slate-400">{{ t('noData') }}</p>
        </article>

        <article class="chart-card overflow-hidden p-0">
          <h2 class="p-5 pb-3 font-extrabold text-brand-navy">{{ t('byDepartment') }}</h2>
          <p v-if="!report.by_department.length" class="p-6 text-center text-sm text-slate-400">{{ t('noData') }}</p>
          <table v-else class="w-full text-start text-sm">
            <thead class="bg-slate-50 text-xs text-slate-500"><tr><th class="px-5 py-2.5 text-start">{{ t('department') }}</th><th class="px-4 py-2.5 text-start">{{ t('count') }}</th><th class="px-5 py-2.5 text-start">{{ t('downtime') }}</th></tr></thead>
            <tbody>
              <tr v-for="r in report.by_department" :key="r.department" class="border-t border-slate-100">
                <td class="px-5 py-2.5 font-semibold">{{ deptLabel(r.department) }}</td>
                <td class="px-4 py-2.5 tabular-nums">{{ num(r.count) }}</td>
                <td class="px-5 py-2.5 tabular-nums">{{ num(r.downtime_minutes) }}</td>
              </tr>
            </tbody>
          </table>
        </article>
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
