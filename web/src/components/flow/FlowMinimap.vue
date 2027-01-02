<script setup lang="ts">
import { computed, ref } from 'vue'
import { bounds, type Box, type Point } from '../../lib/flow/size'
import { mirrorBox, type View } from '../../lib/flow/view'

// The whole drawing in a corner, with a frame around what is on screen. Press or drag to go there.
const props = defineProps<{ boxes: Map<string, Box>; tones: Map<string, string>; view: View; room: { w: number; h: number }; rtl: boolean }>()
const emit = defineEmits<{ go: [centre: Point] }>()
const root = ref<SVGSVGElement | null>(null)
const cards = computed(() => [...props.boxes].map(([id, box]) => ({ id, box: mirrorBox(box, props.rtl) })))
const frame = computed(() => { const b = bounds(cards.value.map((c) => c.box)); return `${b.x - 80} ${b.y - 80} ${b.w + 160} ${b.h + 160}` })
const seen = computed(() => ({ x: -props.view.x / props.view.k, y: -props.view.y / props.view.k, w: props.room.w / props.view.k, h: props.room.h / props.view.k }))
function go(e: PointerEvent) {
  const matrix = root.value?.getScreenCTM?.()
  if (!matrix) return
  const p = new DOMPoint(e.clientX, e.clientY).matrixTransform(matrix.inverse())
  emit('go', { x: p.x, y: p.y })
}
function down(e: PointerEvent) { root.value?.setPointerCapture?.(e.pointerId); go(e) }
</script>
<template>
  <svg ref="root" class="flow-map" :viewBox="frame" aria-hidden="true" @pointerdown.stop="down" @pointermove="$event.buttons && go($event)">
    <rect v-for="c in cards" :key="c.id" :data-kind="tones.get(c.id)" :x="c.box.x" :y="c.box.y" :width="c.box.w" :height="c.box.h" rx="24" />
    <rect class="seen" :x="seen.x" :y="seen.y" :width="seen.w" :height="seen.h" rx="12" vector-effect="non-scaling-stroke" />
  </svg>
</template>
