<script setup lang="ts">
const model = defineModel<boolean>({ required: true })
defineProps<{ label: string; hint?: string; disabled?: boolean }>()
</script>
<template>
  <button type="button" role="switch" :aria-checked="model" :disabled="disabled" class="flex w-full items-center justify-between gap-4 py-3 text-start disabled:opacity-50" @click="model = !model">
    <span class="min-w-0"><b class="block text-sm text-slate-800">{{ label }}</b><small v-if="hint" class="block text-xs leading-5 text-slate-500">{{ hint }}</small></span>
    <span class="relative h-6 w-11 shrink-0 rounded-full transition-colors" :class="model ? 'bg-brand' : 'bg-slate-300'"><i class="absolute top-0.5 h-5 w-5 rounded-full bg-white shadow transition-all" :class="model ? 'start-[22px]' : 'start-0.5'"></i></span>
  </button>
</template>
