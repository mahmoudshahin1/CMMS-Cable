<script setup lang="ts">
import { computed } from 'vue'
import { Check, CircleAlert, Clock, Plus } from 'lucide-vue-next'
import { KINDS, mayStayOpen, nextOf, outcomeName, outcomesOf, START, toneOf, type FlowGraph, type FlowNode, type Outcome, type Port, type Subject } from '../../lib/flow/model'
import { outline } from '../../lib/flow/shape'
import { sizeOf, START_SIZE } from '../../lib/flow/size'
import type { Words } from '../../lib/flow/words'
import FlowIcon from './FlowIcon.vue'

// One card on the drawing: what it is, what it does, and its outcomes underneath.
export type Mark = 'done' | 'waiting'
const props = defineProps<{ graph: FlowGraph; node?: FlowNode; subject: Subject; words: Words; number?: number; left: number; top: number; selected: boolean; target: boolean; mark?: Mark; faint: boolean; bad: 0 | 1 | 2; readOnly: boolean }>()
const emit = defineEmits<{ press: [id: string, e: PointerEvent]; pick: [id: string]; port: [port: Port, el: HTMLElement]; wire: [port: Port, e: PointerEvent] }>()
const t = (ar: string, en: string) => props.words.t(ar, en)
const id = computed(() => props.node?.id ?? START)
const size = computed(() => (props.node ? sizeOf(props.node) : START_SIZE))
const outs = computed(() => outcomesOf(props.node))
const title = computed(() => (props.node ? props.words.name(props.node, props.subject) : props.words.start(props.graph.start)))
const about = computed(() => (props.node ? props.words.about(props.node, props.subject) : props.words.scope(props.graph.start)))
const kind = computed(() => (props.node ? props.words.l(KINDS[props.node.kind].name) : t('يبدأ لما', 'Starts when')))
const open = (out: Outcome) => !nextOf(props.graph, { from: id.value, out })
const portText = (out: Outcome) => props.words.l(outcomeName(props.node, out))
const portLabel = (out: Outcome) => `${open(out) ? t('ضيف الخطوة اللي بعد', 'Add the step after') : t('غيّر اللي بعد', 'Change what follows')} ${title.value}${outs.value.length > 1 ? ` (${portText(out)})` : ''}`
</script>

<template>
  <div class="flow-node" :class="[node?.kind ?? 'start', { 'is-picked': selected, 'is-target': target, 'is-faint': faint }, mark && `is-${mark}`]" :data-kind="toneOf(node)" :data-node="id" :style="{ left: `${left}px`, top: `${top}px`, width: `${size.w}px`, height: `${size.h}px` }" @pointerdown="emit('press', id, $event)">
    <svg class="shape" :width="size.w" :height="size.h" :viewBox="`0 0 ${size.w} ${size.h}`" aria-hidden="true"><path :d="outline(!node ? 'start' : node.kind, size)" /></svg>
    <button type="button" class="flow-face" :aria-pressed="selected" :aria-label="[number ? `${number}. ${title}` : title, kind, about, bad ? t('محتاجة تتراجع', 'needs attention') : ''].filter(Boolean).join('، ')" @click="emit('pick', id)">
      <FlowIcon :node="node" />
      <span class="flow-text"><small><template v-if="number">{{ number }}<template v-if="node?.kind !== 'end'"> · </template></template><template v-if="node?.kind !== 'end'">{{ kind }}</template></small><b>{{ title }}</b><span v-if="about">{{ about }}</span></span>
    </button>
    <span v-if="bad" class="flow-flag" :class="{ stops: bad === 2 }"><CircleAlert :size="15" /></span>
    <span v-else-if="mark" class="flow-flag" :class="mark"><Check v-if="mark === 'done'" :size="15" /><Clock v-else :size="15" /></span>
    <template v-for="(out, i) in outs" :key="out">
      <span v-if="readOnly && outs.length > 1" class="flow-port still" :class="out" :style="{ insetInlineStart: `${((i + 0.5) / outs.length) * 100}%` }">{{ portText(out) }}</span>
      <button v-else-if="!readOnly" type="button" class="flow-port" :class="[out, { open: open(out), may: open(out) && mayStayOpen(node, out), plain: outs.length === 1 }]" :style="{ insetInlineStart: `${((i + 0.5) / outs.length) * 100}%` }" :data-port="`${id}:${out}`" :aria-label="portLabel(out)" aria-haspopup="dialog" @pointerdown="emit('wire', { from: id, out }, $event)" @click="emit('port', { from: id, out }, $event.currentTarget as HTMLElement)"><Plus v-if="open(out) || outs.length === 1" :size="14" stroke-width="3" /><span v-if="outs.length > 1">{{ portText(out) }}</span></button>
    </template>
  </div>
</template>
