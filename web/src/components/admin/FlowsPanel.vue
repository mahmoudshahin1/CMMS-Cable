<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { ArrowDown, ArrowUp, Plus, Trash2 } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { fetchRoles, type FactoryRole } from '../../api/adminUsers'
import { fetchFlows, type FlowField, type FlowStep, type RequestFlow } from '../../api/requests'
import { useSave } from '../../lib/adminUi'
import { useLocaleStore } from '../../stores/locale'
import ChipPick from './ChipPick.vue'
import Notices from './Notices.vue'
import Toggle from './Toggle.vue'

// Draws a kind of request: who sends it, what it asks, and the steps it goes through.
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const flows = ref<RequestFlow[]>([])
const roles = ref<FactoryRole[]>([])
const people = ref<{ id: string; full_name: string }[]>([])
const flow = ref<RequestFlow | null>(null)
const unit = ref({ code: '', name: '', location: '' })
const STATUS = [['active', 'شغال للكل', 'Open to everyone'], ['trial', 'للأدمن بس', 'Admin only'], ['soon', 'قريباً', 'Coming soon'], ['hidden', 'مخفي', 'Hidden']] as const
const TARGET = [['machine', 'ماكينة أو قسم', 'A machine or department'], ['unit', 'حاجة من قائمة', 'An item from a list'], ['none', 'من غير', 'Nothing']] as const
const ACTORS = [['roles', 'أدوار معينة', 'Certain roles'], ['department_engineer', 'مهندس القسم', 'The department engineer'], ['section_workshop', 'ورشة القسم', 'The department workshop'], ['making_workshop', 'ورشة التصنيع', 'The making workshop'], ['requester', 'صاحب الطلب', 'Whoever sent it'], ['people', 'ناس بالاسم', 'Named people']] as const
const TYPES = [['text', 'سطر', 'Line'], ['long', 'كلام كتير', 'Long text'], ['number', 'رقم', 'Number'], ['date', 'تاريخ', 'Date'], ['choice', 'اختيار من قائمة', 'Choice']] as const
const roleOptions = computed(() => roles.value.filter((r) => r.code !== 'ADMIN').map((r) => ({ value: r.code, label: locale.locale === 'ar' ? r.name_ar : r.name_en })))
const asks = computed(() => flow.value?.steps.some((s) => s.asks_route) ?? false)

async function load() {
  const [f, r, p] = await Promise.all([fetchFlows(), fetchRoles(), supabase!.from('user_profiles').select('id, full_name').eq('is_active', true).order('full_name').limit(1000)])
  flows.value = f
  roles.value = r
  people.value = p.data ?? []
  if (flow.value?.id) open(f.find((x) => x.id === flow.value!.id) ?? null)
}
function open(f: RequestFlow | null) { flow.value = f ? (JSON.parse(JSON.stringify(f)) as RequestFlow) : null }
const newId = () => `s${Math.random().toString(36).slice(2, 10)}`
const newStep = (): FlowStep => ({ id: null, position: 0, code: newId(), name_ar: '', name_en: '', actor: 'roles', roles: [], people: [], route: null, asks_route: false, note_required: false, hours: null })
function create() { flow.value = { id: null, code: '', name_ar: '', name_en: '', icon: 'clipboard', status: 'trial', target: 'none', creator_roles: [], creator_workshop: false, fields: [], sort: 100, steps: [newStep()], units: [] } }
function move(i: number, by: number) { const s = flow.value!.steps; const [x] = s.splice(i, 1); s.splice(i + by, 0, x!) }
function addField() { flow.value!.fields.push({ key: `f${Math.random().toString(36).slice(2, 10)}`, ar: '', en: '', type: 'text', options: [], required: false, step: '' }) }
const optionsText = (f: FlowField) => (f.options ?? []).join('، ')
const setOptions = (f: FlowField, text: string) => { f.options = text.split(/[،,]/).map((x) => x.trim()).filter(Boolean) }
async function save() {
  const f = flow.value!
  if (f.steps.some((s) => s.actor === 'roles' && !s.roles.length) || f.steps.some((s) => s.actor === 'people' && !s.people.length)) { error.value = tx('في خطوة مش متحدد مين يعملها', 'One of the steps has nobody to do it'); return }
  const codes = f.steps.map((s) => s.code)
  const body = { ...f, units: undefined, fields: f.fields.filter((x) => x.ar.trim()).map((x) => ({ ...x, step: codes.includes(x.step) ? x.step : '' })) }
  let id = f.id
  if (await run(async () => { const { data, error: e } = await supabase!.rpc('rpc_admin_save_flow', { p_flow: body }); if (e) throw e; id = data as string }, tx('اتحفظ المسار', 'Path saved'))) {
    const text = notice.value
    flow.value!.id = id
    await run(load)
    notice.value = text
  }
}
async function removeFlow() {
  const f = flow.value!
  if (window.confirm(tx(`تمسح "${f.name_ar}" وكل خطواته؟`, `Delete "${f.name_en || f.name_ar}" and its steps?`)) && await run(() => supabase!.from('request_flows').delete().eq('id', f.id!), tx('اتمسح', 'Deleted'))) { flow.value = null; await run(load) }
}
const unitChange = (work: () => PromiseLike<unknown>) => run(work, tx('اتحفظ', 'Saved')).then(async (ok) => { if (ok) { flow.value!.units = (await fetchFlows()).find((x) => x.id === flow.value!.id)?.units ?? [] } })
onMounted(() => run(load))
</script>

<template>
  <div class="space-y-5">
    <Notices :error="error" :notice="notice" />
    <div class="flex flex-wrap items-center gap-2">
      <button v-for="f in flows" :key="f.id!" type="button" class="chip !px-4 !py-2 !text-sm" :class="{ 'is-on': flow?.id === f.id }" @click="open(f)">{{ locale.locale === 'ar' ? f.name_ar : f.name_en || f.name_ar }} <b>{{ tx(...(STATUS.find((s) => s[0] === f.status)!.slice(1) as [string, string])) }}</b></button>
      <button type="button" class="btn-outline" @click="create"><Plus :size="15" />{{ tx('نوع طلب جديد', 'New kind of request') }}</button>
    </div>
    <p v-if="!flow" class="surface-card p-8 text-center text-sm text-slate-500">{{ tx('اختار نوع طلب تعدّله، أو اعمل نوع جديد بخطواته.', 'Choose a kind of request to edit, or create a new one with its steps.') }}</p>

    <form v-else class="space-y-5" @submit.prevent="save">
      <section class="surface-card grid gap-4 p-5 sm:grid-cols-3">
        <label class="text-sm font-bold text-slate-700">{{ tx('اسم الطلب', 'Name') }}<input v-model="flow.name_ar" required minlength="2" maxlength="80" class="form-control mt-1" /></label>
        <label class="text-sm font-bold text-slate-700">{{ tx('بالإنجليزي', 'English name') }}<input v-model="flow.name_en" maxlength="80" class="form-control mt-1" dir="ltr" /></label>
        <label class="text-sm font-bold text-slate-700">{{ tx('حروف رقم الطلب', 'Letters of the number') }}<input v-model="flow.code" required pattern="[A-Za-z][A-Za-z0-9]{0,7}" maxlength="8" :disabled="Boolean(flow.id)" class="form-control mt-1 font-mono uppercase" dir="ltr" placeholder="WR" /><small class="mt-1 block font-normal text-slate-500" dir="ltr">{{ (flow.code || 'WR').toUpperCase() }}-001</small></label>
        <div class="text-sm font-bold text-slate-700 sm:col-span-3">{{ tx('مين يشوفه دلوقتي', 'Who sees it now') }}<div class="mt-2 flex flex-wrap gap-2"><button v-for="[v, ar, en] in STATUS" :key="v" type="button" class="chip" :class="{ 'is-on': flow.status === v }" :aria-pressed="flow.status === v" @click="flow.status = v">{{ tx(ar, en) }}</button></div></div>
        <label class="text-sm font-bold text-slate-700">{{ tx('الطلب على إيه', 'About') }}<select v-model="flow.target" class="form-control mt-1"><option v-for="[v, ar, en] in TARGET" :key="v" :value="v">{{ tx(ar, en) }}</option></select></label>
        <div class="text-sm font-bold text-slate-700 sm:col-span-2">{{ tx('مين يقدر يبعته (فاضي = الكل)', 'Who may send it (none = everyone)') }}<ChipPick v-model="flow.creator_roles" :options="roleOptions" class="mt-2" /><Toggle v-model="flow.creator_workshop" :label="tx('وفنيين ورش الأقسام، كل واحد لأقسام ورشته', 'And workshop technicians, each for the departments of their workshop')" /></div>
      </section>

      <section class="surface-card p-5">
        <h2 class="font-extrabold text-brand-navy">{{ tx('الخطوات بالترتيب', 'Steps in order') }}</h2>
        <ol class="mt-3 space-y-3">
          <li v-for="(s, i) in flow.steps" :key="s.code" class="rounded-xl border p-3" :class="s.route ? 'border-dashed border-slate-300 bg-slate-50 sm:ms-8' : 'border-slate-200'">
            <div class="flex flex-wrap items-center gap-2">
              <span class="grid h-8 w-8 shrink-0 place-items-center rounded-full bg-brand text-sm font-extrabold text-white">{{ i + 1 }}</span>
              <input v-model="s.name_ar" required minlength="2" maxlength="80" class="form-control !min-h-10 min-w-0 flex-1 !py-1.5 !text-sm" :placeholder="tx('اسم الخطوة', 'Step name')" /><input v-model="s.name_en" maxlength="80" class="form-control hidden !min-h-10 min-w-0 flex-1 !py-1.5 !text-sm md:block" dir="ltr" placeholder="English" />
              <button type="button" class="grid h-9 w-9 place-items-center rounded-lg hover:bg-slate-100 disabled:opacity-30" :disabled="i === 0" :aria-label="tx('فوق', 'Up')" @click="move(i, -1)"><ArrowUp :size="16" /></button><button type="button" class="grid h-9 w-9 place-items-center rounded-lg hover:bg-slate-100 disabled:opacity-30" :disabled="i === flow.steps.length - 1" :aria-label="tx('تحت', 'Down')" @click="move(i, 1)"><ArrowDown :size="16" /></button><button type="button" class="grid h-9 w-9 place-items-center rounded-lg text-red-600 hover:bg-red-50" :aria-label="tx('شيل الخطوة', 'Remove step')" @click="flow.steps.splice(i, 1)"><Trash2 :size="16" /></button>
            </div>
            <div class="mt-3 grid gap-3 sm:grid-cols-3">
              <label class="text-xs font-bold text-slate-600">{{ tx('مين يعملها', 'Done by') }}<select v-model="s.actor" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm"><option v-for="[v, ar, en] in ACTORS" :key="v" :value="v">{{ tx(ar, en) }}</option></select></label>
              <label class="text-xs font-bold text-slate-600">{{ tx('المهلة (ساعة)', 'Time allowed (hours)') }}<input v-model="s.hours" type="number" min="0.5" step="0.5" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm" dir="ltr" /></label>
              <label class="text-xs font-bold text-slate-600">{{ tx('للطلبات', 'For') }}<select v-model="s.route" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm" :disabled="!asks && !s.route"><option :value="null">{{ tx('كلها', 'All') }}</option><option value="inside">{{ tx('اللي جوه بس', 'Inside only') }}</option><option value="outside">{{ tx('اللي بره بس', 'Outside only') }}</option></select></label>
            </div>
            <ChipPick v-if="s.actor === 'roles'" v-model="s.roles" :options="roleOptions" class="mt-3" />
            <ChipPick v-if="s.actor === 'people'" v-model="s.people" :options="people.map((p) => ({ value: p.id, label: p.full_name }))" class="mt-3 max-h-40 overflow-auto" />
            <div class="mt-2 grid gap-x-8 sm:grid-cols-2"><Toggle v-model="s.asks_route" :label="tx('بيحدد هنا: جوه ولا بره؟', 'Decides here: inside or outside?')" /><Toggle v-model="s.note_required" :label="tx('لازم ملاحظة', 'A note is required')" /></div>
          </li>
        </ol>
        <button type="button" class="btn-outline mt-3" @click="flow.steps.push(newStep())"><Plus :size="15" />{{ tx('خطوة', 'Step') }}</button>
      </section>

      <section class="surface-card p-5">
        <h2 class="font-extrabold text-brand-navy">{{ tx('البيانات اللي بيسأل عنها', 'What it asks for') }}</h2>
        <p class="mt-1 text-xs text-slate-500">{{ tx('غير العنوان والوصف والصور، دول موجودين دايماً.', 'Besides the title, description and pictures, which are always there.') }}</p>
        <ul class="mt-3 space-y-2">
          <li v-for="(f, i) in flow.fields" :key="f.key" class="grid items-center gap-2 rounded-lg border border-slate-200 p-2 sm:grid-cols-2 xl:grid-cols-[1fr_1fr_9rem_12rem_auto_auto]">
            <input v-model="f.ar" class="form-control !min-h-10 !py-1.5 !text-sm" maxlength="80" :placeholder="tx('السؤال', 'Question in Arabic')" /><input v-model="f.en" class="form-control !min-h-10 !py-1.5 !text-sm" dir="ltr" maxlength="80" placeholder="English" />
            <select v-model="f.type" class="form-control !min-h-10 !py-1.5 !text-sm" :aria-label="tx('النوع', 'Type')"><option v-for="[v, ar, en] in TYPES" :key="v" :value="v">{{ tx(ar, en) }}</option></select>
            <select v-model="f.step" class="form-control !min-h-10 !py-1.5 !text-sm" :aria-label="tx('إمتى', 'When')"><option value="">{{ tx('وقت إرسال الطلب', 'When sending') }}</option><option v-for="s in flow.steps" :key="s.code" :value="s.code">{{ tx('مع خطوة', 'With') }}: {{ s.name_ar }}</option></select>
            <label class="inline-flex items-center gap-2 text-xs font-bold text-slate-600"><input v-model="f.required" type="checkbox" class="h-4 w-4" />{{ tx('لازم', 'Required') }}</label>
            <button type="button" class="grid h-9 w-9 place-items-center rounded-lg text-red-600 hover:bg-red-50" :aria-label="tx('شيل', 'Remove')" @click="flow.fields.splice(i, 1)"><Trash2 :size="16" /></button>
            <input v-if="f.type === 'choice'" :value="optionsText(f)" class="form-control !min-h-10 !py-1.5 !text-sm sm:col-span-full" :placeholder="tx('الاختيارات، بينهم فاصلة', 'Choices, separated by commas')" @change="setOptions(f, ($event.target as HTMLInputElement).value)" />
          </li>
        </ul>
        <button type="button" class="btn-outline mt-3" @click="addField"><Plus :size="15" />{{ tx('سؤال', 'Question') }}</button>
      </section>

      <div class="flex flex-wrap gap-2"><button class="btn-blue !px-6 !py-2.5" :disabled="busy">{{ busy ? tx('بيحفظ…', 'Saving…') : tx('حفظ المسار', 'Save the path') }}</button><button v-if="flow.id" type="button" class="btn-danger" :disabled="busy" @click="removeFlow"><Trash2 :size="15" />{{ tx('مسح النوع ده', 'Delete this kind') }}</button></div>
    </form>

    <section v-if="flow?.id && flow.target === 'unit'" class="surface-card p-5">
      <h2 class="font-extrabold text-brand-navy">{{ tx('القائمة اللي بيختار منها', 'Items to choose from') }}</h2>
      <form class="mt-3 grid gap-2 sm:grid-cols-[8rem_1fr_1fr_auto]" @submit.prevent="unitChange(() => supabase!.from('request_units').insert({ ...unit, flow_id: flow!.id })).then(() => { unit = { code: '', name: '', location: '' } })">
        <input v-model="unit.code" required maxlength="30" class="form-control !min-h-10 !py-1.5 !text-sm" dir="ltr" placeholder="FL-01" /><input v-model="unit.name" maxlength="80" class="form-control !min-h-10 !py-1.5 !text-sm" :placeholder="tx('الاسم', 'Name')" /><input v-model="unit.location" maxlength="80" class="form-control !min-h-10 !py-1.5 !text-sm" :placeholder="tx('المكان', 'Place')" /><button class="btn-blue" :disabled="busy"><Plus :size="15" />{{ tx('إضافة', 'Add') }}</button>
      </form>
      <ul class="mt-3 divide-y divide-slate-100 text-sm"><li v-for="u in flow.units" :key="u.id" class="flex items-center justify-between gap-3 py-2"><span :class="{ 'text-slate-400 line-through': !u.is_active }"><b dir="ltr">{{ u.code }}</b> {{ u.name }} <small class="text-slate-500">{{ u.location }}</small></span><button type="button" class="text-xs font-bold text-brand hover:underline" @click="unitChange(() => supabase!.from('request_units').update({ is_active: !u.is_active }).eq('id', u.id))">{{ u.is_active ? tx('إيقاف', 'Disable') : tx('تشغيل', 'Enable') }}</button></li></ul>
    </section>
  </div>
</template>
