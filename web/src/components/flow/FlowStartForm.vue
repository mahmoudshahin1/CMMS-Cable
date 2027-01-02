<script setup lang="ts">
import { computed } from 'vue'
import { EVENTS, PRIORITIES, type FlowGraph, type FlowStart, type Priority, type Subject } from '../../lib/flow/model'
import type { Choices, Words } from '../../lib/flow/words'
import ChipPick from '../admin/ChipPick.vue'
import FlowText from './FlowText.vue'

// When the flow starts, and for which departments.
const props = defineProps<{ graph: FlowGraph; subject: Subject; main: boolean; words: Words; choices: Choices }>()
const emit = defineEmits<{ change: [patch: Partial<FlowStart>] }>()
const t = (ar: string, en: string) => props.words.t(ar, en)
const start = computed(() => props.graph.start)
const events = computed(() => Object.entries(EVENTS).filter(([, e]) => e.subject === props.subject))
const due = (p: Priority, e: Event) => emit('change', { due: { ...start.value.due!, [p]: Number((e.target as HTMLInputElement).value) || 0 } })
</script>
<template>
  <div class="space-y-4">
    <label v-if="!main" class="block text-sm font-bold text-slate-700">{{ t('يبدأ لما', 'Starts when') }}<select class="form-control mt-1 !min-h-11 !bg-white !py-2" :value="start.event" data-testid="flow-event" @change="emit('change', { event: ($event.target as HTMLSelectElement).value, hours: EVENTS[($event.target as HTMLSelectElement).value]?.hours ? (start.hours ?? 2) : undefined })"><option v-for="[key, e] in events" :key="key" :value="key">{{ words.l(e.name) }}</option></select></label>
    <p v-else class="rounded-xl bg-brand-50 p-3 text-xs leading-5 text-brand-navy">{{ subject === 'order' ? t('ده طريق بلاغ الصيانة نفسه: بيبدأ مع كل بلاغ جديد، من الموبايل أو الويب.', 'This is the path of every fault report, from the phone or the web.') : t('بيبدأ مع كل توقف داخلي بيتسجل، من الموبايل أو الويب.', 'It starts with every internal stop logged, from the phone or the web.') }}</p>
    <label v-if="EVENTS[start.event]?.hours" class="block text-sm font-bold text-slate-700">{{ words.l(EVENTS[start.event]!.hours) }}<input type="number" min="0.1" max="720" step="any" class="form-control mt-1 !min-h-11 !bg-white !py-2" dir="ltr" :value="start.hours" @input="emit('change', { hours: Number(($event.target as HTMLInputElement).value) || 0 })" /></label>
    <div v-if="!main"><p class="mb-1.5 text-sm font-bold text-slate-700">{{ t('لأنهي أقسام؟', 'For which departments?') }}</p><ChipPick :model-value="start.departments" :options="choices.departments" :label="t('الأقسام', 'Departments')" @update:model-value="emit('change', { departments: $event })" /><small class="mt-1 block text-xs text-slate-500">{{ t('من غير اختيار = كل الأقسام', 'None chosen = every department') }}</small></div>
    <template v-if="main && subject === 'order'">
      <FlowText :model-value="start.title" :words="words" :label="t('اسم المرحلة الأولى عند الناس', 'What people see at first')" :hint="t('فاضي = مفتوح', 'Empty = Open')" @update:model-value="emit('change', { title: $event })" />
      <div v-if="start.due"><p class="mb-1.5 text-sm font-bold text-slate-700">{{ t('المهلة لكل أولوية (ساعات)', 'Hours each priority has') }}</p><div class="grid grid-cols-2 gap-2"><label v-for="(name, p) in PRIORITIES" :key="p" class="text-xs font-bold text-slate-600">{{ words.l(name) }}<input type="number" min="0.25" max="8760" step="any" class="form-control mt-1 !min-h-10 !bg-white !py-1.5" dir="ltr" :value="start.due[p as Priority]" @input="due(p as Priority, $event)" /></label></div></div>
    </template>
  </div>
</template>
