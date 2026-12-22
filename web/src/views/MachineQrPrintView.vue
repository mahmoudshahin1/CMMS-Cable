<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { RouterLink, useRoute } from 'vue-router'
import { ArrowLeft, ArrowRight, CheckSquare, Printer, QrCode, Square } from 'lucide-vue-next'
import { supabase } from '../api/supabase'
import { machineQrDataUrl } from '../lib/machineQr'
import { departmentLabel } from '../lib/workOrders'
import { useLocaleStore } from '../stores/locale'

type MachineRow = {
  id: string
  code: string
  name: string
  department: string
}

const route = useRoute()
const locale = useLocaleStore()
const t = locale.t
const logoUrl = `${import.meta.env.BASE_URL}energya-logo.png`

const machines = ref<MachineRow[]>([])
const deptNamesAr = ref<Record<string, string>>({})
const qrByCode = ref<Record<string, string>>({})
const selectedCodes = ref<Set<string>>(new Set())
const departmentFilter = ref('')
const loading = ref(true)
const error = ref('')
const departmentKeys = computed(() => [...new Set(machines.value.map((m) => m.department))].sort())

const visibleMachines = computed(() =>
  machines.value.filter(
    (m) => !departmentFilter.value || m.department === departmentFilter.value,
  ),
)

const printableMachines = computed(() =>
  visibleMachines.value.filter((m) => selectedCodes.value.has(m.code)),
)

const allVisibleSelected = computed(
  () =>
    visibleMachines.value.length > 0 &&
    visibleMachines.value.every((m) => selectedCodes.value.has(m.code)),
)

function toggleCode(code: string) {
  const next = new Set(selectedCodes.value)
  if (next.has(code)) next.delete(code)
  else next.add(code)
  selectedCodes.value = next
}

function toggleSelectAll() {
  const next = new Set(selectedCodes.value)
  if (allVisibleSelected.value) {
    for (const m of visibleMachines.value) next.delete(m.code)
  } else {
    for (const m of visibleMachines.value) next.add(m.code)
  }
  selectedCodes.value = next
}

function triggerPrint() {
  window.print()
}

async function generateQrs(list: MachineRow[]) {
  const entries = await Promise.all(
    list.map(async (m) => [m.code, await machineQrDataUrl(m.code)] as const),
  )
  qrByCode.value = Object.fromEntries(entries)
}

function arabicDepartmentName(dept: string): string {
  return deptNamesAr.value[dept] || departmentLabel(dept, 'ar')
}

async function load() {
  if (!supabase) {
    error.value = t('workOrders.supabaseMissing')
    loading.value = false
    return
  }
  loading.value = true
  error.value = ''
  try {
    const [{ data, error: queryError }, { data: deptRows }] = await Promise.all([
      supabase.from('machines').select('id, code, name, department').order('department').order('code'),
      supabase.from('factory_departments').select('code, name_ar'),
    ])
    if (queryError) throw queryError
    if (deptRows) {
      deptNamesAr.value = Object.fromEntries(
        (deptRows as { code: string; name_ar: string }[]).map((d) => [d.code, d.name_ar]),
      )
    }
    const list = (data ?? []) as MachineRow[]
    machines.value = list

    const rawCodes = typeof route.query.codes === 'string' ? route.query.codes : ''
    const queryCodes = rawCodes
      .split(',')
      .map((s) => s.trim().toUpperCase())
      .filter(Boolean)

    if (typeof route.query.dept === 'string' && route.query.dept) {
      departmentFilter.value = route.query.dept
    }

    if (queryCodes.length) {
      selectedCodes.value = new Set(
        list.filter((m) => queryCodes.includes(m.code.toUpperCase())).map((m) => m.code),
      )
    } else {
      selectedCodes.value = new Set(list.map((m) => m.code))
    }

    await generateQrs(list)
  } catch (cause) {
    error.value = cause instanceof Error ? cause.message : t('qrPrint.loadError')
  } finally {
    loading.value = false
  }
}

watch(departmentFilter, () => {
  if (!departmentFilter.value) return
  const next = new Set(visibleMachines.value.map((m) => m.code))
  selectedCodes.value = next
})

onMounted(() => void load())
</script>

<template>
  <section :dir="locale.direction" class="qr-print-root">
    <div class="print:hidden mb-6 space-y-4">
      <RouterLink
        to="/plant-floor"
        class="inline-flex items-center gap-2 rounded-lg px-2 py-1 text-sm font-semibold text-brand-dark hover:bg-brand-50"
      >
        <component :is="locale.direction === 'rtl' ? ArrowRight : ArrowLeft" :size="16" />
        {{ t('machineDetail.back') }}
      </RouterLink>

      <div class="panel flex flex-wrap items-center justify-between gap-4 p-5">
        <div>
          <h1 class="flex items-center gap-2 text-xl font-extrabold text-brand-navy">
            <QrCode :size="20" class="text-brand" />
            {{ t('qrPrint.title') }}
          </h1>
          <p class="mt-1 text-xs text-slate-500">{{ t('qrPrint.subtitle') }}</p>
        </div>

        <div class="flex flex-wrap items-center gap-3">
          <select
            v-model="departmentFilter"
            class="rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm font-semibold text-slate-700"
          >
            <option value="">{{ t('workOrders.allDepartments') }}</option>
            <option v-for="dept in departmentKeys" :key="dept" :value="dept">
              {{ departmentLabel(dept, locale.locale) }}
            </option>
          </select>

          <button
            type="button"
            class="inline-flex items-center gap-1.5 rounded-xl border border-slate-300 bg-white px-3.5 py-2 text-sm font-bold text-slate-700 hover:bg-slate-50"
            @click="toggleSelectAll"
          >
            <component :is="allVisibleSelected ? CheckSquare : Square" :size="16" class="text-brand" />
            {{ allVisibleSelected ? t('qrPrint.deselectAll') : t('qrPrint.selectAll') }}
          </button>

          <button
            type="button"
            :disabled="!printableMachines.length"
            class="inline-flex items-center gap-2 rounded-xl bg-brand px-4 py-2 text-sm font-bold text-white shadow-sm hover:bg-brand-dark disabled:opacity-50"
            @click="triggerPrint"
          >
            <Printer :size="16" />
            {{ t('qrPrint.printBtn') }} ({{ printableMachines.length }})
          </button>
        </div>
      </div>

      <div v-if="!loading && visibleMachines.length" class="flex flex-wrap gap-2">
        <button
          v-for="m in visibleMachines"
          :key="m.id"
          type="button"
          class="inline-flex items-center gap-1.5 rounded-full border px-3 py-1 text-xs font-bold transition"
          :class="selectedCodes.has(m.code) ? 'border-brand bg-brand-50 text-brand-dark' : 'border-slate-200 bg-white text-slate-500'"
          @click="toggleCode(m.code)"
        >
          <span dir="ltr" class="font-mono">{{ m.code }}</span>
          <span class="max-w-32 truncate">{{ m.name }}</span>
        </button>
      </div>
    </div>

    <p v-if="loading" class="panel p-6 text-sm text-slate-500" role="status">{{ t('qrPrint.loading') }}</p>
    <p v-else-if="error" class="rounded-lg bg-red-50 p-4 text-sm text-red-700" role="alert">{{ error }}</p>
    <div v-else-if="!printableMachines.length" class="panel p-8 text-center text-sm text-slate-500">
      {{ t('qrPrint.empty') }}
    </div>

    <div v-else class="qr-label-grid grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3 print:grid-cols-3 print:gap-2">
      <article
        v-for="m in printableMachines"
        :key="m.id"
        class="qr-label flex flex-col items-center justify-between rounded-2xl border border-slate-300 bg-white p-3 text-center shadow-sm break-inside-avoid print:rounded-lg print:border-slate-400 print:shadow-none"
      >
        <img :src="logoUrl" alt="Energya Cables" class="h-6 w-auto object-contain" />
        <img
          v-if="qrByCode[m.code]"
          :src="qrByCode[m.code]"
          :alt="m.code"
          class="my-2 h-[38mm] w-[38mm] object-contain"
        />
        <div class="w-full space-y-0.5">
          <p class="truncate text-sm font-extrabold text-brand-navy">{{ m.name }}</p>
          <p dir="ltr" class="font-mono text-lg font-black tracking-wider text-slate-900">{{ m.code }}</p>
          <p dir="rtl" class="font-medium text-sm text-slate-800 print:text-[11pt]">{{ arabicDepartmentName(m.department) }}</p>
        </div>
      </article>
    </div>
  </section>
</template>

<style scoped>
@media print {
  @page {
    size: A4 portrait;
    margin: 8mm;
  }
  .qr-label-grid {
    display: grid !important;
    grid-template-columns: repeat(3, 1fr) !important;
    gap: 4mm !important;
  }
  .qr-label {
    height: 54mm;
    page-break-inside: avoid;
    break-inside: avoid;
  }
}
</style>
