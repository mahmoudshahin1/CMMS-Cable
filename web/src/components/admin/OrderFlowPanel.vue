<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { ArrowDown, Plus, ShieldCheck, Trash2 } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { fetchDepartments, fetchRoles, type FactoryDepartment, type FactoryRole } from '../../api/adminUsers'
import { useSave } from '../../lib/adminUi'
import { DUE_HOURS_DEFAULTS, ORDER_FLOW_DEFAULTS, type OrderFlow } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'
import ChipPick from './ChipPick.vue'
import Notices from './Notices.vue'
import Toggle from './Toggle.vue'

// The path a breakdown report follows: the names of its steps, what each one insists
// on, approvals the admin adds between them, and how long each priority has.
type Approval = { id: string | null; name_ar: string; name_en: string; before_status: string; roles: string[]; order_types: string[]; breakdown_types: string[]; priorities: string[]; departments: string[]; note_required: boolean; is_active: boolean }
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const flow = reactive<OrderFlow>({ ...ORDER_FLOW_DEFAULTS })
const due = reactive({ ...DUE_HOURS_DEFAULTS })
const approvals = ref<Approval[]>([])
const editing = ref<Approval | null>(null)
const roles = ref<FactoryRole[]>([])
const departments = ref<FactoryDepartment[]>([])
const STEPS = [
  ['open', 'اتبلّغ', 'Reported'], ['assigned', 'الصيانة شافته', 'Seen'], ['inProgress', 'شغالين', 'In work'], ['completed', 'اتصلح', 'Repaired'], ['verifiedClosed', 'اتقفل', 'Closed'],
] as const
const PRIORITIES = [['critical', 'حرجة', 'Critical'], ['high', 'عالية', 'High'], ['medium', 'متوسطة', 'Medium'], ['low', 'منخفضة', 'Low']] as const
const BEFORE = [['assigned', 'قبل ما يتحدد فني', 'Before assigning'], ['inProgress', 'قبل ما يبدأ التصليح', 'Before the repair starts'], ['completed', 'قبل ما يتسجل إنه اتصلح', 'Before it is marked repaired'], ['verifiedClosed', 'قبل ما يتقفل', 'Before closing']] as const
const TYPES = [['mechanical', 'ميكانيكا', 'Mechanical'], ['electrical', 'كهرباء', 'Electrical'], ['mechanical_electrical', 'الاتنين', 'Both']] as const
const pick = (list: readonly (readonly [string, string, string])[]) => list.map(([value, ar, en]) => ({ value, label: tx(ar, en) }))
const roleOptions = computed(() => roles.value.filter((r) => r.code !== 'ADMIN').map((r) => ({ value: r.code, label: locale.locale === 'ar' ? r.name_ar : r.name_en })))
const deptOptions = computed(() => departments.value.map((d) => ({ value: d.code, label: locale.locale === 'ar' ? d.name_ar : d.name_en })))
const named = (options: { value: string; label: string }[], values: string[]) => options.filter((o) => values.includes(o.value)).map((o) => o.label).join('، ')
const before = (status: string) => approvals.value.filter((a) => a.before_status === status)
function stepName(status: string, lang: 'ar' | 'en') {
  return computed({ get: () => flow.names[status]?.[lang] ?? '', set: (v: string) => { flow.names = { ...flow.names, [status]: { ...flow.names[status], [lang]: v } } } })
}
const nameModels = Object.fromEntries(STEPS.map(([s]) => [s, { ar: stepName(s, 'ar'), en: stepName(s, 'en') }]))

async function load() {
  const [s, a, r, d] = await Promise.all([
    supabase!.from('app_settings').select('key, value').in('key', ['order_flow', 'due_hours']), supabase!.from('order_approval_steps').select('*').order('sort').order('created_at'), fetchRoles(), fetchDepartments(),
  ])
  if (s.error) throw s.error
  if (a.error) throw a.error
  for (const row of s.data ?? []) Object.assign(row.key === 'order_flow' ? flow : due, JSON.parse(row.value))
  approvals.value = a.data as Approval[]
  roles.value = r
  departments.value = d
}
onMounted(() => run(load))
const save = () => run(() => supabase!.from('app_settings').upsert([
  { key: 'order_flow', value: JSON.stringify({ ...flow, auto_close_hours: Number(flow.auto_close_hours) || 0 }) },
  { key: 'due_hours', value: JSON.stringify(Object.fromEntries(Object.entries(due).map(([k, v]) => [k, Number(v)]))) },
]), tx('اتحفظ، وشغال من دلوقتي', 'Saved and in effect'))
const blank = (): Approval => ({ id: null, name_ar: '', name_en: '', before_status: 'verifiedClosed', roles: [], order_types: [], breakdown_types: [], priorities: [], departments: [], note_required: false, is_active: true })
async function saveApproval() {
  const a = editing.value
  if (!a) return
  if (!a.roles.length) { error.value = tx('اختار مين اللي هيوافق', 'Choose who approves'); return }
  const { id, ...row } = a
  if (await run(() => id ? supabase!.from('order_approval_steps').update(row).eq('id', id) : supabase!.from('order_approval_steps').insert(row), tx('اتحفظت الخطوة', 'Step saved'))) { editing.value = null; await run(load) }
}
async function removeApproval(a: Approval) {
  if (window.confirm(tx(`تشيل خطوة "${a.name_ar}"؟ البلاغات الواقفة عليها هتكمل من غيرها.`, `Remove "${a.name_ar}"? Orders waiting on it will go on without it.`))
    && await run(() => supabase!.from('order_approval_steps').delete().eq('id', a.id!), tx('اتشالت', 'Removed'))) await run(load)
}
</script>

<template>
  <div class="space-y-5">
    <Notices :error="error" :notice="notice" />
    <section class="surface-card p-5">
      <div class="flex flex-wrap items-start justify-between gap-3">
        <div><h2 class="font-extrabold text-brand-navy">{{ tx('خطوات البلاغ', 'Steps of a report') }}</h2><p class="mt-1 text-xs text-slate-500">{{ tx('غيّر اسم أي خطوة زي ما تحب، أو ضيف موافقة بينها. الاسم الفاضي = الاسم الأصلي.', 'Rename any step or add an approval between them. Empty = the original name.') }}</p></div>
        <button type="button" class="btn-outline" @click="editing = blank()"><Plus :size="15" />{{ tx('خطوة موافقة جديدة', 'Add an approval step') }}</button>
      </div>
      <ol class="mt-4">
        <li v-for="([status, ar, en], i) in STEPS" :key="status">
          <div v-for="a in before(status)" :key="a.id!" class="ms-4 border-s-2 border-slate-200 py-2 ps-6">
            <div class="flex flex-wrap items-center gap-3 rounded-lg border border-accent/40 bg-accent-50 px-3 py-2" :class="{ 'opacity-50': !a.is_active }">
              <ShieldCheck :size="18" class="shrink-0 text-accent-dark" />
              <span class="min-w-0 flex-1"><b class="block text-sm text-slate-900">{{ a.name_ar }}<small v-if="!a.is_active"> ({{ tx('مقفولة', 'off') }})</small></b><small class="block text-xs text-slate-600">{{ named(roleOptions, a.roles) }}{{ a.departments.length ? ` · ${named(deptOptions, a.departments)}` : '' }}{{ a.breakdown_types.length ? ` · ${named(pick(TYPES), a.breakdown_types)}` : '' }}{{ a.priorities.length ? ` · ${named(pick(PRIORITIES), a.priorities)}` : '' }}</small></span>
              <button type="button" class="text-xs font-bold text-brand hover:underline" @click="editing = { ...a }">{{ tx('تعديل', 'Edit') }}</button><button type="button" class="text-red-600" :aria-label="`${tx('شيل', 'Remove')} ${a.name_ar}`" @click="removeApproval(a)"><Trash2 :size="16" /></button>
            </div>
          </div>
          <div class="flex items-center gap-3">
            <span class="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-brand text-sm font-extrabold text-white">{{ i + 1 }}</span>
            <input v-model="nameModels[status].ar.value" class="form-control !min-h-10 !py-1.5 !text-sm" maxlength="40" :placeholder="ar" :aria-label="`${ar} (عربي)`" /><input v-model="nameModels[status].en.value" class="form-control !min-h-10 !py-1.5 !text-sm" dir="ltr" maxlength="40" :placeholder="en" :aria-label="`${en} (English)`" />
          </div>
          <ArrowDown v-if="i < STEPS.length - 1" :size="16" class="my-1.5 ms-2.5 text-slate-300" />
        </li>
      </ol>
    </section>

    <form v-if="editing" class="surface-card space-y-4 border-brand p-5" @submit.prevent="saveApproval">
      <h2 class="font-extrabold text-brand-navy">{{ editing.id ? tx('تعديل الخطوة', 'Edit step') : tx('خطوة موافقة جديدة', 'New approval step') }}</h2>
      <div class="grid gap-3 sm:grid-cols-3">
        <label class="text-sm font-bold text-slate-700">{{ tx('اسم الخطوة', 'Name') }}<input v-model="editing.name_ar" required minlength="2" maxlength="80" class="form-control mt-1" :placeholder="tx('موافقة مهندس الإنتاج', 'Arabic name')" /></label>
        <label class="text-sm font-bold text-slate-700">{{ tx('بالإنجليزي (اختياري)', 'English (optional)') }}<input v-model="editing.name_en" maxlength="80" class="form-control mt-1" dir="ltr" /></label>
        <label class="text-sm font-bold text-slate-700">{{ tx('إمتى؟', 'When?') }}<select v-model="editing.before_status" class="form-control mt-1"><option v-for="[v, ar, en] in BEFORE" :key="v" :value="v">{{ tx(ar, en) }}</option></select></label>
      </div>
      <div class="text-sm font-bold text-slate-700">{{ tx('مين يوافق؟', 'Who approves?') }}<ChipPick v-model="editing.roles" :options="roleOptions" class="mt-2" /></div>
      <div class="grid gap-4 lg:grid-cols-3">
        <div class="text-sm font-bold text-slate-700">{{ tx('نوع العطل (فاضي = الكل)', 'Breakdown type (none = all)') }}<ChipPick v-model="editing.breakdown_types" :options="pick(TYPES)" class="mt-2" /></div>
        <div class="text-sm font-bold text-slate-700">{{ tx('الأولوية (فاضي = الكل)', 'Priority (none = all)') }}<ChipPick v-model="editing.priorities" :options="pick(PRIORITIES)" class="mt-2" /></div>
        <div class="text-sm font-bold text-slate-700">{{ tx('الأقسام (فاضي = الكل)', 'Departments (none = all)') }}<ChipPick v-model="editing.departments" :options="deptOptions" class="mt-2" /></div>
      </div>
      <div class="max-w-md divide-y divide-slate-100"><Toggle v-model="editing.note_required" :label="tx('لازم يكتب ملاحظة', 'A note is required')" /><Toggle v-model="editing.is_active" :label="tx('الخطوة شغالة', 'The step is on')" /></div>
      <div class="flex gap-2"><button class="btn-blue" :disabled="busy">{{ tx('حفظ الخطوة', 'Save step') }}</button><button type="button" class="btn-outline" @click="editing = null">{{ tx('إلغاء', 'Cancel') }}</button></div>
    </form>

    <form class="space-y-5" @submit.prevent="save">
      <div class="grid items-start gap-5 lg:grid-cols-2">
        <section class="surface-card divide-y divide-slate-100 px-5 py-2">
          <Toggle v-model="flow.require_root_cause" :label="tx('لازم سبب العطل', 'Cause is required')" :hint="tx('الفني يكتبه قبل ما يقفل التصليح', 'Written before finishing the repair')" />
          <Toggle v-model="flow.require_failure_code" :label="tx('لازم كود العطل', 'Failure code is required')" />
          <Toggle v-model="flow.require_photo" :label="tx('لازم صورة قبل ما يخلص', 'A photo is required before finishing')" />
          <Toggle v-model="flow.reviewer_must_differ" :label="tx('اللي صلّح ميقفلش بلاغه', 'Whoever repaired cannot close it')" />
          <Toggle v-model="flow.allow_pending_parts" :label="tx('خطوة انتظار قطع الغيار', 'Waiting-for-parts step')" />
        </section>
        <section class="surface-card space-y-4 p-5">
          <div class="text-sm font-bold text-slate-700">{{ tx('تأكيد الإنتاج بعد التصليح', 'Production test after the repair') }}
            <div class="mt-2 flex flex-wrap gap-2"><button v-for="[v, ar, en] in ([['off', 'من غيرها', 'None'], ['optional', 'اختياري', 'Optional'], ['required', 'لازم قبل القفل', 'Required to close']] as const)" :key="v" type="button" class="chip" :class="{ 'is-on': flow.test_run === v }" :aria-pressed="flow.test_run === v" @click="flow.test_run = v">{{ tx(ar, en) }}</button></div></div>
          <label class="block text-sm font-bold text-slate-700">{{ tx('يتقفل لوحده بعد كام ساعة من التصليح', 'Close by itself after hours') }}<input v-model="flow.auto_close_hours" type="number" min="0" max="9999" step="1" class="form-control mt-1 !w-32" dir="ltr" /><small class="mt-1 block font-normal text-slate-500">{{ tx('صفر = لازم حد يقفله بإيده', '0 = somebody must close it') }}</small></label>
          <div class="text-sm font-bold text-slate-700">{{ tx('المهلة لكل أولوية (ساعة)', 'Time allowed per priority (hours)') }}
            <div class="mt-2 grid grid-cols-2 gap-3 sm:grid-cols-4"><label v-for="[v, ar, en] in PRIORITIES" :key="v" class="text-xs font-semibold text-slate-600">{{ tx(ar, en) }}<input v-model="due[v]" type="number" min="0.25" max="8760" step="0.25" required class="form-control mt-1 !min-h-10 !py-1.5" dir="ltr" /></label></div></div>
        </section>
      </div>
      <button class="btn-blue !px-6 !py-2.5" :disabled="busy">{{ busy ? tx('بيحفظ…', 'Saving…') : tx('حفظ مسار البلاغ', 'Save the path') }}</button>
    </form>
  </div>
</template>
