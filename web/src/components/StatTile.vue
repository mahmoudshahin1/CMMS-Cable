<script setup lang="ts">
import { computed, type Component } from 'vue'
import { RouterLink, type RouteLocationRaw } from 'vue-router'

// Flat summary tile; the number takes the tone colour. With `to` it opens a page, with `interactive` it is a filter button.
const props = withDefaults(defineProps<{
  label: string
  value: string | number
  tone?: 'brand' | 'red' | 'amber' | 'emerald' | 'violet'
  icon?: Component
  hint?: string
  active?: boolean
  interactive?: boolean
  to?: RouteLocationRaw
}>(), { tone: 'brand' })
defineEmits<{ select: [] }>()
const tag = computed(() => (props.to ? RouterLink : props.interactive ? 'button' : 'div'))
</script>

<template>
  <component
    :is="tag"
    :to="to"
    :type="interactive && !to ? 'button' : undefined"
    class="stat-tile flex w-full items-center gap-3 text-start"
    :class="[`tone-${tone}`, { 'is-active': active, 'cursor-pointer': interactive || to }]"
    :aria-pressed="interactive && !to ? Boolean(active) : undefined"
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
