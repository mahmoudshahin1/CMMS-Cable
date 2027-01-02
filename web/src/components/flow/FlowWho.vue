<script setup lang="ts">
import { computed } from 'vue'
import { Plus, X } from 'lucide-vue-next'
import { WHO, type Subject, type Who, type WhoKind } from '../../lib/flow/model'
import type { Choices, Words } from '../../lib/flow/words'
import ChipPick from '../admin/ChipPick.vue'
import FlowPeople from './FlowPeople.vue'

// Who: one or more lines, each a kind of people, a role, or people by name.
const model = defineModel<Who[]>({ required: true })
const props = defineProps<{ subject: Subject; words: Words; choices: Choices; label: string }>()
const t = (ar: string, en: string) => props.words.t(ar, en)
const kinds = computed(() => (Object.keys(WHO) as WhoKind[]).filter((k) => WHO[k].subjects.includes(props.subject)))
const free = computed(() => kinds.value.filter((k) => !model.value.some((w) => w.who === k)))
const change = (i: number, w: Who) => { model.value = model.value.map((x, n) => (n === i ? w : x)) }
const blank = (who: WhoKind): Who => (who === 'roles' ? { who, roles: [] } : who === 'people' ? { who, people: [] } : { who })
</script>

<template>
  <fieldset class="space-y-2">
    <legend class="mb-1.5 text-sm font-bold text-slate-700">{{ label }}</legend>
    <div v-for="(w, i) in model" :key="w.who" class="rounded-xl border border-slate-200 bg-slate-50 p-2.5">
      <div class="flex items-center gap-2">
        <select class="form-control !min-h-10 flex-1 !bg-white !py-1.5 !text-sm" :value="w.who" :aria-label="label" @change="change(i, blank(($event.target as HTMLSelectElement).value as WhoKind))"><option v-for="k in kinds" :key="k" :value="k" :disabled="k !== w.who && !free.includes(k)">{{ words.l(WHO[k].name) }}</option></select>
        <button type="button" class="flow-x" :aria-label="t('شيل', 'Remove')" @click="model = model.filter((_, n) => n !== i)"><X :size="16" /></button>
      </div>
      <ChipPick v-if="w.who === 'roles'" class="mt-2" :model-value="w.roles ?? []" :options="choices.roles" :label="t('الأدوار', 'Roles')" @update:model-value="change(i, { who: 'roles', roles: $event })" />
      <FlowPeople v-if="w.who === 'people'" class="mt-2" :model-value="w.people ?? []" :options="choices.people" :tx="t" @update:model-value="change(i, { who: 'people', people: $event })" />
    </div>
    <button v-if="free.length" type="button" class="btn-outline !py-1.5" @click="model = [...model, blank(free[0]!)]"><Plus :size="15" />{{ model.length ? t('ضيف حد كمان', 'Add another') : t('اختار مين', 'Choose who') }}</button>
  </fieldset>
</template>
