<script setup lang="ts">
import { computed } from 'vue'
import { ISO_BOX, ISO_ICONS, type IsoName } from '../lib/isoIcons'

// One of the app's own solid icons. `tone` colours its main part; small sizes leave the floor out.
const props = withDefaults(defineProps<{ name: IsoName; tone?: string; size?: number; floor?: boolean; label?: string }>(), { tone: '#1D63C4', size: 44, floor: undefined })
const BASE: Record<string, string> = { s: '#9FB0C6', k: '#23395D', f: '#DFE7F1', c: '#D98A4E' }
const WHITE = ['#FFFFFF', '#F7F9FC', '#EEF2F8', '#E2E9F2', '#D3DDEA']
function mix(hex: string, to: number, a: number) { return `#${[1, 3, 5].map((i, n) => Math.round(parseInt(hex.slice(i, i + 2), 16) * (1 - a) + ((to >> (16 - n * 8)) & 255) * a).toString(16).padStart(2, '0')).join('')}` }
const shade = (hex: string, t: number) => [mix(hex, 0xffffff, 0.34), mix(hex, 0xffffff, 0.16), hex, mix(hex, 0x04122b, 0.18), mix(hex, 0x04122b, 0.34)][t]!
const onFloor = computed(() => props.floor ?? props.size >= 56)
const faces = computed(() => ISO_ICONS[props.name].filter((f) => onFloor.value || f[0] !== 'f').map(([m, t, p]) => ({ points: p.join(' '), fill: m === 'w' ? WHITE[t]! : shade(BASE[m] ?? props.tone, t) })))
const view = computed(() => { const b = ISO_BOX[props.name]; return onFloor.value ? '0 0 100 100' : `${b[0]} ${b[1]} ${b[2]} ${b[2]}` })
</script>
<template>
  <svg :width="size" :height="size" :viewBox="view" class="shrink-0" :role="label ? 'img' : undefined" :aria-label="label" :aria-hidden="label ? undefined : 'true'"><polygon v-for="(f, i) in faces" :key="i" :points="f.points" :fill="f.fill" :stroke="f.fill" stroke-width=".5" stroke-linejoin="round" /></svg>
</template>
