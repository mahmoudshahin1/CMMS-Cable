<script setup lang="ts">
import { computed } from 'vue'
import { fieldOf, FIELDS, mayStayOpen, nextOf, nodeOf, PRIORITIES, RESULTS, STAGES, testOf, type Act, type FlowGraph, type FlowNode, type Late, type NodeOf, type Priority, type Rules, type Subject, type Test } from '../../lib/flow/model'
import { SHIFTS, TRADES, type Choices, type Words } from '../../lib/flow/words'
import ChipPick from '../admin/ChipPick.vue'
import Toggle from '../admin/Toggle.vue'
import FlowText from './FlowText.vue'
import FlowWho from './FlowWho.vue'

// Everything that can be set on one step.
const props = defineProps<{ node: FlowNode; graph: FlowGraph; subject: Subject; main: boolean; words: Words; choices: Choices }>()
const emit = defineEmits<{ change: [node: FlowNode] }>()
const t = (ar: string, en: string) => props.words.t(ar, en)
const l: Words['l'] = (text) => props.words.l(text)
const set = (patch: Record<string, unknown>) => emit('change', { ...props.node, ...patch } as FlowNode)
const asked = computed(() => (props.node.kind === 'approval' || props.node.kind === 'task' ? props.node : null))
const stage = computed(() => (props.node.kind === 'stage' ? props.node : null))
const condition = computed(() => (props.node.kind === 'condition' ? props.node : null))
const notify = computed(() => (props.node.kind === 'action' && props.node.act.do === 'notify' ? props.node.act : null))
const setRule = (patch: Rules) => set({ rules: { ...stage.value!.rules, ...patch } })
const setAct = (patch: Partial<Act>) => set({ act: { ...(props.node as NodeOf<'action'>).act, ...patch } })
const number = (e: Event) => { const v = Number((e.target as HTMLInputElement).value); return Number.isFinite(v) && v > 0 ? v : null }

const LATES = computed<{ value: Late; label: string }[]>(() => [
  { value: 'remind', label: t('يتفكّر', 'Remind them') }, { value: 'escalate', label: t('تتصعّد لحد تاني', 'Pass it on') },
  ...(props.node.kind === 'task' ? [{ value: 'done' as const, label: t('تكمل لوحدها', 'Go on') }] : [
    { value: 'yes' as const, label: t('تتحسب موافقة', 'Count as approved') },
    ...(nodeOf(props.graph, nextOf(props.graph, { from: props.node.id, out: 'no' })) ? [{ value: 'no' as const, label: t('تتحسب رفض', 'Count as refused') }] : [])]),
])
const options = computed(() => {
  const named = (list: Record<string, { ar: string; en: string }>) => Object.entries(list).map(([value, name]) => ({ value, label: l(name) }))
  const known: Record<string, { value: string; label: string }[]> = {
    trade: named(TRADES), priority: named(PRIORITIES), shift: named(SHIFTS), department: props.choices.departments, machine: props.choices.machines, reason: props.choices.reasons.map((r) => ({ value: r, label: r })),
  }
  return known[condition.value?.test.field ?? ''] ?? []
})
const field = computed(() => (condition.value ? fieldOf(props.subject, condition.value.test.field) : undefined))
const setTest = (patch: Partial<Test>) => set({ test: { ...condition.value!.test, ...patch } })
const MSG = computed(() => [
  ...(props.subject === 'order' ? [{ value: 'new_order', label: t('بلاغ جديد', 'New report') }, { value: 'done', label: t('العطل خلص', 'Repaired') }] : []), { value: 'text', label: t('نص أكتبه أنا', 'My own text') }])
const canRefuse = computed(() => props.node.kind === 'approval' && Boolean(nodeOf(props.graph, props.node.next.no)))
</script>

<template>
  <div class="space-y-4">
    <!-- A stage of the repair -->
    <template v-if="stage">
      <p class="rounded-xl bg-brand-50 p-3 text-xs leading-5 text-brand-navy">{{ l(STAGES[stage.stage].hint) }} {{ STAGES[stage.stage].optional ? t('ينفع تشيلها من الفلو.', 'It may be left out of the flow.') : t('المرحلة دي أساسية ومينفعش تتشال.', 'This stage is always there.') }}</p>
      <FlowText :model-value="stage.title" :words="words" :label="t('اسمها عند الناس', 'What people see')" :hint="`${t('فاضي =', 'Empty =')} ${l(STAGES[stage.stage].name)}`" @update:model-value="set({ title: $event })" />
      <div v-if="stage.stage === 'inProgress'"><Toggle :model-value="stage.rules.allow_pending_parts !== false" :label="t('ينفع يقف مستني قطع غيار', 'May wait for parts')" @update:model-value="setRule({ allow_pending_parts: $event })" /></div>
      <div v-if="stage.stage === 'completed'" class="divide-y divide-slate-100">
        <Toggle :model-value="Boolean(stage.rules.require_root_cause)" :label="t('لازم سبب العطل', 'The cause is required')" @update:model-value="setRule({ require_root_cause: $event })" />
        <Toggle :model-value="Boolean(stage.rules.require_failure_code)" :label="t('لازم كود العطل', 'The failure code is required')" @update:model-value="setRule({ require_failure_code: $event })" />
        <Toggle :model-value="Boolean(stage.rules.require_photo)" :label="t('لازم صورة', 'A photo is required')" @update:model-value="setRule({ require_photo: $event })" />
      </div>
      <Toggle v-if="stage.stage === 'verified'" :model-value="Boolean(stage.rules.required)" :label="t('لازم تتعمل قبل القفل', 'Required before closing')" :hint="t('مقفولة: البلاغ ينفع يتقفل من غيرها', 'Off: a report can be closed without it')" @update:model-value="setRule({ required: $event })" />
      <template v-if="stage.stage === 'verifiedClosed'">
        <Toggle :model-value="stage.rules.reviewer_must_differ !== false" :label="t('اللي يقفل غير اللي صلّح', 'Closed by somebody else than whoever repaired')" @update:model-value="setRule({ reviewer_must_differ: $event })" />
        <label class="block text-sm font-bold text-slate-700">{{ t('يتقفل لوحده بعد كام ساعة', 'Closes by itself after hours') }}<input type="number" min="0" max="8760" step="1" class="form-control mt-1 !min-h-11 !bg-white !py-2" dir="ltr" :value="stage.rules.auto_close_hours || ''" :placeholder="t('مبيتقفلش لوحده', 'never')" @input="setRule({ auto_close_hours: Math.round(number($event) ?? 0) })" /></label>
      </template>
    </template>

    <!-- Somebody is asked -->
    <template v-if="asked">
      <FlowWho :model-value="asked.who" :subject="subject" :words="words" :choices="choices" :label="asked.kind === 'approval' ? t('مين يوافق؟', 'Who approves?') : t('مين يعملها؟', 'Who does it?')" @update:model-value="set({ who: $event })" />
      <div v-if="asked.kind === 'approval' && asked.who.length > 1" class="flex flex-wrap gap-2" role="group" :aria-label="t('محتاجين مين', 'How many')">
        <button v-for="[v, ar, en] in ([['any', 'واحد منهم يكفي', 'One is enough'], ['all', 'لازم واحد من كل سطر', 'One from every line']] as const)" :key="v" type="button" class="chip" :class="{ 'is-on': asked.need === v }" :aria-pressed="asked.need === v" @click="set({ need: v })">{{ t(ar, en) }}</button>
      </div>
      <FlowText :model-value="asked.title" :words="words" :label="t('اسم الخطوة', 'Name of the step')" @update:model-value="set({ title: $event })" />
      <FlowText :model-value="asked.text" long :max="400" :subject="subject" :words="words" :label="t('اللي هيتكتبلهم (اختياري)', 'What they read (optional)')" @update:model-value="set({ text: $event })" />
      <Toggle :model-value="asked.note_required" :label="t('لازم يكتب ملاحظة', 'A note is required')" :hint="asked.kind === 'approval' ? t('الرفض لازم معاه سبب في كل الأحوال', 'A refusal always needs its reason') : undefined" @update:model-value="set({ note_required: $event })" />
      <label class="block text-sm font-bold text-slate-700">{{ t('المهلة بالساعات', 'Hours allowed') }}<input type="number" min="0.1" max="8760" step="any" class="form-control mt-1 !min-h-11 !bg-white !py-2" dir="ltr" :value="asked.hours ?? ''" :placeholder="t('من غير مهلة', 'no limit')" @input="set({ hours: number($event) })" /></label>
      <div v-if="asked.hours" class="space-y-3">
        <div><p class="mb-1.5 text-sm font-bold text-slate-700">{{ t('لو المهلة عدّت', 'When the time is up') }}</p><div class="flex flex-wrap gap-2"><button v-for="o in LATES" :key="o.value" type="button" class="chip" :class="{ 'is-on': asked.late === o.value }" :aria-pressed="asked.late === o.value" @click="set({ late: o.value })">{{ o.label }}</button></div></div>
        <FlowWho v-if="asked.late === 'escalate'" :model-value="asked.late_to" :subject="subject" :words="words" :choices="choices" :label="t('تتصعّد لمين؟', 'Passed on to whom?')" @update:model-value="set({ late_to: $event })" />
      </div>
      <p v-if="asked.kind === 'approval' && !canRefuse && mayStayOpen(asked, 'no')" class="rounded-xl bg-slate-50 p-3 text-xs leading-5 text-slate-600">{{ t('مخرج "رفض" مش موصّل، فمش هيبقى قدامهم زرار رفض. لو عايزهم يرفضوا وصّله بخطوة.', 'The “Refused” exit leads nowhere, so they get no refuse button. Connect it to a step if they may refuse.') }}</p>
    </template>

    <!-- The system answers -->
    <template v-if="condition">
      <label class="block text-sm font-bold text-slate-700">{{ t('السؤال عن', 'The question is about') }}<select class="form-control mt-1 !min-h-11 !bg-white !py-2" :value="condition.test.field" @change="set({ test: testOf(fieldOf(subject, ($event.target as HTMLSelectElement).value)!) })"><option v-for="f in FIELDS[subject]" :key="f.key" :value="f.key">{{ l(f.name) }}</option></select></label>
      <div v-if="field?.kind === 'list'" class="max-h-64 overflow-y-auto"><p class="mb-1.5 text-sm font-bold text-slate-700">{{ t('أيوه لو واحد من دول', 'Yes when it is one of') }}</p><ChipPick :model-value="Array.isArray(condition.test.value) ? condition.test.value : []" :options="options" :label="l(field.name)" @update:model-value="setTest({ op: 'in', value: $event })" /></div>
      <div v-else class="flex items-end gap-2">
        <label class="flex-1 text-sm font-bold text-slate-700">{{ t('أيوه لو', 'Yes when it is') }}<select class="form-control mt-1 !min-h-11 !bg-white !py-2" :value="condition.test.op" @change="setTest({ op: ($event.target as HTMLSelectElement).value as Test['op'] })"><option value=">=">{{ t('أكتر من أو يساوي', 'at least') }}</option><option value="<">{{ t('أقل من', 'less than') }}</option></select></label>
        <label class="w-32 text-sm font-bold text-slate-700">{{ l(field?.unit) }}<input type="number" min="0" step="any" class="form-control mt-1 !min-h-11 !bg-white !py-2" dir="ltr" :value="condition.test.value" @input="setTest({ value: Number(($event.target as HTMLInputElement).value) || 0 })" /></label>
      </div>
      <FlowText :model-value="condition.title" :words="words" :label="t('اسم على الكارت (اختياري)', 'Name on the card (optional)')" @update:model-value="set({ title: $event })" />
    </template>

    <label v-if="node.kind === 'wait'" class="block text-sm font-bold text-slate-700">{{ t('يستنى كام ساعة', 'Hours to wait') }}<input type="number" min="0.1" max="8760" step="any" class="form-control mt-1 !min-h-11 !bg-white !py-2" dir="ltr" :value="node.hours" @input="set({ hours: number($event) ?? 0 })" /></label>

    <!-- The system does -->
    <template v-if="notify">
      <FlowWho :model-value="notify.to" :subject="subject" :words="words" :choices="choices" :label="t('الإشعار يروح لمين؟', 'Who is told?')" @update:model-value="setAct({ to: $event })" />
      <div v-if="MSG.length > 1"><p class="mb-1.5 text-sm font-bold text-slate-700">{{ t('الإشعار عن', 'The notice says') }}</p><div class="flex flex-wrap gap-2"><button v-for="m in MSG" :key="m.value" type="button" class="chip" :class="{ 'is-on': notify.msg === m.value }" :aria-pressed="notify.msg === m.value" @click="setAct({ msg: m.value as 'text', whatsapp: m.value === 'new_order' && notify.whatsapp })">{{ m.label }}</button></div></div>
      <FlowText v-if="notify.msg === 'text'" :model-value="notify.text" long :max="400" :subject="subject" :words="words" :label="t('نص الإشعار', 'The notice')" @update:model-value="setAct({ text: $event })" />
      <Toggle v-if="notify.msg === 'new_order'" :model-value="notify.whatsapp" :label="t('وكمان واتساب', 'Also by WhatsApp')" :hint="t('لو رسايل الواتساب شغالة من قسم الواتساب', 'When fault messages are on in the WhatsApp section')" @update:model-value="setAct({ whatsapp: $event })" />
    </template>
    <div v-if="node.kind === 'action' && node.act.do === 'priority'"><p class="mb-1.5 text-sm font-bold text-slate-700">{{ t('الأولوية تبقى', 'The priority becomes') }}</p><div class="flex flex-wrap gap-2"><button v-for="(name, v) in PRIORITIES" :key="v" type="button" class="chip" :class="{ 'is-on': node.act.value === v }" :aria-pressed="node.act.value === v" @click="setAct({ value: v as Priority } as Partial<Act>)">{{ l(name) }}</button></div></div>

    <div v-if="node.kind === 'end'"><p class="mb-1.5 text-sm font-bold text-slate-700">{{ t('بيخلص على إيه', 'How it ends') }}</p><div class="flex flex-wrap gap-2"><button v-for="(name, v) in RESULTS" :key="v" type="button" class="chip" :class="{ 'is-on': node.result === v }" :aria-pressed="node.result === v" @click="set({ result: v })">{{ l(name) }}</button></div>
      <p v-if="subject === 'order' && main && node.result === 'refused'" class="mt-2 text-xs leading-5 text-slate-500">{{ t('لو الرفض قبل ما التصليح يبدأ، البلاغ بيتقفل والماكينة بترجع شغالة.', 'Refused before the repair starts: the report is closed and the machine is running again.') }}</p></div>
  </div>
</template>
