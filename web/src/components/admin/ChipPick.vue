<script setup lang="ts">
// Choose any number from a list by pressing them.
const model = defineModel<string[]>({ required: true })
defineProps<{ options: { value: string; label: string }[]; label?: string }>()
const toggle = (value: string) => { model.value = model.value.includes(value) ? model.value.filter((v) => v !== value) : [...model.value, value] }
</script>
<template>
  <div class="flex flex-wrap gap-1.5" role="group" :aria-label="label">
    <button v-for="o in options" :key="o.value" type="button" class="chip !min-h-8 !px-3 !py-1 !text-xs" :class="{ 'is-on': model.includes(o.value) }" :aria-pressed="model.includes(o.value)" @click="toggle(o.value)">{{ o.label }}</button>
  </div>
</template>
