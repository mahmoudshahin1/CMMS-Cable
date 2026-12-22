<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { RouterLink } from 'vue-router'
import { FlaskConical, Plus, Trash2, Upload } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { fetchDepartments, type FactoryDepartment } from '../../api/adminUsers'
import { useSave } from '../../lib/adminUi'
import { fetchEmployees, type Employee } from '../../lib/attendance'
import type { AttendanceSettings } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'
import Notices from './Notices.vue'

// How attendance works, and the list of workers it is recorded for.
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const settings = ref<AttendanceSettings>({ status: 'trial', month_start_day: 17, rest_days: [5], kinds: [] })
const employees = ref<Employee[]>([])
const departments = ref<FactoryDepartment[]>([])
const search = ref('')
const blank = () => ({ code: '', name: '', department: '', job_title: '' })
const draft = ref(blank())
const file = ref<HTMLInputElement | null>(null)
const DAYS = [[6, 'السبت', 'Sat'], [0, 'الأحد', 'Sun'], [1, 'الاتنين', 'Mon'], [2, 'التلات', 'Tue'], [3, 'الأربع', 'Wed'], [4, 'الخميس', 'Thu'], [5, 'الجمعة', 'Fri']] as const
const GROUPS = [['present', 'حضور', 'Present'], ['leave', 'إجازة', 'Leave'], ['rest', 'راحة', 'Rest'], ['absent', 'غياب', 'Absent']] as const
const deptName = (code: string) => { const d = departments.value.find((x) => x.code === code); return d ? (locale.locale === 'ar' ? d.name_ar : d.name_en) : code }
const shown = computed(() => { const q = search.value.trim().toLowerCase(); return employees.value.filter((e) => !q || `${e.code} ${e.name} ${deptName(e.department)}`.toLowerCase().includes(q)) })
const samples = computed(() => employees.value.some((e) => e.is_sample))

async function load() {
  const [s, e, d] = await Promise.all([supabase!.from('app_settings').select('value').eq('key', 'attendance').maybeSingle(), fetchEmployees(), fetchDepartments()])
  if (s.error) throw s.error
  if (s.data) settings.value = JSON.parse(s.data.value)
  employees.value = e
  departments.value = d
}
onMounted(() => run(load))
const reloadAfter = async (work: () => PromiseLike<unknown>, done: string) => { if (!(await run(work, done))) return false; const text = notice.value; await run(load); notice.value = text; return true }
const flipDay = (d: number) => { const r = settings.value.rest_days; settings.value.rest_days = r.includes(d) ? r.filter((x) => x !== d) : [...r, d] }
const addKind = () => settings.value.kinds.push({ code: `k${Math.random().toString(36).slice(2, 9)}`, ar: '', en: '', group: 'leave' })
const save = () => run(() => supabase!.from('app_settings').upsert({ key: 'attendance', value: JSON.stringify({ ...settings.value, month_start_day: Number(settings.value.month_start_day), kinds: settings.value.kinds.filter((k) => k.ar.trim()) }) }), tx('اتحفظ', 'Saved'))
async function add() { if (await reloadAfter(() => supabase!.from('employees').insert({ ...draft.value }), tx('اتضاف', 'Added'))) draft.value = { ...blank(), department: draft.value.department } }
const saveEmployee = (e: Employee) => run(() => supabase!.from('employees').update({ code: e.code, name: e.name, department: e.department, job_title: e.job_title, is_active: e.is_active }).eq('id', e.id), `${e.name}: ${tx('اتحفظ', 'saved')}`)
function remove(e: Employee) {
  if (window.confirm(tx(`تمسح ${e.name} وكل حضوره؟ لو ساب الشغل بس، اقفل "شغال" بدل المسح.`, `Delete ${e.name} and all their days? If they only left, untick "working" instead.`))) void reloadAfter(() => supabase!.from('employees').delete().eq('id', e.id), tx('اتمسح', 'Deleted'))
}
// Excel with columns: code, name, department, job (Arabic or English headings).
async function importFile(event: Event) {
  const input = event.target as HTMLInputElement
  const f = input.files?.[0]
  input.value = ''
  if (!f) return
  let count = 0
  await reloadAfter(async () => {
    const XLSX = await import('xlsx')
    const book = XLSX.read(await f.arrayBuffer(), { type: 'array' })
    const lines = XLSX.utils.sheet_to_json<Record<string, unknown>>(book.Sheets[book.SheetNames[0]!]!, { defval: '' })
    const of = (row: Record<string, unknown>, ...keys: string[]) => String(Object.entries(row).find(([k]) => keys.includes(k.trim().toLowerCase()))?.[1] ?? '').trim()
    const rows = lines.map((r, i) => {
      const dept = of(r, 'department', 'القسم')
      const match = departments.value.find((d) => [d.code, d.name_ar, d.name_en].some((x) => x?.toLowerCase() === dept.toLowerCase()))
      const row = { code: of(r, 'code', 'الكود', 'كود'), name: of(r, 'name', 'الاسم', 'اسم'), department: match?.code ?? '', job_title: of(r, 'job', 'الوظيفة', 'وظيفة') }
      if (!row.code || !row.name || !match) throw new Error(tx(`السطر ${i + 2}: محتاج كود واسم وقسم موجود (${dept || '—'})`, `Row ${i + 2}: needs a code, a name and an existing department (${dept || '—'})`))
      return row
    })
    if (!rows.length) throw new Error(tx('الملف فاضي', 'The file is empty'))
    const known = new Map(employees.value.map((e) => [e.code, e.id]))
    const fresh = rows.filter((r) => !known.has(r.code))
    if (fresh.length) { const { error: e } = await supabase!.from('employees').insert(fresh); if (e) throw e }
    for (const r of rows.filter((x) => known.has(x.code))) { const { error: e } = await supabase!.from('employees').update(r).eq('id', known.get(r.code)!); if (e) throw e }
    count = rows.length
  }, tx('اتضافوا من الملف', 'Imported'))
  if (count && !error.value) notice.value = tx(`${count} موظف من الملف`, `${count} workers from the file`)
}
</script>

<template>
  <div class="space-y-5">
    <Notices :error="error" :notice="notice" />
    <form class="surface-card space-y-5 p-5" @submit.prevent="save">
      <div class="flex flex-wrap items-center justify-between gap-3"><h2 class="font-extrabold text-brand-navy">{{ tx('إعدادات الحضور', 'Attendance settings') }}</h2><RouterLink to="/attendance" class="btn-outline">{{ tx('افتح صفحة الحضور', 'Open the attendance page') }}</RouterLink></div>
      <div class="text-sm font-bold text-slate-700">{{ tx('مين يشوف الصفحة', 'Who sees the page') }}
        <div class="mt-2 flex flex-wrap gap-2"><button v-for="[v, ar, en] in ([['trial', 'الأدمن بس (تجربة)', 'Admin only (trial)'], ['on', 'اللي معاه الصلاحية', 'Those with the permission'], ['off', 'مقفولة', 'Off']] as const)" :key="v" type="button" class="chip" :class="{ 'is-on': settings.status === v }" :aria-pressed="settings.status === v" @click="settings.status = v">{{ tx(ar, en) }}</button></div>
        <p v-if="settings.status === 'on'" class="mt-2 text-xs font-normal text-slate-500">{{ tx('افتح "يسجل حضور وإجازات وإضافي قسمه" للدور اللي عايزه من صفحة الصلاحيات. كل واحد بيشوف قسمه بس.', 'Allow "Record department attendance" for a role on the permissions page. Each sees their own department only.') }}</p></div>
      <div class="flex flex-wrap gap-6">
        <label class="text-sm font-bold text-slate-700">{{ tx('الشهر بيبدأ يوم', 'The month starts on day') }}<input v-model="settings.month_start_day" type="number" min="1" max="28" required class="form-control mt-1 !w-28" dir="ltr" /></label>
        <div class="text-sm font-bold text-slate-700">{{ tx('الراحة الأسبوعية', 'Weekly days off') }}<div class="mt-2 flex flex-wrap gap-1.5"><button v-for="[d, ar, en] in DAYS" :key="d" type="button" class="chip" :class="{ 'is-on': settings.rest_days.includes(d) }" :aria-pressed="settings.rest_days.includes(d)" @click="flipDay(d)">{{ tx(ar, en) }}</button></div></div>
      </div>
      <div class="text-sm font-bold text-slate-700">{{ tx('أنواع الأيام', 'Kinds of day') }}
        <ul class="mt-2 grid gap-2 lg:grid-cols-2"><li v-for="(k, i) in settings.kinds" :key="k.code" class="flex items-center gap-2"><input v-model="k.ar" class="form-control !min-h-10 !py-1.5 !text-sm" maxlength="40" :aria-label="tx('بالعربي', 'Arabic')" /><input v-model="k.en" class="form-control !min-h-10 !py-1.5 !text-sm" dir="ltr" maxlength="40" :aria-label="tx('بالإنجليزي', 'English')" /><select v-model="k.group" class="form-control !min-h-10 !w-28 shrink-0 !py-1.5 !text-xs" :aria-label="tx('بيتحسب', 'Counts as')"><option v-for="[v, ar, en] in GROUPS" :key="v" :value="v">{{ tx(ar, en) }}</option></select><button type="button" class="grid h-9 w-9 shrink-0 place-items-center rounded-lg text-red-600 hover:bg-red-50 disabled:opacity-30" :disabled="k.code === 'present'" :aria-label="tx('شيل', 'Remove')" @click="settings.kinds.splice(i, 1)"><Trash2 :size="16" /></button></li></ul></div>
      <div class="flex gap-2"><button class="btn-blue" :disabled="busy">{{ tx('حفظ', 'Save') }}</button><button type="button" class="btn-outline" @click="addKind"><Plus :size="15" />{{ tx('نوع جديد', 'Add a kind') }}</button></div>
    </form>

    <section class="surface-card p-5">
      <div class="flex flex-wrap items-center justify-between gap-3">
        <h2 class="font-extrabold text-brand-navy">{{ tx('الموظفين', 'Workers') }} <small class="font-semibold text-slate-500">({{ employees.length }})</small></h2>
        <div class="flex flex-wrap gap-2">
          <button type="button" class="btn-outline" :disabled="busy" @click="reloadAfter(() => supabase!.rpc('rpc_admin_attendance_samples', { p_add: !samples }), samples ? tx('اتشالت العينات', 'Samples removed') : tx('اتضاف 12 عامل عينة بشهر مليان', '12 sample workers added'))"><FlaskConical :size="15" />{{ samples ? tx('شيل بيانات العينة', 'Remove samples') : tx('حط بيانات عينة للعرض', 'Add sample data') }}</button>
          <button type="button" class="btn-outline" :disabled="busy" @click="file?.click()"><Upload :size="15" />{{ tx('من إكسيل', 'From Excel') }}</button><input ref="file" type="file" accept=".xlsx" class="hidden" @change="importFile" />
        </div>
      </div>
      <p class="mt-1 text-xs text-slate-500">{{ tx('أعمدة ملف الإكسيل: الكود، الاسم، القسم، الوظيفة.', 'Excel columns: code, name, department, job.') }}</p>
      <form class="mt-3 grid gap-2 sm:grid-cols-2 lg:grid-cols-[8rem_1fr_12rem_12rem_auto]" @submit.prevent="add">
        <input v-model="draft.code" required maxlength="30" class="form-control !min-h-10 !py-1.5 !text-sm" dir="ltr" :placeholder="tx('الكود', 'Code')" /><input v-model="draft.name" required minlength="2" maxlength="120" class="form-control !min-h-10 !py-1.5 !text-sm" :placeholder="tx('الاسم', 'Name')" />
        <select v-model="draft.department" required class="form-control !min-h-10 !py-1.5 !text-sm" :aria-label="tx('القسم', 'Department')"><option value="" disabled>{{ tx('القسم', 'Department') }}</option><option v-for="d in departments" :key="d.code" :value="d.code">{{ deptName(d.code) }}</option></select><input v-model="draft.job_title" maxlength="80" class="form-control !min-h-10 !py-1.5 !text-sm" :placeholder="tx('الوظيفة', 'Job')" /><button class="btn-blue justify-center" :disabled="busy"><Plus :size="15" />{{ tx('إضافة', 'Add') }}</button>
      </form>
      <input v-if="employees.length > 8" v-model="search" type="search" class="form-control mt-4 !min-h-10 max-w-sm !py-1.5 !text-sm" :placeholder="tx('بحث بالاسم أو الكود أو القسم', 'Search')" />
      <ul class="mt-3 divide-y divide-slate-100">
        <li v-for="e in shown" :key="e.id" class="grid items-center gap-2 py-2 sm:grid-cols-2 lg:grid-cols-[8rem_1fr_12rem_12rem_6rem_auto]">
          <input v-model="e.code" class="form-control !min-h-9 !py-1 !text-sm" dir="ltr" maxlength="30" :aria-label="tx('الكود', 'Code')" @change="saveEmployee(e)" /><input v-model="e.name" class="form-control !min-h-9 !py-1 !text-sm" maxlength="120" :aria-label="tx('الاسم', 'Name')" @change="saveEmployee(e)" />
          <select v-model="e.department" class="form-control !min-h-9 !py-1 !text-sm" :aria-label="tx('القسم', 'Department')" @change="saveEmployee(e)"><option v-for="d in departments" :key="d.code" :value="d.code">{{ deptName(d.code) }}</option></select><input v-model="e.job_title" class="form-control !min-h-9 !py-1 !text-sm" maxlength="80" :aria-label="tx('الوظيفة', 'Job')" @change="saveEmployee(e)" />
          <label class="inline-flex items-center gap-2 text-xs font-bold text-slate-600"><input v-model="e.is_active" type="checkbox" class="h-4 w-4" @change="saveEmployee(e)" />{{ tx('شغال', 'Working') }}</label><button type="button" class="grid h-9 w-9 place-items-center rounded-lg text-red-600 hover:bg-red-50" :aria-label="`${tx('امسح', 'Delete')} ${e.name}`" @click="remove(e)"><Trash2 :size="16" /></button>
        </li>
      </ul>
    </section>
  </div>
</template>
