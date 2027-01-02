<script setup lang="ts">
import { nextTick, ref } from 'vue'
import { VARIABLES, variablesFor, type L, type Subject } from '../../lib/flow/model'
import type { Words } from '../../lib/flow/words'

// A text in Arabic, with English when it is wanted, and buttons that put in what the system fills by itself.
const model = defineModel<L>({ required: true })
const props = defineProps<{ words: Words; label: string; hint?: string; subject?: Subject; long?: boolean; max?: number }>()
const t = (ar: string, en: string) => props.words.t(ar, en)
const box = ref<HTMLInputElement | HTMLTextAreaElement | null>(null)
const set = (key: 'ar' | 'en', e: Event) => { model.value = { ...model.value, [key]: (e.target as HTMLInputElement).value } }
function put(name: string) {
  const el = box.value
  const at = el?.selectionStart ?? model.value.ar.length
  const word = `{${name}}`
  model.value = { ...model.value, ar: model.value.ar.slice(0, at) + word + model.value.ar.slice(el?.selectionEnd ?? at) }
  void nextTick(() => { el?.focus(); el?.setSelectionRange(at + word.length, at + word.length) })
}
</script>
<template>
  <div class="text-sm">
    <label class="block font-bold text-slate-700">{{ label }}<component :is="long ? 'textarea' : 'input'" ref="box" class="form-control mt-1 !bg-white" :class="long ? '!min-h-20' : '!min-h-11 !py-2'" dir="auto" :value="model.ar" :maxlength="max ?? 80" @input="set('ar', $event)" /></label>
    <div v-if="subject" class="mt-1.5 flex flex-wrap gap-1.5"><button v-for="v in variablesFor(subject)" :key="v" type="button" class="chip !min-h-7 !px-2.5 !py-0.5 !text-[11px]" @click="put(v)">+ {{ words.l(VARIABLES[v]) }}</button></div>
    <small v-if="hint" class="mt-1 block text-xs text-slate-500">{{ hint }}</small>
    <details class="mt-1"><summary class="cursor-pointer text-xs font-bold text-slate-500">{{ t('بالإنجليزي', 'In English') }}</summary><component :is="long ? 'textarea' : 'input'" class="form-control mt-1 !bg-white" :class="long ? '!min-h-20' : '!min-h-11 !py-2'" dir="ltr" :value="model.en" :maxlength="max ?? 80" :aria-label="`${label} (English)`" @input="set('en', $event)" /></details>
  </div>
</template>
