<script setup lang="ts">
import { CircleAlert, Plus, Route, Trash2 } from 'lucide-vue-next'
import { isMandatory, KINDS, nodeOf, outcomeName, toneOf, type FlowGraph, type Port, type Problem, type Subject } from '../../lib/flow/model'
import type { Item } from '../../lib/flow/outline'
import type { Words } from '../../lib/flow/words'
import FlowIcon from './FlowIcon.vue'

// One way down the list; branches are ways of their own inside it.
defineOptions({ name: 'FlowWay' })
const props = defineProps<{ items: Item[]; graph: FlowGraph; subject: Subject; words: Words; order: Map<string, number>; problems: Problem[]; selected?: string | null; editable: boolean }>()
const emit = defineEmits<{ open: [id: string]; ask: [port: Port]; remove: [id: string] }>()
const t = (ar: string, en: string) => props.words.t(ar, en)
const l: Words['l'] = (text) => props.words.l(text)
const wrong = (id: string) => props.problems.filter((p) => p.node === id)
const key = (i: Item) => (i.type === 'step' ? i.node.id : `${i.type}-${i.from.from}-${i.from.out}`)
</script>
<template>
  <ol class="flow-list">
    <li v-for="i in items" :key="key(i)">
      <template v-if="i.type === 'step'">
        <button v-if="i.from && editable" type="button" class="flow-between" aria-haspopup="dialog" :aria-label="t('ضيف خطوة هنا', 'Put a step here')" @click="emit('ask', i.from)"><Plus :size="22" stroke-width="3" /></button><span v-else-if="i.from" class="h-3" />
        <div class="flow-row" :class="{ 'is-picked': selected === i.node.id }" :data-kind="toneOf(i.node)">
          <button type="button" @click="emit('open', i.node.id)"><FlowIcon :node="i.node" /><span class="flow-text"><small>{{ order.get(i.node.id) }}<template v-if="i.node.kind !== 'end'"> · {{ l(KINDS[i.node.kind].name) }}</template></small><b>{{ words.name(i.node, subject) }}</b><span>{{ words.about(i.node, subject) }}</span></span></button>
          <button v-if="editable && !isMandatory(i.node)" type="button" class="flow-x me-1 !text-slate-400" :aria-label="`${t('امسح', 'Delete')} ${words.name(i.node, subject)}`" @click="emit('remove', i.node.id)"><Trash2 :size="17" /></button>
        </div>
        <p v-for="(p, n) in wrong(i.node.id)" :key="n" class="flex gap-1.5 px-3 pt-1.5 text-xs font-bold" :class="p.stops ? 'text-red-700' : 'text-amber-700'"><CircleAlert :size="15" class="shrink-0" />{{ l(p) }}</p>
        <section v-for="b in i.branches" :key="b.out" class="flow-branch" :class="b.out"><h3>{{ l(outcomeName(i.node, b.out)) }}</h3><FlowWay v-bind="props" :items="b.items" @open="emit('open', $event)" @ask="emit('ask', $event)" @remove="emit('remove', $event)" /></section>
      </template>
      <button v-else-if="i.type === 'jump'" type="button" class="flow-more is-jump" @click="emit('open', i.node.id)"><Route :size="16" />{{ t('يكمل من الخطوة', 'Goes on from step') }} {{ order.get(i.node.id) }}: {{ words.name(i.node, subject) }}</button>
      <template v-else><button v-if="editable" type="button" class="flow-more" aria-haspopup="dialog" @click="emit('ask', i.from)"><Plus :size="16" />{{ i.may ? t('محدش يقدر يرفض. وصّلها لو عايز', 'Nobody can refuse. Connect it if they may') : t('ضيف الخطوة اللي بعدها', 'Add the next step') }}</button><span v-else class="my-2 text-xs text-slate-500">{{ nodeOf(graph, i.from.from)?.kind === 'approval' ? t('محدش يقدر يرفض', 'Nobody can refuse') : '' }}</span></template>
    </li>
  </ol>
</template>
