<script setup lang="ts">
import type { Component } from 'vue'

// Flat summary tile; the number takes the tone colour. With `interactive` it becomes a filter button.
withDefaults(defineProps<{
  label: string
  value: string | number
  tone?: 'brand' | 'red' | 'amber' | 'emerald' | 'violet'
  icon?: Component
  hint?: string
  active?: boolean
  interactive?: boolean
}>(), { tone: 'brand' })
defineEmits<{ select: [] }>()
</script>

<template>
  <component
    :is="interactive ? 'button' : 'div'"
    :type="interactive ? 'button' : undefined"
    class="stat-tile flex w-full items-center gap-3 text-start"
    :class="[`tone-${tone}`, { 'is-active': active, 'cursor-pointer': interactive }]"
    :aria-pressed="interactive ? Boolean(active) : undefined"
    @click="interactive && $emit('select')"
  >
    <span v-if="icon" class="grid h-8 w-8 shrink-0 sm:h-10 sm:w-10 place-items-center rounded-xl bg-[rgb(var(--tone)/.14)] text-[rgb(var(--tone))]"><component :is="icon" :size="18" /></span>
    <span class="min-w-0">
      <span class="block whitespace-nowrap text-xl font-extrabold tabular-nums sm:text-2xl text-[rgb(var(--ink))]">{{ value }}</span>
      <span class="line-clamp-2 text-[11px] leading-tight font-semibold text-slate-500">{{ label }}</span>
      <span v-if="hint" class="line-clamp-2 text-[10px] leading-tight text-slate-400">{{ hint }}</span>
    </span>
  </component>
</template>
