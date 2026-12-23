<script setup lang="ts">
import { computed } from 'vue'
import { ISO_BOX, ISO_ICONS, type IsoName } from '../lib/isoIcons'

// One of the app's own solid icons. `tone` colours its main part; small sizes leave the floor out.
const props = withDefaults(defineProps<{ name: IsoName; tone?: string; size?: number; floor?: boolean; label?: string }>(), { tone: '#1D63C4', size: 44, floor: undefined })
const BASE: Record<string, string> = { s: '#9FB0C6', k: '#23395D', f: '#DFE7F1', c: '#D98A4E', w: '#FFFFFF' }
function mix(hex: string, to: number, a: number) { return `#${[1, 3, 5].map((i, n) => Math.round(parseInt(hex.slice(i, i + 2), 16) * (1 - a) + ((to >> (16 - n * 8)) & 255) * a).toString(16).padStart(2, '0')).join('')}` }
/** `t` is how much light the side gets, 0 to 12. */
function shade(hex: string, t: number) { const d = t / 12; return hex === '#FFFFFF' ? mix(hex, 0xb9c7da, (1 - d) * 0.45) : d >= 0.5 ? mix(hex, 0xffffff, (d - 0.5) * 1.05) : mix(hex, 0x04122b, (0.5 - d) * 0.82) }
const onFloor = computed(() => props.floor ?? props.size >= 56)
const faces = computed(() => ISO_ICONS[props.name].filter((f) => onFloor.value || f[0] !== 'f').map(([m, t, p]) => ({ points: p.join(' '), fill: shade(BASE[m] ?? props.tone, t) })))
const view = computed(() => { const b = ISO_BOX[props.name]; return onFloor.value ? '0 0 100 100' : `${b[0]} ${b[1]} ${b[2]} ${b[2]}` })
/** Without its floor the thing gets a soft shadow, so it stands instead of floating. */
const shadow = computed(() => { if (onFloor.value) return null; const [x, y, side] = ISO_BOX[props.name]; return { x: x + side / 2, y: y + side * 0.86, r: side * 0.44 } })
</script>
<template>
  <svg :width="size" :height="size" :viewBox="view" class="shrink-0" :role="label ? 'img' : undefined" :aria-label="label" :aria-hidden="label ? undefined : 'true'"><ellipse v-if="shadow" :cx="shadow.x" :cy="shadow.y" :rx="shadow.r" :ry="shadow.r * .34" fill="#0B2A5B" opacity=".13" /><polygon v-for="(f, i) in faces" :key="i" :points="f.points" :fill="f.fill" :stroke="f.fill" stroke-width=".5" stroke-linejoin="round" /></svg>
</template>
