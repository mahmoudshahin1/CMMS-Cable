<script setup lang="ts">
import type { FlowField } from '../../api/requests'
import { useLocaleStore } from '../../stores/locale'

// The questions a kind of request asks, as the admin wrote them.
const model = defineModel<Record<string, string>>({ required: true })
defineProps<{ fields: FlowField[] }>()
const locale = useLocaleStore()
const name = (f: FlowField) => (locale.locale === 'ar' ? f.ar : f.en || f.ar)
const set = (key: string, value: string) => { model.value = { ...model.value, [key]: value } }
</script>
<template>
  <div v-for="f in fields" :key="f.key" class="text-sm font-bold text-slate-700" :class="{ 'sm:col-span-2': f.type === 'long' || (f.type === 'choice' && (f.options?.length ?? 0) > 3) }">
    <template v-if="f.type === 'choice'">
      <span>{{ name(f) }}<b v-if="f.required" class="text-red-600"> *</b></span>
      <div class="mt-2 flex flex-wrap gap-2" role="radiogroup" :aria-label="name(f)"><button v-for="o in f.options" :key="o" type="button" role="radio" :aria-checked="model[f.key] === o" class="chip !px-4 !py-2 !text-sm" :class="{ 'is-on': model[f.key] === o }" @click="set(f.key, model[f.key] === o && !f.required ? '' : o)">{{ o }}</button></div>
    </template>
    <label v-else>{{ name(f) }}<b v-if="f.required" class="text-red-600"> *</b>
      <textarea v-if="f.type === 'long'" :value="model[f.key] ?? ''" rows="3" maxlength="1000" :required="f.required" class="form-control mt-1 !min-h-0" @input="set(f.key, ($event.target as HTMLTextAreaElement).value)" />
      <input v-else :value="model[f.key] ?? ''" :type="f.type" :step="f.type === 'number' ? 'any' : undefined" maxlength="1000" :required="f.required" class="form-control mt-1" :dir="f.type === 'text' ? 'auto' : 'ltr'" @input="set(f.key, ($event.target as HTMLInputElement).value)" />
    </label>
  </div>
</template>
