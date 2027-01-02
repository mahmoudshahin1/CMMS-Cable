<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue'
import { ArrowRight, Route, Scissors, X } from 'lucide-vue-next'
import { blankNode, KINDS, LIMIT, nextOf, nodeOf, orderOf, outcomeName, RESULTS, stageOf, STAGES, toneOf, type Choice, type FlowGraph, type Port, type StageKey, type Subject } from '../../lib/flow/model'
import type { Words } from '../../lib/flow/words'
import FlowIcon from './FlowIcon.vue'

// "What happens next?": every kind of step, or a line to one that is already there.
// Opened from a "+" on the drawing (at = where) or in the list (a dialog in the middle).
const props = defineProps<{ graph: FlowGraph; port: Port; subject: Subject; main: boolean; words: Words; at?: { x: number; y: number }; room?: { w: number; h: number } }>()
const emit = defineEmits<{ add: [choice: Choice]; link: [to: string | null]; close: [] }>()
const t = (ar: string, en: string) => props.words.t(ar, en)
const l: Words['l'] = (text) => props.words.l(text)
const root = ref<HTMLElement | null>(null)
const linking = ref(false)
const spot = ref<Record<string, string>>({})
const from = computed(() => nodeOf(props.graph, props.port.from))
const now = computed(() => nextOf(props.graph, props.port))
const order = computed(() => orderOf(props.graph))
const others = computed(() => props.graph.nodes.filter((n) => n.id !== props.port.from && n.id !== now.value).sort((a, b) => order.value.get(a.id)! - order.value.get(b.id)!))
const full = computed(() => props.graph.nodes.length >= LIMIT)
const title = computed(() => !from.value ? t('إيه أول خطوة؟', 'What is the first step?') : from.value.kind === 'approval' || from.value.kind === 'condition' ? t(`لو «${l(outcomeName(from.value, props.port.out))}»، يحصل إيه؟`, `What happens on “${l(outcomeName(from.value, props.port.out))}”?`) : t('وبعدها يحصل إيه؟', 'What happens next?'))
type Item = { key: string; choice: Choice; name: string; hint?: string }
const repair = computed(() => props.subject === 'order' && props.main)
const people = computed<Item[]>(() => (['approval', 'task', 'condition', 'wait'] as const).filter((k) => k !== 'wait' || !repair.value).map((kind) => ({ key: kind, choice: { kind }, name: l(KINDS[kind].name), hint: l(KINDS[kind].hint) })))
const system = computed<Item[]>(() => [
  { key: 'notify', choice: { kind: 'action', do: 'notify' }, name: t('ابعت إشعار', 'Send a notice'), hint: t('على الموبايل والويب، للي تختاره', 'To the phone and the web, for whoever you choose') },
  ...(props.subject === 'order' ? [{ key: 'priority', choice: { kind: 'action', do: 'priority' } as Choice, name: t('غيّر الأولوية', 'Change the priority'), hint: t('والمهلة بتتغير معاها', 'The time allowed changes with it') }] : []),
])
/** Stages that may be left out, and are. */
const stages = computed<Item[]>(() => (repair.value ? (Object.keys(STAGES) as StageKey[]).filter((s) => !stageOf(props.graph, s)).map((stage) => ({ key: stage, choice: { kind: 'stage', stage }, name: l(STAGES[stage].name), hint: l(STAGES[stage].hint) })) : []))
const ends = computed<Item[]>(() => (now.value ? [] : (['none', 'ok', 'refused'] as const).map((result) => ({ key: `end-${result}`, choice: { kind: 'end', result }, name: l(RESULTS[result]) }))))
const groups = computed(() => [
  { name: t('مراحل البلاغ', 'Stages of the report'), items: stages.value }, { name: t('الناس والشروط', 'People and conditions'), items: people.value },
  { name: t('السيستم يعملها', 'Done by the system'), items: system.value }, { name: t('أو يخلص هنا', 'Or end here'), items: ends.value },
].filter((g) => g.items.length))
const sample = (c: Choice) => blankNode(c, 'x', props.subject)

const buttons = () => [...(root.value?.querySelectorAll<HTMLButtonElement>('.flow-next button:not(:disabled)') ?? [])]
function keys(e: KeyboardEvent) {
  if (e.key === 'Escape') { e.stopPropagation(); emit('close'); return }
  if (!['ArrowDown', 'ArrowUp', 'Home', 'End'].includes(e.key)) return
  e.preventDefault()
  e.stopPropagation()
  const all = buttons()
  const at = all.indexOf(document.activeElement as HTMLButtonElement)
  all[e.key === 'Home' ? 0 : e.key === 'End' ? all.length - 1 : (at + (e.key === 'ArrowDown' ? 1 : -1) + all.length) % all.length]?.focus()
}
/** Beside the "+" that opened it, and never outside the drawing. */
function settle() {
  const el = root.value
  if (!el || !props.at || !props.room) return
  const gap = 12
  const max = Math.max(260, props.room.h - gap * 2)
  const tall = Math.min(el.offsetHeight, max)
  spot.value = { left: `${Math.max(gap, Math.min(props.at.x - el.offsetWidth / 2, props.room.w - el.offsetWidth - gap))}px`, top: `${Math.max(gap, Math.min(props.at.y + 20, props.room.h - tall - gap))}px`, maxHeight: `${max}px` }
}
const outside = (e: PointerEvent) => { if (!root.value?.contains(e.target as Node)) emit('close') }
onMounted(() => { settle(); buttons()[0]?.focus({ preventScroll: true }); addEventListener('pointerdown', outside, true) })
onUnmounted(() => removeEventListener('pointerdown', outside, true))
watch(linking, () => nextTick(() => buttons()[0]?.focus({ preventScroll: true })))
</script>

<template>
  <div :class="at ? '' : 'fixed inset-0 z-[120] grid place-items-center bg-slate-900/50 p-3'" @keydown="keys">
    <div ref="root" class="flow-pop" :class="{ '!static max-h-[88vh]': !at }" role="dialog" :aria-label="title" :style="spot" @pointerdown.stop @wheel.stop>
      <header class="flex items-center justify-between gap-2 border-b border-slate-200 py-2 pe-2 ps-4"><h2 class="text-sm font-extrabold text-brand-navy">{{ title }}</h2><button type="button" class="flow-x" :aria-label="t('إغلاق', 'Close')" @click="emit('close')"><X :size="18" /></button></header>
      <div v-if="linking" class="flow-next">
        <button type="button" class="flow-item !min-h-10 text-sm font-bold text-brand" @click="linking = false"><ArrowRight :size="17" class="ltr:rotate-180" />{{ t('خطوة جديدة', 'A new step instead') }}</button>
        <button v-for="n in others" :key="n.id" type="button" class="flow-item" :data-kind="toneOf(n)" @click="emit('link', n.id)"><FlowIcon :node="n" :size="18" /><b>{{ order.get(n.id) }}. {{ words.name(n, subject) }}</b></button>
      </div>
      <div v-else class="flow-next">
        <p v-if="full" class="rounded-lg bg-red-50 p-2 text-xs font-bold text-red-700">{{ t(`الفلو وصل ${LIMIT} خطوة، وده أقصى حد.`, `The flow has ${LIMIT} steps, which is the limit.`) }}</p>
        <template v-for="g in groups" :key="g.name">
          <h3>{{ g.name }}</h3>
          <button v-for="i in g.items" :key="i.key" type="button" class="flow-item" :data-kind="toneOf(sample(i.choice))" :data-testid="`next-${i.key}`" :disabled="full" @click="emit('add', i.choice)"><FlowIcon :node="sample(i.choice)" :size="18" /><span class="min-w-0"><b>{{ i.name }}</b><small v-if="i.hint">{{ i.hint }}</small></span></button>
        </template>
        <div v-if="others.length || now" class="mt-1 grid justify-items-start gap-1 border-t border-slate-200 pt-2">
          <button v-if="others.length" type="button" class="flow-item !min-h-10 text-sm font-bold text-brand" data-testid="next-link" @click="linking = true"><Route :size="17" />{{ now ? t('وصّلها بخطوة تانية موجودة', 'Lead to another existing step') : t('وصّلها بخطوة موجودة', 'Lead to an existing step') }}</button>
          <button v-if="now" type="button" class="flow-item !min-h-10 text-sm font-bold text-red-700" @click="emit('link', null)"><Scissors :size="17" />{{ t('اقطع السهم ده', 'Cut this line') }}</button>
        </div>
      </div>
    </div>
  </div>
</template>
