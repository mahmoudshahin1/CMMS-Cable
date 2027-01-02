<script setup lang="ts">
import { computed, ref } from 'vue'
import { orderOf, START, type Choice, type FlowGraph, type Port, type Problem, type Subject } from '../../lib/flow/model'
import { outlineOf } from '../../lib/flow/outline'
import type { Words } from '../../lib/flow/words'
import FlowIcon from './FlowIcon.vue'
import FlowNext from './FlowNext.vue'
import FlowWay from './FlowWay.vue'

// The same flow as a list. Everything can be done here too.
const props = defineProps<{ graph: FlowGraph; subject: Subject; main: boolean; words: Words; problems: Problem[]; selected?: string | null; editable: boolean }>()
const emit = defineEmits<{ open: [id: string]; add: [port: Port, choice: Choice]; connect: [port: Port, to: string | null]; remove: [id: string] }>()
const list = computed(() => outlineOf(props.graph))
const order = computed(() => orderOf(props.graph))
const asking = ref<Port | null>(null)
const shared = computed(() => ({ graph: props.graph, subject: props.subject, words: props.words, order: order.value, problems: props.problems, selected: props.selected, editable: props.editable }))
function add(choice: Choice) { const port = asking.value!; asking.value = null; emit('add', port, choice) }
function connect(to: string | null) { const port = asking.value!; asking.value = null; emit('connect', port, to) }
</script>
<template>
  <div class="max-w-3xl" role="group" :aria-label="words.t('خطوات الفلو', 'Steps of the flow')">
    <div class="flow-row" data-kind="start" :class="{ 'is-picked': selected === START }"><button type="button" @click="emit('open', START)"><FlowIcon class="!bg-brand-navy !text-white" /><span class="flow-text"><small>{{ words.t('يبدأ لما', 'Starts when') }}</small><b>{{ words.start(graph.start) }}</b><span>{{ words.scope(graph.start) }}</span></span></button></div>
    <FlowWay v-bind="shared" :items="list.main" @open="emit('open', $event)" @ask="asking = $event" @remove="emit('remove', $event)" />
    <section v-if="list.loose.length" class="mt-5 border-t border-slate-200 pt-4"><h3 class="mb-2 text-sm font-extrabold text-amber-700">{{ words.t('خطوات مفيش سهم بيوصلها', 'Steps that no arrow leads to') }}</h3><FlowWay v-for="(items, i) in list.loose" :key="i" v-bind="shared" :items="items" class="mb-3" @open="emit('open', $event)" @ask="asking = $event" @remove="emit('remove', $event)" /></section>
    <FlowNext v-if="asking" :graph="graph" :port="asking" :subject="subject" :main="main" :words="words" @add="add" @link="connect" @close="asking = null" />
  </div>
</template>
