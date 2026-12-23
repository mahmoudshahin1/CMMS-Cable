<script setup lang="ts">
import { computed, type Component } from 'vue'
import { RouterLink, type RouteLocationRaw } from 'vue-router'
import IsoIcon from './IsoIcon.vue'
import { isoForLucide } from '../lib/isoLookup'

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
  /** The whole tile takes the colour, with a bigger drawing, while there is something to count. */
  tinted?: boolean
}>(), { tone: 'brand' })
defineEmits<{ select: [] }>()
const TONES = { brand: '#1D63C4', red: '#F04E37', amber: '#E0900E', emerald: '#1F9D72', violet: '#7C5CD6' }
const drawing = computed(() => isoForLucide(props.icon))
const tag = computed(() => (props.to ? RouterLink : props.interactive ? 'button' : 'div'))
</script>

<template>
  <component
    :is="tag"
    :to="to"
    :type="interactive && !to ? 'button' : undefined"
    class="stat-tile flex w-full items-center gap-3 text-start"
    :class="[`tone-${tone}`, { 'is-active': active, 'cursor-pointer': interactive || to, 'is-tinted': tinted && Number(value) > 0 }]"
    :aria-pressed="interactive && !to ? Boolean(active) : undefined"
    @click="interactive && $emit('select')"
  >
    <span class="min-w-0 flex-1">
      <span class="block whitespace-nowrap text-2xl font-extrabold leading-tight tabular-nums text-[rgb(var(--ink))] sm:text-[1.75rem]">{{ value }}</span>
      <span class="line-clamp-2 text-xs font-semibold leading-tight text-slate-600">{{ label }}</span>
      <span v-if="hint" class="line-clamp-2 text-[11px] leading-tight text-slate-500">{{ hint }}</span>
    </span>
    <IsoIcon v-if="drawing" :name="drawing" :tone="TONES[tone]" :size="tinted ? 68 : 48" class="max-sm:h-9 max-sm:w-9" />
    <component :is="icon" v-else-if="icon" :size="24" class="shrink-0 text-[rgb(var(--tone))]" />
  </component>
</template>
