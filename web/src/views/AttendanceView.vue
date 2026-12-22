<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { ChevronLeft, ChevronRight, Download, Printer } from 'lucide-vue-next'
import { fetchDepartments, type FactoryDepartment } from '../api/adminUsers'
import Notices from '../components/admin/Notices.vue'
import { friendlyError, useSave } from '../lib/adminUi'
import { cairoToday, cellKey, fetchCells, fetchEmployees, monthDays, monthStart, saveCells, shiftMonth, totalsOf, weekday, type Cells, type DayCell, type Employee } from '../lib/attendance'
import { downloadExcel } from '../lib/stopReport'
import { useConfigStore } from '../stores/config'
import { useLocaleStore } from '../stores/locale'

// One department's month: a row per worker, a column per day. Choose what to record
// at the top, then press days. The month's report is the second tab.
const config = useConfigStore()
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const today = cairoToday()
const start = ref(monthStart(today, config.attendance.month_start_day))
const tab = ref<'record' | 'report'>('record')
const department = ref('')
const departments = ref<FactoryDepartment[]>([])
const employees = ref<Employee[]>([])
const cells = ref<Cells>({})
const brush = ref('present')
const overtime = ref(2)
const person = ref('')

const ar = computed(() => locale.locale === 'ar')
const lang = computed(() => (ar.value ? 'ar-EG' : 'en-GB'))
const kinds = computed(() => config.attendance.kinds)
const kindName = (code: string) => { const k = kinds.value.find((x) => x.code === code); return k ? (ar.value ? k.ar : k.en || k.ar) : code }
const groupOf = (code: string) => kinds.value.find((k) => k.code === code)?.group
const TONE = { present: 'bg-emerald-100 text-emerald-900', leave: 'bg-sky-100 text-sky-900', rest: 'bg-slate-200 text-slate-700', absent: 'bg-red-100 text-red-800' }
const tone = (code: string) => TONE[groupOf(code) ?? 'rest']
// A short, distinct mark for the small cells.
const mark = (code: string) => { const name = kindName(code).replace(/^إجازة /, ''); return groupOf(code) === 'present' && code === 'present' ? '✓' : name.slice(0, ar.value ? 3 : 2) }
const days = computed(() => monthDays(start.value))
const isRest = (day: string) => config.attendance.rest_days.includes(weekday(day))
const deptName = (code: string) => { const d = departments.value.find((x) => x.code === code); return d ? (ar.value ? d.name_ar : d.name_en) : code }
const mine = computed(() => departments.value.filter((d) => employees.value.some((e) => e.department === d.code)))
const team = computed(() => employees.value.filter((e) => e.department === department.value && (e.is_active || days.value.some((d) => cells.value[cellKey(e.id, d)]))))
const monthName = computed(() => new Date(`${days.value.at(-1)}T12:00:00Z`).toLocaleDateString(lang.value, { month: 'long', year: 'numeric', timeZone: 'UTC' }))
const span = computed(() => { const f = (d: string) => new Date(`${d}T12:00:00Z`).toLocaleDateString(lang.value, { day: 'numeric', month: 'long', timeZone: 'UTC' }); return `${f(days.value[0]!)} – ${f(days.value.at(-1)!)}` })
const totals = computed(() => Object.fromEntries(team.value.map((e) => [e.id, totalsOf(e.id, days.value, cells.value, kinds.value, config.attendance.rest_days, today)])))
const sum = (pick: (t: (typeof totals.value)[string]) => number) => team.value.reduce((n, e) => n + pick(totals.value[e.id]!), 0)
const usedKinds = computed(() => kinds.value.filter((k) => k.group !== 'rest'))
const chosen = computed(() => team.value.find((e) => e.id === person.value))
const cell = (e: string, d: string) => cells.value[cellKey(e, d)]
const dayText = (d: string) => new Date(`${d}T12:00:00Z`).toLocaleDateString(lang.value, { weekday: 'long', day: 'numeric', month: 'numeric', timeZone: 'UTC' })

let asked = 0
async function loadCells() {
  if (!department.value) return
  const mine = ++asked
  const ids = employees.value.filter((e) => e.department === department.value).map((e) => e.id)
  try {
    const found = await fetchCells(ids, days.value[0]!, days.value.at(-1)!)
    if (mine === asked) cells.value = found
  } catch (e) { error.value = friendlyError(e, ar.value) }
}
onMounted(() => run(async () => {
  [employees.value, departments.value] = await Promise.all([fetchEmployees(), fetchDepartments()])
  department.value = mine.value[0]?.code ?? ''
}))
watch([department, start], () => { person.value = ''; cells.value = {}; void loadCells() })

const waiting = new Map<string, DayCell & { employee_id: string; day: string }>()
async function put(changes: { e: Employee; day: string; next: DayCell }[]) {
  if (!changes.length) return
  const after = { ...cells.value }
  for (const c of changes) {
    const k = cellKey(c.e.id, c.day)
    if (!c.next.kind && !c.next.overtime_hours && !c.next.note) delete after[k]; else after[k] = c.next
    waiting.set(k, { employee_id: c.e.id, day: c.day, ...c.next })
  }
  cells.value = after
  if (busy.value) return // goes with the next lot, as soon as this one is saved
  while (waiting.size) {
    const lot = [...waiting.values()]
    waiting.clear()
    if (!(await run(() => saveCells(lot)))) { waiting.clear(); const why = error.value; await loadCells(); error.value = why; return }
  }
}
const now = (e: Employee, d: string): DayCell => cell(e.id, d) ?? { kind: '', overtime_hours: 0, note: '' }
function press(e: Employee, d: string) {
  const old = now(e, d)
  if (brush.value === 'overtime') return put([{ e, day: d, next: { ...old, overtime_hours: old.overtime_hours === Number(overtime.value) ? 0 : Number(overtime.value) || 0 } }])
  if (brush.value === 'erase') return put([{ e, day: d, next: { kind: '', overtime_hours: 0, note: '' } }])
  return put([{ e, day: d, next: { ...old, kind: old.kind === brush.value ? '' : brush.value } }])
}
/** Everyone who has nothing recorded that day: present, or a day off on the weekly rest day. */
const fillDay = (d: string) => put(team.value.filter((e) => !now(e, d).kind).map((e) => ({ e, day: d, next: { ...now(e, d), kind: isRest(d) && kinds.value.some((k) => k.code === 'rest') ? 'rest' : 'present' } })))
const setNote = (e: Employee, d: string, note: string) => put([{ e, day: d, next: { ...now(e, d), note: note.trim().slice(0, 300) } }])
const setOvertime = (e: Employee, d: string, h: number) => put([{ e, day: d, next: { ...now(e, d), overtime_hours: Math.min(24, Math.max(0, h || 0)) } }])

const round = (n: number) => Math.round(n * 100) / 100
function exportExcel() {
  const heads = [tx('الكود', 'Code'), tx('الاسم', 'Name'), tx('الوظيفة', 'Job')]
  const summary = [[...heads, ...kinds.value.map((k) => kindName(k.code)), tx('ساعات إضافي', 'Overtime hours'), tx('أيام من غير تسجيل', 'Days not recorded')],
    ...team.value.map((e) => { const t = totals.value[e.id]!; return [e.code, e.name, e.job_title, ...kinds.value.map((k) => t.byKind[k.code] ?? 0), round(t.overtime), t.missing] })]
  const daily = [[...heads, ...days.value], ...team.value.map((e) => [e.code, e.name, e.job_title, ...days.value.map((d) => { const c = cell(e.id, d); return c ? [c.kind && kindName(c.kind), c.overtime_hours ? `+${c.overtime_hours}` : ''].filter(Boolean).join(' ') : '' })])]
  void run(() => downloadExcel([{ name: tx('ملخص الشهر', 'Month'), rows: summary }, { name: tx('يوم بيوم', 'Day by day'), rows: daily }], `attendance-${department.value}-${days.value.at(-1)!.slice(0, 7)}.xlsx`, ar.value))
}
const print = () => window.print()
</script>

<template>
  <section class="space-y-4">
    <header class="page-head !mb-0">
      <div><h1 class="flex flex-wrap items-center gap-2">{{ tx('الحضور والإجازات', 'Attendance and leave') }}<span v-if="config.attendance.status === 'trial'" class="rounded-full bg-amber-100 px-2.5 py-0.5 text-xs font-bold text-amber-800 print:hidden">{{ tx('شكل مبدئي', 'First version') }}</span></h1><p class="sub">{{ department ? `${deptName(department)} · ` : '' }}{{ monthName }} ({{ span }})</p></div>
      <div class="flex flex-wrap gap-2 print:hidden"><button type="button" class="btn-outline" :disabled="!team.length" @click="print"><Printer :size="15" />{{ tx('طباعة', 'Print') }}</button><button type="button" class="btn-blue" :disabled="!team.length || busy" @click="exportExcel"><Download :size="15" />{{ tx('تقرير الشهر Excel', 'Month report (Excel)') }}</button></div>
    </header>
    <Notices :error="error" :notice="notice" />

    <div class="flex flex-wrap items-center gap-2 print:hidden">
      <div class="inline-flex items-center rounded-lg border border-slate-300 bg-white"><button type="button" class="grid h-10 w-10 place-items-center" :aria-label="tx('الشهر اللي قبله', 'Previous month')" @click="start = shiftMonth(start, -1)"><component :is="ar ? ChevronRight : ChevronLeft" :size="18" /></button><b class="min-w-32 text-center text-sm text-brand-navy">{{ monthName }}</b><button type="button" class="grid h-10 w-10 place-items-center" :aria-label="tx('الشهر اللي بعده', 'Next month')" @click="start = shiftMonth(start, 1)"><component :is="ar ? ChevronLeft : ChevronRight" :size="18" /></button></div>
      <select v-model="department" class="form-control !min-h-10 !w-auto !py-1.5 !text-sm" :aria-label="tx('القسم', 'Department')"><option v-for="d in mine" :key="d.code" :value="d.code">{{ deptName(d.code) }}</option></select>
      <button type="button" class="chip" :class="{ 'is-on': tab === 'record' }" @click="tab = 'record'">{{ tx('تسجيل', 'Record') }}</button><button type="button" class="chip" :class="{ 'is-on': tab === 'report' }" @click="tab = 'report'">{{ tx('تقرير الشهر', 'Month report') }}</button>
    </div>

    <p v-if="!busy && !mine.length" class="surface-card p-10 text-center text-sm text-slate-500">{{ tx('مفيش موظفين متسجلين. الأدمن يضيفهم من صفحة الأدمن ← الحضور.', 'No workers yet. The admin adds them under Admin → Attendance.') }}</p>

    <template v-else-if="tab === 'record'">
      <div class="surface-card space-y-2 p-4 print:hidden">
        <p class="text-xs font-bold text-slate-600">{{ tx('1) اختار النوع   2) اضغط على اليوم. تضغط تاني يتشال. اضغط على رقم اليوم عشان تملاه لكل اللي مش متسجل.', '1) Choose a kind  2) Press days. Press again to clear. Press a day’s number to fill it for everyone not recorded.') }}</p>
        <div class="flex flex-wrap items-center gap-1.5">
          <button v-for="k in kinds" :key="k.code" type="button" class="chip" :class="{ 'is-on': brush === k.code }" :aria-pressed="brush === k.code" @click="brush = k.code"><i class="h-2.5 w-2.5 rounded-full" :class="tone(k.code)"></i>{{ kindName(k.code) }}</button>
          <span class="inline-flex items-center gap-1.5"><button type="button" class="chip" :class="{ 'is-on': brush === 'overtime' }" :aria-pressed="brush === 'overtime'" @click="brush = 'overtime'">{{ tx('إضافي (ساعات)', 'Overtime (hours)') }}</button><input v-if="brush === 'overtime'" v-model="overtime" type="number" min="0.5" max="24" step="0.5" class="form-control !min-h-9 !w-20 !py-1 !text-sm" dir="ltr" :aria-label="tx('عدد الساعات', 'Hours')" /></span>
          <button type="button" class="chip" :class="{ 'is-on': brush === 'erase' }" :aria-pressed="brush === 'erase'" @click="brush = 'erase'">{{ tx('مسح', 'Erase') }}</button>
        </div>
      </div>
      <div class="surface-card table-scroll max-h-[70vh] overflow-auto print:hidden">
        <table class="border-separate border-spacing-0 text-xs">
          <thead><tr>
            <th class="sticky start-0 top-0 z-20 min-w-40 bg-slate-50 px-3 py-2 text-start font-bold text-slate-600">{{ tx('الموظف', 'Worker') }}</th>
            <th v-for="d in days" :key="d" class="sticky top-0 z-10 p-0.5" :class="d === today ? 'bg-brand-50' : isRest(d) ? 'bg-slate-200' : 'bg-slate-50'"><button type="button" class="w-10 rounded py-1 font-bold text-brand-navy hover:bg-white disabled:text-slate-400" :disabled="d > today" :title="dayText(d)" @click="fillDay(d)"><small class="block text-[10px] font-semibold text-slate-500">{{ new Date(`${d}T12:00:00Z`).toLocaleDateString(lang, { weekday: 'short', timeZone: 'UTC' }) }}</small>{{ Number(d.slice(8)) }}</button></th>
            <th class="sticky top-0 z-10 bg-slate-50 px-2 font-bold text-slate-600">{{ tx('إضافي', 'O.T.') }}</th>
          </tr></thead>
          <tbody><tr v-for="e in team" :key="e.id">
            <th class="sticky start-0 z-10 border-t border-slate-100 bg-white px-3 py-1.5 text-start"><button type="button" class="text-start font-bold text-slate-800 hover:text-brand" @click="person = e.id; tab = 'report'">{{ e.name }}</button><small class="block font-semibold text-slate-500" dir="ltr">{{ e.code }}</small></th>
            <td v-for="d in days" :key="d" class="border-t border-slate-100 p-0.5" :class="d === today ? 'bg-brand-50' : isRest(d) ? 'bg-slate-100' : ''">
              <button type="button" class="relative grid h-10 w-10 place-items-center rounded-md border text-[11px] font-bold" :class="cell(e.id, d)?.kind ? `${tone(cell(e.id, d)!.kind)} border-transparent` : 'border-slate-200 bg-white hover:border-brand'" :aria-label="`${e.name} ${dayText(d)}: ${cell(e.id, d)?.kind ? kindName(cell(e.id, d)!.kind) : tx('فاضي', 'empty')}`" @click="press(e, d)">{{ cell(e.id, d)?.kind ? mark(cell(e.id, d)!.kind) : '' }}<b v-if="cell(e.id, d)?.overtime_hours" class="absolute -top-0.5 end-0 rounded bg-accent-dark px-1 text-[9px] leading-[14px] text-white" dir="ltr">+{{ cell(e.id, d)!.overtime_hours }}</b></button>
            </td>
            <td class="border-t border-slate-100 px-2 text-center font-bold tabular-nums text-slate-800">{{ round(totals[e.id]!.overtime) || '' }}</td>
          </tr></tbody>
        </table>
      </div>
    </template>

    <template v-if="mine.length && (tab === 'report')">
      <div class="grid grid-cols-2 gap-3 md:grid-cols-4">
        <div class="stat-tile"><b class="text-2xl text-brand-navy">{{ team.length }}</b><p class="text-xs text-slate-500">{{ tx('موظف', 'workers') }}</p></div><div class="stat-tile"><b class="text-2xl text-brand-navy">{{ sum((t) => t.leave) }}</b><p class="text-xs text-slate-500">{{ tx('يوم إجازة', 'leave days') }}</p></div>
        <div class="stat-tile"><b class="text-2xl text-red-700">{{ sum((t) => t.absent) }}</b><p class="text-xs text-slate-500">{{ tx('يوم غياب', 'days absent') }}</p></div><div class="stat-tile"><b class="text-2xl text-brand-navy">{{ round(sum((t) => t.overtime)) }}</b><p class="text-xs text-slate-500">{{ tx('ساعة إضافي', 'overtime hours') }}</p></div>
      </div>
      <div class="surface-card table-scroll overflow-x-auto" :class="{ 'print:hidden': chosen }">
        <table class="w-full min-w-[720px] text-sm">
          <thead class="bg-slate-50 text-xs text-slate-600"><tr><th class="px-4 py-3 text-start">{{ tx('الموظف', 'Worker') }}</th><th v-for="k in usedKinds" :key="k.code" class="px-2 py-3">{{ kindName(k.code) }}</th><th class="px-2 py-3">{{ tx('إضافي', 'Overtime') }}</th><th class="px-2 py-3">{{ tx('مش متسجل', 'Missing') }}</th></tr></thead>
          <tbody class="divide-y divide-slate-100">
            <tr v-for="e in team" :key="e.id" :class="{ 'bg-brand-50': e.id === person }"><th class="px-4 py-2 text-start"><button type="button" class="text-start font-bold text-brand hover:underline" @click="person = person === e.id ? '' : e.id">{{ e.name }}</button><small class="block text-xs font-semibold text-slate-500"><span dir="ltr">{{ e.code }}</span>{{ e.job_title ? ` · ${e.job_title}` : '' }}</small></th><td v-for="k in usedKinds" :key="k.code" class="px-2 text-center tabular-nums" :class="k.group === 'absent' && totals[e.id]!.byKind[k.code] ? 'font-bold text-red-700' : 'text-slate-700'">{{ totals[e.id]!.byKind[k.code] ?? '–' }}</td><td class="px-2 text-center font-bold tabular-nums">{{ round(totals[e.id]!.overtime) || '–' }}</td><td class="px-2 text-center tabular-nums text-slate-500">{{ totals[e.id]!.missing || '–' }}</td></tr>
          </tbody>
        </table>
      </div>
      <article v-if="chosen" class="surface-card p-5">
        <h2 class="font-extrabold text-brand-navy">{{ tx('تقرير', 'Report of') }} {{ chosen.name }} <small class="font-semibold text-slate-500" dir="ltr">{{ chosen.code }}</small></h2>
        <ul class="mt-3 grid gap-x-8 sm:grid-cols-2 print:grid-cols-2">
          <li v-for="d in days.filter((x) => x <= today || cell(chosen!.id, x))" :key="d" class="flex items-center gap-2 border-b border-slate-100 py-1.5 text-sm"><span class="w-32 shrink-0 text-xs text-slate-600">{{ dayText(d) }}</span><span class="min-w-16 rounded px-2 py-0.5 text-center text-xs font-bold" :class="cell(chosen.id, d)?.kind ? tone(cell(chosen.id, d)!.kind) : 'text-slate-400'">{{ cell(chosen.id, d)?.kind ? kindName(cell(chosen.id, d)!.kind) : isRest(d) ? tx('راحة', 'off') : tx('مش متسجل', 'missing') }}</span>
            <input :value="cell(chosen.id, d)?.overtime_hours || ''" type="number" min="0" max="24" step="0.5" class="w-14 rounded border border-slate-200 px-1 py-0.5 text-center text-xs" dir="ltr" :placeholder="tx('إضافي', 'O.T.')" :aria-label="`${dayText(d)} ${tx('إضافي', 'overtime')}`" @change="setOvertime(chosen!, d, Number(($event.target as HTMLInputElement).value))" /><input :value="cell(chosen.id, d)?.note ?? ''" maxlength="300" class="min-w-0 flex-1 rounded border border-transparent px-1 py-0.5 text-xs hover:border-slate-300" :placeholder="tx('ملاحظة', 'Note')" :aria-label="`${dayText(d)} ${tx('ملاحظة', 'note')}`" @change="setNote(chosen!, d, ($event.target as HTMLInputElement).value)" /></li>
        </ul>
      </article>
    </template>
  </section>
</template>
