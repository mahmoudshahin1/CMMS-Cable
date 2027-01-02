<script setup lang="ts">
import { computed, onUnmounted, reactive, ref, watch } from 'vue'
import { Check, Clock, RotateCcw, Undo2 } from 'lucide-vue-next'
import { friendlyError } from '../../lib/adminUi'
import { flowApi, type Rehearsal } from '../../lib/flow/api'
import { FIELDS, nextOf, nodeOf, outcomeName, outcomesOf, PRIORITIES, RESULTS, type FlowGraph, type NodeOf, type Outcome, type Subject } from '../../lib/flow/model'
import { SHIFTS, TRADES, type Choices, type Words } from '../../lib/flow/words'
import type { Mark } from './FlowCard.vue'

// A try on paper: made-up facts, answer by answer. Nothing is sent and nothing changes.
const props = defineProps<{ graph: FlowGraph; subject: Subject; words: Words; choices: Choices }>()
const emit = defineEmits<{ lights: [marks: Map<string, Mark>, lit: Set<string>]; go: [id: string] }>()
const t = (ar: string, en: string) => props.words.t(ar, en)
const l: Words['l'] = (text) => props.words.l(text)
const facts = reactive<Record<string, string | number>>({ trade: 'mechanical', priority: 'high', shift: 'shift1', department: props.choices.departments[0]?.value ?? '', machine: '', reason: props.choices.reasons[0] ?? '', minutes: 30, repeats: 1 })
const fields = computed(() => FIELDS[props.subject])
const named = (list: Record<string, { ar: string; en: string }>) => Object.entries(list).map(([value, name]) => ({ value, label: l(name) }))
const options: Record<string, () => { value: string; label: string }[]> = {
  trade: () => named(TRADES), priority: () => named(PRIORITIES), shift: () => named(SHIFTS), department: () => props.choices.departments, machine: () => [{ value: '', label: t('أي ماكينة', 'Any machine') }, ...props.choices.machines], reason: () => props.choices.reasons.map((r) => ({ value: r, label: r })),
}
const answers = ref<{ node: string; answer: Outcome }[]>([])
const result = ref<Rehearsal | null>(null)
const error = ref('')
let ticket = 0
let timer: ReturnType<typeof setTimeout> | undefined
async function ask() {
  const mine = ++ticket
  try {
    const next = await flowApi.rehearse(props.graph, { ...facts, minutes: Number(facts.minutes) || 0, repeats: Number(facts.repeats) || 0, subject: props.subject }, answers.value)
    if (mine !== ticket) return
    error.value = ''
    result.value = next
    const marks = new Map<string, Mark>(next.steps.map((s) => [s.node, 'done']))
    if (next.waits) marks.set(next.waits, 'waiting')
    const lit = new Set<string>(next.steps.filter((s) => s.out).map((s) => `${s.node}:${s.out}`))
    lit.add('start:done')
    emit('lights', marks, lit)
  } catch (cause) { if (mine === ticket) error.value = friendlyError(cause, props.words.t('ar', 'en') === 'ar') }
}
watch([() => props.graph, answers, () => ({ ...facts })], () => { clearTimeout(timer); timer = setTimeout(() => void ask(), 200) }, { deep: true })
void ask()
onUnmounted(() => { clearTimeout(timer); ticket++ })
const waiting = computed(() => nodeOf(props.graph, result.value?.waits))
const outs = computed(() => (waiting.value ? outcomesOf(waiting.value).filter((out) => nodeOf(props.graph, nextOf(props.graph, { from: waiting.value!.id, out }))) : []))
const say = (out: Outcome) => (waiting.value?.kind === 'task' ? t('عملها', 'Done') : l(outcomeName(waiting.value, out)))
const answer = (out: Outcome) => { answers.value = [...answers.value, { node: waiting.value!.id, answer: out }] }
const line = (s: Rehearsal['steps'][number]) => { const n = nodeOf(props.graph, s.node); return { id: s.node, name: n ? props.words.name(n, props.subject) : '', out: n && outcomesOf(n).length > 1 && s.out ? l(outcomeName(n, s.out)) : '', people: s.people, end: n?.kind === 'end' } }
const list = computed(() => (result.value?.steps ?? []).map(line))
/** Who it would reach. Whoever reported it and the technician have no name on paper, so they are called by their part. */
function people(id: string, names: string[] = []): string {
  const n = nodeOf(props.graph, id)
  const who = n?.kind === 'approval' || n?.kind === 'task' ? n.who : n?.kind === 'action' && n.act.do === 'notify' ? n.act.to : []
  const all = [...who.filter((w) => w.who === 'requester' || w.who === 'technician').map((w) => props.words.who(w)), ...names]
  if (all.length) return all.length > 6 ? `${all.slice(0, 5).join(t('، ', ', '))} +${all.length - 5}` : all.join(t('، ', ', '))
  return n?.kind === 'action' ? t('محدش مناسب، فمش هيوصل لحد', 'nobody fits, so it reaches nobody') : t('محدش مناسب. الأدمن هو اللي هيتبلّغ', 'nobody fits: the admins are told')
}
</script>

<template>
  <div class="space-y-4">
    <p class="rounded-xl bg-brand-50 p-3 text-xs leading-5 text-brand-navy">{{ t('تجربة على الورق: مفيش إشعار هيتبعت ومفيش حاجة هتتغير.', 'On paper only: no notice is sent and nothing changes.') }}</p>
    <div class="grid grid-cols-2 gap-2">
      <label v-for="f in fields" :key="f.key" class="text-xs font-bold text-slate-600">{{ l(f.name) }}
        <select v-if="f.kind === 'list'" v-model="facts[f.key]" class="form-control mt-1 !min-h-10 !bg-white !py-1.5 !text-sm" @change="answers = []"><option v-for="o in options[f.key]?.() ?? []" :key="o.value" :value="o.value">{{ o.label }}</option></select>
        <input v-else v-model.number="facts[f.key]" type="number" min="0" class="form-control mt-1 !min-h-10 !bg-white !py-1.5 !text-sm" dir="ltr" @input="answers = []" /></label>
    </div>
    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm font-semibold text-red-700" role="alert">{{ error }}</p>
    <ol v-if="result" class="space-y-2.5" data-testid="try-steps">
      <li v-for="(s, i) in list" :key="i" class="flex gap-2.5 text-sm"><Check :size="17" class="mt-0.5 shrink-0 text-emerald-600" /><button type="button" class="min-w-0 text-start" @click="emit('go', s.id)"><b class="text-slate-800">{{ s.name }}</b><span v-if="s.out" class="text-slate-500"> · {{ s.out }}</span><small v-if="s.people" class="block text-xs leading-5 text-slate-500">{{ people(s.id, s.people) }}</small></button></li>
      <li v-if="waiting" class="rounded-xl border-2 border-brand p-3"><p class="flex gap-2 text-sm"><Clock :size="17" class="mt-0.5 shrink-0 text-accent" /><b class="text-slate-800">{{ words.name(waiting, subject) }}</b></p><small class="mt-1 block text-xs leading-5 text-slate-500">{{ t('بيتسأل:', 'Asked:') }} {{ people(waiting.id, result.people) }}</small>
        <div class="mt-3 flex flex-wrap gap-2"><button v-for="out in outs" :key="out" type="button" :class="out === 'no' ? 'btn-danger' : 'btn-blue'" @click="answer(out)">{{ say(out) }}</button></div></li>
      <li v-else-if="result.ended" class="rounded-xl bg-emerald-50 p-3 text-sm font-bold text-emerald-800">{{ t('الفلو خلص:', 'The flow ended:') }} {{ l(RESULTS[result.ended as NodeOf<'end'>['result']]) }}</li>
      <li v-else class="rounded-xl bg-amber-50 p-3 text-sm font-bold text-amber-800">{{ t('وقف هنا: الخطوة اللي بعدها مش موصّلة، أو الفلو بيلف من غير ما يخلص.', 'It stops here: the next step is not connected, or the flow goes round.') }}</li>
    </ol>
    <div v-if="answers.length" class="flex flex-wrap gap-2"><button type="button" class="btn-outline" @click="answers = answers.slice(0, -1)"><Undo2 :size="15" />{{ t('غيّر آخر رد', 'Change the last answer') }}</button><button type="button" class="btn-outline" @click="answers = []"><RotateCcw :size="15" />{{ t('من الأول', 'Start again') }}</button></div>
  </div>
</template>
