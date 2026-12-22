<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import { ArrowDownToLine, ArrowUpFromLine, ClipboardCheck, Pencil, Trash2, TriangleAlert, X } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { fetchNames } from '../../lib/people'
import { countStock, fetchMovements, lasts, level, moveStock, savePart, suggestedReorder, toOrder, type Movement, type Part, type PartForm } from '../../lib/stock'
import { useSave } from '../../lib/adminUi'
import { useLocaleStore } from '../../stores/locale'
import Notices from '../admin/Notices.vue'
import Toggle from '../admin/Toggle.vue'
import MovementList from './MovementList.vue'

// One part: what is there and why, what to do with it, its history and its machines.
// `part` null = a new part.
const props = defineProps<{ part: Part | null; canManage: boolean; start?: 'receive' | 'issue_other' | 'count' | 'edit' | '' }>()
const emit = defineEmits<{ close: []; changed: [id: string] }>()
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const ar = computed(() => locale.locale === 'ar')

type Action = 'receive' | 'issue_other' | 'scrap' | 'count' | 'edit' | ''
const action = ref<Action>('')
const form = reactive({ quantity: '' as number | '', cost: '' as number | '', reference: '', reason: '', machine: '' })
const blank = (): PartForm => ({ part_code: '', name: '', unit: 'piece', category: '', location: '', supplier: '', description: '', reorder_level: '', max_level: '', lead_days: '', unit_cost: '', is_critical: false, is_active: true })
const edit = ref<PartForm>(blank())
const history = ref<Movement[]>([])
const names = ref<Record<string, string>>({})
const more = ref(false)
const machines = ref<{ id: string; code: string; name: string }[]>([])
const bom = ref<{ id: string; machine_id: string; quantity_per_machine: number }[]>([])
const addMachine = ref('')
const UNITS = [['piece', 'قطعة'], ['meter', 'متر'], ['liter', 'لتر'], ['kg', 'كجم'], ['set', 'طقم'], ['box', 'علبة'], ['roll', 'لفة']]
const unitName = (u: string) => (ar.value ? UNITS.find((x) => x[0] === u)?.[1] ?? u : u)

const sums = computed(() => {
  const p = props.part
  if (!p) return []
  return [['أول رصيد', 'First stock', p.opening], ['وارد', 'Received', p.received], ['مرتجع', 'Returned', p.returned], ['صرف على البلاغات', 'Used on orders', -p.used], ['صرف تاني', 'Given out', -p.other], ['تالف', 'Scrapped', -p.scrapped], ['فروق جرد', 'Count differences', p.counted]]
    .filter((x) => x[2] !== 0) as [string, string, number][]
})
function open(next: Action) {
  action.value = action.value === next ? '' : next
  Object.assign(form, { quantity: next === 'count' && props.part ? props.part.on_hand : '', cost: '', reference: '', reason: '', machine: '' })
  const p = props.part
  if (next === 'edit') edit.value = p ? { part_code: p.code, name: p.name, unit: p.unit, category: p.category ?? '', location: p.location ?? '', supplier: p.supplier ?? '', description: p.description ?? '', reorder_level: p.reorder, max_level: p.max ?? '', lead_days: p.lead_days ?? '', unit_cost: p.cost ?? '', is_critical: p.critical, is_active: p.active } : blank()
}
async function loadMore() {
  if (!props.part) return
  const id = props.part.id
  const [moves, links, list] = await Promise.all([
    fetchMovements({ part: id }, more.value ? 500 : 15),
    supabase!.from('machine_bom').select('id, machine_id, quantity_per_machine').eq('spare_part_id', id),
    machines.value.length ? null : supabase!.from('machines').select('id, code, name').order('code'),
  ])
  if (props.part?.id !== id) return
  history.value = moves
  bom.value = links.data ?? []
  if (list?.data) machines.value = list.data
  names.value = await fetchNames(moves.map((m) => m.actor_id))
}
watch(() => [props.part?.id, props.part?.moved_at], () => void run(loadMore), { immediate: true })
watch(() => props.part?.id, () => { action.value = ''; more.value = false; error.value = ''; notice.value = ''; if (!props.part) open('edit'); else if (props.start) open(props.start) }, { immediate: true })

async function submit() {
  const p = props.part
  if (action.value === 'edit') {
    let id = ''
    if (await run(async () => { id = await savePart(p?.id ?? null, edit.value) }, tx('اتحفظ', 'Saved'))) { action.value = ''; emit('changed', id) }
    return
  }
  if (!p) return
  const quantity = Number(form.quantity)
  const ok = await run(() => action.value === 'count' ? countStock([{ id: p.id, counted: quantity }], form.reason)
    : moveStock({ part: p.id, kind: action.value as 'receive', quantity, cost: form.cost === '' ? null : Number(form.cost), reference: form.reference, reason: form.reason, machine: form.machine }), tx('اتسجل', 'Recorded'))
  if (ok) { action.value = ''; emit('changed', p.id); await run(loadMore) }
}
async function link() {
  if (!addMachine.value || !props.part) return
  if (await run(() => supabase!.from('machine_bom').insert({ machine_id: addMachine.value, spare_part_id: props.part!.id }))) { addMachine.value = ''; emit('changed', props.part.id); await run(loadMore) }
}
async function unlink(id: string) { if (await run(() => supabase!.from('machine_bom').delete().eq('id', id))) { emit('changed', props.part!.id); await run(loadMore) } }
const machineCode = (id: string) => machines.value.find((m) => m.id === id)?.code ?? id
const TITLES: Record<Exclude<Action, ''>, [string, string]> = { receive: ['وارد جديد', 'New delivery'], issue_other: ['صرف من غير بلاغ', 'Give out without an order'], scrap: ['تالف', 'Scrap'], count: ['جرد القطعة دي', 'Count this part'], edit: ['البيانات', 'Details'] }
</script>

<template>
  <Teleport to="body">
  <div :dir="locale.direction" class="fixed inset-0 z-50 flex justify-end bg-slate-950/40" @click.self="emit('close')" @keydown.esc="emit('close')">
    <aside class="flex h-full w-full max-w-xl flex-col overflow-y-auto bg-slate-50 shadow-2xl" role="dialog" aria-modal="true" :aria-label="part?.name ?? tx('قطعة جديدة', 'New part')">
      <header class="sticky top-0 z-10 flex items-start justify-between gap-3 border-b border-slate-200 bg-white px-5 py-4">
        <div class="min-w-0"><small class="block font-bold text-slate-500" dir="ltr">{{ part?.code }}</small><h2 class="text-lg font-extrabold text-brand-navy">{{ part?.name ?? tx('قطعة جديدة', 'New part') }}</h2><p v-if="part" class="text-xs text-slate-500">{{ [part.category, part.location && `${tx('المكان', 'Place')} ${part.location}`, part.supplier].filter(Boolean).join(' · ') }}</p></div>
        <button type="button" class="rounded-lg p-1.5 text-slate-500 hover:bg-slate-100" :aria-label="tx('قفل', 'Close')" @click="emit('close')"><X :size="20" /></button>
      </header>

      <div class="space-y-4 p-5">
        <template v-if="part">
          <section class="surface-card p-4">
            <div class="flex items-end justify-between gap-3">
              <p><b class="text-4xl font-extrabold tabular-nums" :class="{ ok: 'text-brand-navy', low: 'text-amber-700', out: 'text-red-700' }[level(part)]">{{ part.on_hand }}</b> <span class="text-sm font-bold text-slate-500">{{ unitName(part.unit) }}</span></p>
              <p class="text-end text-xs leading-5 text-slate-600">{{ tx('يكفي', 'Lasts') }} <b class="text-slate-900">{{ lasts(part.days_left, ar) }}</b><br />{{ tx('الاستهلاك', 'Use') }} <b class="text-slate-900">{{ part.per_month }}</b> {{ tx('في الشهر', 'a month') }}</p>
            </div>
            <p v-if="level(part) !== 'ok'" class="mt-2 rounded-lg bg-amber-50 px-3 py-2 text-xs font-bold text-amber-900">{{ tx(`وصل الحد الأدنى (${part.reorder}). اطلب ${toOrder(part)}.`, `At its lowest level (${part.reorder}). Order ${toOrder(part)}.`) }}</p>
            <p v-if="part.short > 0" class="mt-2 flex gap-2 rounded-lg bg-red-50 px-3 py-2 text-xs font-bold text-red-800"><TriangleAlert :size="16" class="shrink-0" />{{ tx(`اتسجل صرف ${part.short} زيادة عن الموجود. عدّ الرف واعمل جرد.`, `${part.short} more were used than the book had. Count the shelf.`) }}</p>
            <dl v-if="sums.length" class="mt-3 space-y-1 border-t border-slate-100 pt-3 text-xs"><div v-for="[a, e, n] in sums" :key="e" class="flex justify-between"><dt class="text-slate-600">{{ tx(a, e) }}</dt><dd class="font-bold tabular-nums" dir="ltr">{{ n > 0 ? '+' : '' }}{{ n }}</dd></div>
              <div class="flex justify-between border-t border-slate-200 pt-1 font-extrabold"><dt>{{ tx('الموجود', 'On hand') }}</dt><dd class="tabular-nums" dir="ltr">= {{ part.on_hand }} {{ part.balanced ? '✓' : '✗' }}</dd></div></dl>
          </section>

          <div v-if="canManage" class="grid grid-cols-2 gap-2 sm:grid-cols-4">
            <button type="button" class="act" :class="{ 'is-on': action === 'receive' }" @click="open('receive')"><ArrowDownToLine :size="18" />{{ tx('وارد', 'Receive') }}</button>
            <button type="button" class="act" :class="{ 'is-on': action === 'issue_other' }" @click="open('issue_other')"><ArrowUpFromLine :size="18" />{{ tx('صرف', 'Give out') }}</button>
            <button type="button" class="act" :class="{ 'is-on': action === 'count' }" @click="open('count')"><ClipboardCheck :size="18" />{{ tx('جرد', 'Count') }}</button>
            <button type="button" class="act" :class="{ 'is-on': action === 'edit' }" @click="open('edit')"><Pencil :size="18" />{{ tx('تعديل', 'Edit') }}</button>
          </div>
        </template>

        <form v-if="action && canManage" class="surface-card space-y-3 p-4" @submit.prevent="submit">
          <h3 class="font-extrabold text-brand-navy">{{ tx(...TITLES[action]) }}</h3>
          <template v-if="action === 'edit'">
            <div class="grid gap-3 sm:grid-cols-2">
              <label class="lbl">{{ tx('الكود', 'Code') }}<input v-model="edit.part_code" required maxlength="80" class="form-control mt-1 !min-h-10 !py-2" dir="ltr" /></label>
              <label class="lbl">{{ tx('الاسم', 'Name') }}<input v-model="edit.name" required maxlength="200" class="form-control mt-1 !min-h-10 !py-2" /></label>
              <label class="lbl">{{ tx('المكان (الرف)', 'Place (shelf)') }}<input v-model="edit.location" maxlength="80" class="form-control mt-1 !min-h-10 !py-2" /></label>
              <label class="lbl">{{ tx('النوع', 'Category') }}<input v-model="edit.category" maxlength="80" class="form-control mt-1 !min-h-10 !py-2" /></label>
              <label class="lbl">{{ tx('الحد الأدنى', 'Lowest level') }}<input v-model.number="edit.reorder_level" type="number" min="0" step="any" class="form-control mt-1 !min-h-10 !py-2" dir="ltr" /><button v-if="part && suggestedReorder(part) && suggestedReorder(part) !== edit.reorder_level" type="button" class="mt-1 text-xs font-bold text-brand hover:underline" @click="edit.reorder_level = suggestedReorder(part)">{{ tx(`المناسب حسب الاستهلاك: ${suggestedReorder(part)}`, `Suggested from use: ${suggestedReorder(part)}`) }}</button></label>
              <label class="lbl">{{ tx('الحد الأقصى', 'Highest level') }}<input v-model.number="edit.max_level" type="number" min="0" step="any" class="form-control mt-1 !min-h-10 !py-2" dir="ltr" /></label>
              <label class="lbl">{{ tx('مدة التوريد (يوم)', 'Delivery time (days)') }}<input v-model.number="edit.lead_days" type="number" min="0" max="730" step="1" class="form-control mt-1 !min-h-10 !py-2" dir="ltr" /></label>
              <label class="lbl">{{ tx('سعر الوحدة', 'Unit price') }}<input v-model.number="edit.unit_cost" type="number" min="0" step="any" class="form-control mt-1 !min-h-10 !py-2" dir="ltr" /></label>
              <label class="lbl">{{ tx('المورد', 'Supplier') }}<input v-model="edit.supplier" maxlength="120" class="form-control mt-1 !min-h-10 !py-2" /></label>
              <label class="lbl">{{ tx('الوحدة', 'Unit') }}<select v-model="edit.unit" class="form-control mt-1 !min-h-10 !py-2"><option v-for="[u, a] in UNITS" :key="u" :value="u">{{ ar ? a : u }}</option><option v-if="!UNITS.some((x) => x[0] === edit.unit)" :value="edit.unit">{{ edit.unit }}</option></select></label>
            </div>
            <label class="lbl">{{ tx('الوصف', 'Description') }}<textarea v-model="edit.description" rows="2" maxlength="1000" class="form-control mt-1 !min-h-0"></textarea></label>
            <Toggle v-model="edit.is_critical" :label="tx('قطعة حرجة', 'Critical part')" :hint="tx('لو خلصت الماكينة تقف. بتتحسب ناقصة لو وصلت صفر حتى من غير حد أدنى.', 'The machine stops without it. Counted as short at zero even with no lowest level.')" />
            <Toggle v-if="part" v-model="edit.is_active" :label="tx('مستخدمة', 'In use')" :hint="tx('اقفلها بدل ما تمسحها عشان تاريخها يفضل موجود.', 'Switch it off instead of deleting it, so its history stays.')" />
            <p v-if="!part" class="text-xs text-slate-500">{{ tx('بعد الحفظ سجّل الكمية من زرار "وارد" أو "جرد".', 'After saving, record the quantity with Receive or Count.') }}</p>
          </template>
          <template v-else>
            <div class="grid gap-3 sm:grid-cols-2">
              <label class="lbl">{{ action === 'count' ? tx('العدد اللي على الرف فعلاً', 'What is really on the shelf') : tx('الكمية', 'Quantity') }}<input v-model.number="form.quantity" type="number" required :min="action === 'count' ? 0 : 0.01" :max="action === 'receive' || action === 'count' ? undefined : part?.on_hand" step="any" class="form-control mt-1" dir="ltr" autofocus /></label>
              <label v-if="action === 'receive'" class="lbl">{{ tx('سعر الوحدة', 'Unit price') }}<input v-model.number="form.cost" type="number" min="0" step="any" class="form-control mt-1" dir="ltr" /></label>
              <label v-if="action === 'issue_other' || action === 'scrap'" class="lbl">{{ tx('ماكينة (اختياري)', 'Machine (optional)') }}<select v-model="form.machine" class="form-control mt-1"><option value="">—</option><option v-for="m in machines" :key="m.id" :value="m.id">{{ m.code }}</option></select></label>
            </div>
            <label v-if="action === 'receive'" class="lbl">{{ tx('رقم الفاتورة أو إذن التوريد', 'Invoice or delivery note') }}<input v-model="form.reference" maxlength="120" class="form-control mt-1" /></label>
            <label class="lbl">{{ action === 'issue_other' || action === 'scrap' ? tx('السبب (لازم)', 'Reason (required)') : tx('ملاحظة', 'Note') }}<input v-model="form.reason" :required="action === 'issue_other' || action === 'scrap'" maxlength="300" class="form-control mt-1" /></label>
            <p v-if="action === 'count' && part && form.quantity !== '' && Number(form.quantity) !== part.on_hand" class="text-xs font-bold text-amber-800">{{ tx('الفرق هيتسجل في الحركة', 'The difference will be recorded') }}: <span dir="ltr">{{ Number(form.quantity) - part.on_hand > 0 ? '+' : '' }}{{ Number(form.quantity) - part.on_hand }}</span></p>
            <label v-if="action === 'issue_other'" class="flex items-center gap-2 text-xs font-bold text-slate-600"><input type="checkbox" class="h-4 w-4" @change="action = 'scrap'" />{{ tx('القطعة تالفة وهتتعدم', 'It is broken and thrown away') }}</label>
          </template>
          <button class="btn-blue w-full justify-center !py-3" :disabled="busy">{{ busy ? tx('بيحفظ…', 'Saving…') : tx('حفظ', 'Save') }}</button>
        </form>
        <Notices :error="error" :notice="notice" />

        <template v-if="part">
          <section class="surface-card p-4">
            <h3 class="font-extrabold text-brand-navy">{{ tx('الماكينات اللي بتستخدمها', 'Machines that use it') }}</h3>
            <div class="mt-2 flex flex-wrap gap-1.5"><span v-for="b in bom" :key="b.id" class="inline-flex items-center gap-1 rounded-full bg-slate-100 px-3 py-1 text-xs font-bold text-slate-700"><span dir="ltr">{{ machineCode(b.machine_id) }}</span><button v-if="canManage" type="button" class="text-slate-400 hover:text-red-600" :aria-label="`${tx('شيل', 'Remove')} ${machineCode(b.machine_id)}`" :disabled="busy" @click="unlink(b.id)"><Trash2 :size="13" /></button></span><span v-if="!bom.length" class="text-xs text-slate-500">{{ tx('مش مربوطة بماكينة. اربطها عشان تظهر للفني أول القايمة.', 'Not linked. Link it so technicians find it first.') }}</span></div>
            <select v-if="canManage" v-model="addMachine" class="form-control mt-3 !min-h-10 !py-2 !text-sm" :aria-label="tx('اربط بماكينة', 'Link to a machine')" @change="link"><option value="">{{ tx('+ اربط بماكينة', '+ Link to a machine') }}</option><option v-for="m in machines.filter((x) => !bom.some((b) => b.machine_id === x.id))" :key="m.id" :value="m.id">{{ m.code }} - {{ m.name }}</option></select>
          </section>
          <section class="surface-card overflow-hidden"><h3 class="p-4 font-extrabold text-brand-navy">{{ tx('الحركة', 'History') }}</h3>
            <p v-if="!history.length" class="px-4 pb-4 text-xs text-slate-500">{{ tx('مفيش حركة لسه.', 'Nothing yet.') }}</p><MovementList v-else :rows="history" :names="names" />
            <button v-if="!more && history.length >= 15" type="button" class="w-full border-t border-slate-100 p-3 text-xs font-bold text-brand hover:bg-slate-50" @click="more = true; run(loadMore)">{{ tx('كل الحركة', 'Everything') }}</button>
          </section>
        </template>
      </div>
    </aside>
  </div>
  </Teleport>
</template>

<style scoped>
.lbl { display: block; font-size: .8rem; font-weight: 700; color: #475569; }
.act { display: flex; flex-direction: column; align-items: center; gap: .35rem; border: 1px solid #e2e8f0; border-radius: .75rem; background: #fff; padding: .75rem .5rem; font-size: .8rem; font-weight: 800; color: #0C4595; }
.act:hover { border-color: #0C4595; }
.act.is-on { background: #0C4595; border-color: #0C4595; color: #fff; }
</style>
