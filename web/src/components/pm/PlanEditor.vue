<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { ArrowDown, ArrowUp, ClipboardPaste, Plus, Trash2, X } from 'lucide-vue-next'
import type { EveryUnit, Plan, PlanItem } from '../../api/pm'
import { savePlan } from '../../api/pm'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import { everyText, readChecks, startersChecks, type Starter } from '../../lib/pmPlans'
import { departmentLabel, fetchTechnicians, priorityInfo, workOrderPriorities, type Technician } from '../../lib/workOrders'
import { useConfigStore } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'
import ChipPick from '../admin/ChipPick.vue'
import Notices from '../admin/Notices.vue'
import Toggle from '../admin/Toggle.vue'

// One page for the whole plan: what and where, how often, the checks, and what it needs.
// `plan` to change one, `copy` to start from one, `starter` to start from a ready list.
const props = defineProps<{ plan?: Plan | null; copy?: boolean; starter?: Starter | null; today: string }>()
const emit = defineEmits<{ close: []; saved: [] }>()
const locale = useLocaleStore()
const config = useConfigStore()
const { busy, error, run, tx } = useSave()
const ar = computed(() => locale.locale === 'ar')

type Machine = { id: string; code: string; department: string }
type PartRow = { id: string; part_code: string; name: string }
const machines = ref<Machine[]>([])
const people = ref<Technician[]>([])
const parts = ref<PartRow[]>([])
const p = props.plan
const s = props.starter
const form = ref({
  id: p && !props.copy ? p.id : '', name: p ? (props.copy ? `${p.name_ar} (${tx('نسخة', 'copy')})` : p.name_ar) : s ? tx(`فحص ${s.ar}`, `${s.en} check`) : '',
  department: p?.department ?? '', machine_ids: p && !props.copy ? [...p.machine_ids] : ([] as string[]),
  every_count: (p ? p.every_count : s?.every[0] ?? 1) as number | '' | null, every_unit: (p?.every_unit ?? s?.every[1] ?? 'week') as EveryUnit, run_hours: (p?.run_hours ?? '') as number | '',
  starts_on: p && !props.copy ? p.starts_on : props.today, from_completion: p?.from_completion ?? true, lead_days: p?.lead_days ?? 2, priority: p?.priority ?? 'medium', minutes: (p?.minutes ?? '') as number | '',
  technician_id: p?.technician_id ?? '', instructions: p?.instructions ?? '', needs_stop: p?.needs_stop ?? false, follow_up: p?.follow_up ?? true, is_active: p?.is_active ?? true,
})
const items = ref<PlanItem[]>(p ? p.items.map((i) => ({ ...i, id: props.copy ? undefined : i.id })) : s ? startersChecks(s) : [])
const needs = ref<{ id: string; quantity: number }[]>(p?.parts.map((x) => ({ id: x.id, quantity: Number(x.quantity) })) ?? [])
const fresh = ref('')
const paste = ref<string | null>(null)
const more = ref(Boolean(p && (p.technician_id || p.instructions || p.parts.length)))

const departments = computed(() => [...new Set(machines.value.map((m) => m.department))].sort())
const here = computed(() => machines.value.filter((m) => m.department === form.value.department))
const every = computed(() => everyText({ every_count: Number(form.value.every_count) || null, every_unit: form.value.every_unit, run_hours: Number(form.value.run_hours) || null }, ar.value))
const partName = (id: string) => { const x = parts.value.find((y) => y.id === id); return x ? `${x.part_code} - ${x.name}` : p?.parts.find((y) => y.id === id)?.name ?? '' }

onMounted(() => run(async () => {
  const [m, t, sp] = await Promise.all([
    supabase!.from('machines').select('id, code, department').order('code'), fetchTechnicians(config.workerRoles),
    supabase!.from('spare_parts').select('id, part_code, name').eq('is_active', true).order('part_code').limit(5000),
  ])
  if (m.error) throw m.error
  machines.value = m.data as Machine[]
  people.value = t
  parts.value = (sp.data ?? []) as PartRow[]
  if (!form.value.department) form.value.department = departments.value[0] ?? ''
}))

function addCheck() {
  if (!fresh.value.trim()) return
  items.value.push(...readChecks(fresh.value))
  fresh.value = ''
}
function addPasted() { items.value.push(...readChecks(paste.value ?? '')); paste.value = null }
function move(i: number, by: number) { const [x] = items.value.splice(i, 1); items.value.splice(i + by, 0, x!) }
function setType(i: PlanItem) { i.type = i.type === 'numeric' ? 'pass_fail' : 'numeric'; if (i.type === 'pass_fail') Object.assign(i, { min: null, max: null, unit: null }) }
async function submit() {
  addCheck()
  const f = form.value
  const clean = (v: number | '' | null) => (v === '' ? null : v)
  if (await run(() => savePlan({ ...f, id: f.id || null, every_count: clean(f.every_count), run_hours: clean(f.run_hours), minutes: clean(f.minutes), technician_id: f.technician_id || null,
    items: items.value.map((i) => ({ ...i, min: clean(i.min), max: clean(i.max) })), parts: needs.value.filter((n) => n.id && n.quantity > 0) }))) emit('saved')
}
</script>

<template>
  <Teleport to="body"><div :dir="locale.direction" class="fixed inset-0 z-50 flex justify-end bg-slate-950/40" @click.self="emit('close')" @keydown.esc="emit('close')">
    <form class="flex h-full w-full max-w-2xl flex-col bg-slate-50 shadow-2xl" role="dialog" aria-modal="true" :aria-label="tx('خطة صيانة', 'Plan')" @submit.prevent="submit">
      <header class="flex items-center justify-between border-b border-slate-200 bg-white px-5 py-4"><div><h2 class="text-lg font-extrabold text-brand-navy">{{ form.id ? tx('تعديل الخطة', 'Edit plan') : tx('خطة جديدة', 'New plan') }}</h2><p class="text-xs font-semibold text-slate-500">{{ every }} · {{ items.length }} {{ tx('بند', 'checks') }}</p></div><button type="button" class="rounded-lg p-1.5 text-slate-500 hover:bg-slate-100" :aria-label="tx('قفل', 'Close')" @click="emit('close')"><X :size="20" /></button></header>

      <div class="flex-1 space-y-4 overflow-y-auto p-5">
        <section class="surface-card space-y-3 p-4">
          <label class="lbl">{{ tx('اسم الخطة', 'Plan name') }}<input v-model="form.name" required minlength="2" maxlength="160" class="form-control mt-1" /></label>
          <label class="lbl">{{ tx('القسم', 'Department') }}<select v-model="form.department" required class="form-control mt-1" @change="form.machine_ids = []"><option v-for="d in departments" :key="d" :value="d">{{ departmentLabel(d, locale.locale) }}</option></select></label>
          <div><p class="lbl mb-1.5">{{ form.machine_ids.length ? tx(`${form.machine_ids.length} ماكينة متحددة`, `${form.machine_ids.length} machines chosen`) : tx(`كل ماكينات القسم (${here.length})، وأي ماكينة تتضاف بعد كده`, `Every machine of the department (${here.length}), and any added later`) }}</p><ChipPick v-model="form.machine_ids" :options="here.map((m) => ({ value: m.id, label: m.code }))" :label="tx('الماكينات', 'Machines')" /></div>
        </section>

        <section class="surface-card space-y-3 p-4"><h3 class="font-extrabold text-brand-navy">{{ tx('كل قد إيه؟', 'How often?') }}</h3>
          <div class="grid grid-cols-2 gap-3 sm:grid-cols-4">
            <label class="lbl">{{ tx('كل', 'Every') }}<input v-model.number="form.every_count" type="number" min="1" max="1000" step="1" :required="!form.run_hours" class="form-control mt-1" dir="ltr" /></label>
            <label class="lbl">&nbsp;<select v-model="form.every_unit" class="form-control mt-1" :aria-label="tx('الوحدة', 'Unit')"><option value="day">{{ tx('يوم', 'days') }}</option><option value="week">{{ tx('أسبوع', 'weeks') }}</option><option value="month">{{ tx('شهر', 'months') }}</option></select></label>
            <label class="lbl">{{ tx('أو كل (ساعة تشغيل)', 'Or running hours') }}<input v-model.number="form.run_hours" type="number" min="1" max="100000" step="1" class="form-control mt-1" dir="ltr" placeholder="—" /></label>
            <label class="lbl">{{ tx('أول مرة', 'First time') }}<input v-model="form.starts_on" type="date" required class="form-control mt-1" /></label>
          </div>
          <p v-if="form.run_hours" class="text-xs text-slate-500">{{ tx('ساعات التشغيل بتتحسب لوحدها: الوقت ناقص الأعطال والتوقفات المسجلة. اللي ييجي الأول يشغّل الأمر.', 'Running hours are counted for you: time minus recorded stops. Whichever comes first makes the order.') }}</p>
          <div class="grid gap-2 sm:grid-cols-2"><label v-for="[v, a, e] in ([[true, 'من يوم ما الشغل يخلص فعلاً', 'From the day it is really done'], [false, 'مواعيد ثابتة حتى لو اتأخر', 'Fixed dates, even when late']] as const)" :key="String(v)" class="flex cursor-pointer items-center gap-2 rounded-xl border p-3 text-sm font-semibold" :class="form.from_completion === v ? 'border-brand bg-brand-50' : 'border-slate-200'"><input v-model="form.from_completion" type="radio" :value="v" />{{ tx(a, e) }}</label></div>
          <label class="flex flex-wrap items-center gap-2 text-sm font-bold text-slate-600">{{ tx('اعمل الأمر قبل الميعاد بـ', 'Make the order') }}<input v-model.number="form.lead_days" type="number" min="0" max="60" required class="form-control !min-h-9 !w-20 !py-1" dir="ltr" />{{ tx('يوم', 'days early') }}</label>
        </section>

        <section class="surface-card space-y-2 p-4"><div class="flex items-center justify-between"><h3 class="font-extrabold text-brand-navy">{{ tx('الفني يراجع إيه؟', 'What is checked?') }}</h3><button type="button" class="inline-flex items-center gap-1 text-xs font-bold text-brand hover:underline" @click="paste = paste === null ? '' : null"><ClipboardPaste :size="14" />{{ tx('الصق قايمة', 'Paste a list') }}</button></div>
          <div v-if="paste !== null" class="space-y-2 rounded-xl bg-slate-50 p-3"><textarea v-model="paste" rows="5" class="form-control" :placeholder="tx('كل بند في سطر. مثال: حرارة الموتور 20-80 C', 'One check per line. Example: Motor temperature 20-80 C')"></textarea><button type="button" class="btn-blue" :disabled="!paste.trim()" @click="addPasted">{{ tx('ضيفهم', 'Add them') }}</button></div>
          <ul class="divide-y divide-slate-100"><li v-for="(i, n) in items" :key="n" class="flex flex-wrap items-center gap-2 py-2">
            <span class="w-5 text-center text-xs font-bold text-slate-400">{{ n + 1 }}</span><input v-model="i.label" required maxlength="200" class="form-control !min-h-9 min-w-40 flex-1 !py-1.5 !text-sm" :aria-label="tx('البند', 'Check')" />
            <button type="button" class="chip !min-h-8" :title="tx('اضغط عشان تغيّر النوع', 'Press to change the kind')" @click="setType(i)">{{ i.type === 'numeric' ? tx('رقم', 'Number') : tx('سليم / لأ', 'OK / not') }}</button>
            <template v-if="i.type === 'numeric'"><input v-model.number="i.min" type="number" step="any" required class="form-control !min-h-9 !w-20 !py-1.5 !text-sm" dir="ltr" :placeholder="tx('من', 'min')" :aria-label="tx('أقل', 'Lowest')" /><input v-model.number="i.max" type="number" step="any" required class="form-control !min-h-9 !w-20 !py-1.5 !text-sm" dir="ltr" :placeholder="tx('لـ', 'max')" :aria-label="tx('أكبر', 'Highest')" /><input v-model="i.unit" maxlength="12" class="form-control !min-h-9 !w-16 !py-1.5 !text-sm" dir="ltr" placeholder="°C" :aria-label="tx('الوحدة', 'Unit')" /></template>
            <label class="inline-flex items-center gap-1 text-xs font-semibold text-slate-600"><input v-model="i.required" type="checkbox" class="h-4 w-4" />{{ tx('لازم', 'Required') }}</label>
            <span class="flex"><button type="button" class="p-1 text-slate-500 disabled:opacity-25" :disabled="n === 0" :aria-label="tx('لفوق', 'Up')" @click="move(n, -1)"><ArrowUp :size="15" /></button><button type="button" class="p-1 text-slate-500 disabled:opacity-25" :disabled="n === items.length - 1" :aria-label="tx('لتحت', 'Down')" @click="move(n, 1)"><ArrowDown :size="15" /></button><button type="button" class="p-1 text-red-600" :aria-label="tx('شيل', 'Remove')" @click="items.splice(n, 1)"><Trash2 :size="15" /></button></span>
          </li></ul>
          <div class="flex gap-2"><input v-model="fresh" class="form-control !min-h-10 !py-2" :placeholder="tx('اكتب بند واضغط Enter', 'Type a check and press Enter')" @keydown.enter.prevent="addCheck" /><button type="button" class="btn-outline" :aria-label="tx('ضيف البند', 'Add')" @click="addCheck"><Plus :size="16" /></button></div>
          <Toggle v-model="form.follow_up" :label="tx('لو بند طلع مش سليم افتح أمر تصليح لوحده', 'Open a repair order when a check fails')" />
        </section>

        <section class="surface-card p-4"><button type="button" class="flex w-full items-center justify-between font-extrabold text-brand-navy" :aria-expanded="more" @click="more = !more">{{ tx('الفني، القطع، والتعليمات', 'Technician, parts and instructions') }}<span class="text-xs text-brand">{{ more ? tx('إخفاء', 'Hide') : tx('اختياري', 'Optional') }}</span></button>
          <div v-if="more" class="mt-3 space-y-3">
            <div class="grid gap-3 sm:grid-cols-3"><label class="lbl">{{ tx('يتوزع لوحده على', 'Given to') }}<select v-model="form.technician_id" class="form-control mt-1"><option value="">{{ tx('المشرف يحدد', 'The supervisor decides') }}</option><option v-for="t in people" :key="t.id" :value="t.id">{{ t.full_name }}</option></select></label><label class="lbl">{{ tx('الوقت المتوقع (دقيقة)', 'Expected minutes') }}<input v-model.number="form.minutes" type="number" min="1" max="10000" class="form-control mt-1" dir="ltr" /></label><label class="lbl">{{ tx('الأولوية', 'Priority') }}<select v-model="form.priority" class="form-control mt-1"><option v-for="x in workOrderPriorities" :key="x.value" :value="x.value">{{ priorityInfo(x.value, locale.locale).label }}</option></select></label></div>
            <div><p class="lbl mb-1">{{ tx('قطع بتتغير كل مرة', 'Parts used every time') }}</p><div v-for="(n, k) in needs" :key="k" class="mb-2 flex items-center gap-2 text-sm"><span class="flex-1 truncate">{{ partName(n.id) }}</span><input v-model.number="n.quantity" type="number" min="0.01" step="any" required class="form-control !min-h-9 !w-20 !py-1" dir="ltr" :aria-label="tx('الكمية', 'Quantity')" /><button type="button" class="text-red-600" :aria-label="tx('شيل', 'Remove')" @click="needs.splice(k, 1)"><Trash2 :size="16" /></button></div>
              <select class="form-control !min-h-10 !py-2 !text-sm" :value="''" :aria-label="tx('ضيف قطعة', 'Add a part')" @change="needs.push({ id: ($event.target as HTMLSelectElement).value, quantity: 1 }); ($event.target as HTMLSelectElement).value = ''"><option value="">{{ tx('+ ضيف قطعة', '+ Add a part') }}</option><option v-for="x in parts.filter((y) => !needs.some((n) => n.id === y.id))" :key="x.id" :value="x.id">{{ x.part_code }} - {{ x.name }}</option></select></div>
            <label class="lbl">{{ tx('تعليمات الشغل والأمان', 'Work and safety instructions') }}<textarea v-model="form.instructions" rows="3" maxlength="2000" class="form-control mt-1"></textarea></label>
            <Toggle v-model="form.needs_stop" :label="tx('لازم الماكينة تقف', 'The machine must be stopped')" />
          </div></section>
        <Notices :error="error" />
      </div>
      <footer class="flex items-center gap-3 border-t border-slate-200 bg-white p-4"><button class="btn-blue flex-1 justify-center !py-3 !text-sm" :disabled="busy">{{ busy ? tx('بيحفظ…', 'Saving…') : tx('حفظ الخطة', 'Save plan') }}</button><label class="inline-flex items-center gap-2 text-sm font-bold text-slate-700"><input v-model="form.is_active" type="checkbox" class="h-4 w-4" />{{ tx('شغالة', 'On') }}</label></footer>
    </form>
  </div></Teleport>
</template>

<style scoped>.lbl { display: block; font-size: .8rem; font-weight: 700; color: #475569; }</style>
