<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, ref, shallowRef, useId, watch } from 'vue'
import { Maximize, Minus, Plus } from 'lucide-vue-next'
import { snap } from '../../lib/flow/edit'
import { nextOf, nodeOf, orderOf, outcomesOf, portKey, START, toneOf, type Choice, type FlowGraph, type Port, type Subject } from '../../lib/flow/model'
import { align, cardAt, lineAt, pathOf, routes, type Route } from '../../lib/flow/routing'
import { bounds, boxesOf, GRID, portPoint, type Box, type Point } from '../../lib/flow/size'
import { fit, mirror, mirrorBox, reveal, toDrawing, toScreen, wheelMeans, wheelZoom, zoomAt, type View } from '../../lib/flow/view'
import type { Words } from '../../lib/flow/words'
import FlowCard, { type Mark } from './FlowCard.vue'
import FlowMinimap from './FlowMinimap.vue'
import FlowNext from './FlowNext.vue'

// The drawing itself. Cards are HTML, lines are SVG, both on one layer that is moved and zoomed as a whole.
const props = defineProps<{
  graph: FlowGraph; subject: Subject; main: boolean; words: Words; rtl: boolean; label: string; selected?: string | null; editable?: boolean
  bad?: Map<string, 1 | 2>; marks?: Map<string, Mark>; lit?: Set<string>; goTo?: { id: string } | null
}>()
const emit = defineEmits<{ select: [id: string | null]; add: [port: Port, choice: Choice]; connect: [port: Port, to: string | null]; move: [id: string, x: number, y: number]; remove: [id: string]; open: [id: string] }>()
type Gesture = { sx: number; sy: number; moved: boolean } & ({ kind: 'pan'; view: View } | { kind: 'card'; id: string; box: Box } | { kind: 'wire'; port: Port } | { kind: 'pinch'; view: View; gap: number; at: Point })
const FAR = 5   // a press that moves less than this is a click

const root = ref<HTMLElement | null>(null)
const help = useId()
const t = (ar: string, en: string) => props.words.t(ar, en)
const view = ref<View>({ x: 0, y: 0, k: 1 })
const room = ref({ w: 0, h: 0 })
const drag = ref<{ id: string; x: number; y: number; upright: number | null; level: number | null } | null>(null)
const wire = ref<{ port: Port; to: Point; over: string | null } | null>(null)
const near = ref<string | null>(null)
const menu = ref<{ port: Port; at: Point; back: HTMLElement | null } | null>(null)
const busy = ref(false)
let gesture: Gesture | null = null
let quiet = false        // this press moved something, so the click that follows it means nothing
let byKey = false
let wanted = false       // the card that was just added is to be brought into sight
const fingers = new Map<number, Point>()

const placed = computed(() => boxesOf(props.graph))
const boxes = computed(() => {
  if (!drag.value) return placed.value
  const next = new Map(placed.value)
  next.set(drag.value.id, { ...placed.value.get(drag.value.id)!, x: drag.value.x, y: drag.value.y })
  return next
})
const lines = shallowRef<Route[]>([])
let drawn: { routes: Route[]; boxes: Map<string, Box> } | undefined
watch([() => props.graph, boxes], () => { lines.value = routes(props.graph, boxes.value, drawn); drawn = { routes: lines.value, boxes: boxes.value } }, { immediate: true })
const order = computed(() => orderOf(props.graph))
const inOrder = computed(() => [...props.graph.nodes].sort((a, b) => order.value.get(a.id)! - order.value.get(b.id)!))
const tones = computed(() => new Map([[START, 'start'], ...props.graph.nodes.map((n) => [n.id, toneOf(n)] as [string, string])]))

const spot = (e: { clientX: number; clientY: number }): Point => { const r = root.value!.getBoundingClientRect(); return { x: e.clientX - r.left, y: e.clientY - r.top } }

// ---- size, first look, wheel
let looked = false
const look = (least?: number) => { if (room.value.w) view.value = fit(bounds(boxes.value.values()), room.value, props.rtl, { least }) }
function measure() {
  const el = root.value
  if (!el || (room.value.w === el.clientWidth && room.value.h === el.clientHeight)) return
  room.value = { w: el.clientWidth, h: el.clientHeight }
  if (room.value.w && !looked) { looked = true; look(props.editable ? 0.75 : 0.5) }
}
let watcher: ResizeObserver | undefined
function wheel(e: WheelEvent) {
  e.preventDefault()
  menu.value = null
  if (wheelMeans(e) === 'zoom') view.value = zoomAt(view.value, view.value.k * wheelZoom(e.deltaY, e.deltaMode), spot(e))
  else view.value = { ...view.value, x: view.value.x - e.deltaX, y: view.value.y - e.deltaY }
}
onMounted(() => {
  measure()
  if (typeof ResizeObserver !== 'undefined') { watcher = new ResizeObserver(measure); watcher.observe(root.value!) }
  root.value!.addEventListener('wheel', wheel, { passive: false })
})
onUnmounted(() => watcher?.disconnect())
watch(() => props.rtl, () => look(props.editable ? 0.75 : 0.5))
const zoom = (by: number) => { view.value = zoomAt(view.value, view.value.k * by, { x: room.value.w / 2, y: room.value.h / 2 }) }

// ---- bringing a step into sight
const face = (id: string) => root.value?.querySelector<HTMLElement>(`[data-node="${id}"] .flow-face`)
const focusCard = (id: string) => face(id)?.focus({ preventScroll: true })
function show(id: string) { const box = boxes.value.get(id); if (box && room.value.w) view.value = reveal(view.value, box, room.value, props.rtl) }
watch(() => props.goTo, (to) => { if (to) void nextTick(() => show(to.id)) })
watch(() => props.selected, (id) => { if (wanted && id) { wanted = false; void nextTick(() => { show(id); focusCard(id) }) } })
watch(() => props.marks, (marks) => { const now = [...(marks ?? [])].find(([, m]) => m === 'waiting')?.[0]; if (now) void nextTick(() => show(now)) }, { immediate: true })

// ---- pointer: move the drawing, pinch, move a card, draw a line
const drop = () => { gesture = null; drag.value = null; wire.value = null; busy.value = false }
function press(id: string, e: PointerEvent) {
  // A finger on a card moves the drawing, unless that card was chosen first: otherwise nobody could scroll past.
  if (!props.editable || e.button > 0 || gesture || (e.pointerType === 'touch' && props.selected !== id)) return
  gesture = { kind: 'card', id, box: boxes.value.get(id)!, sx: e.clientX, sy: e.clientY, moved: false }
}
function pressPort(port: Port, e: PointerEvent) { if (e.button === 0) gesture = { kind: 'wire', port, sx: e.clientX, sy: e.clientY, moved: false } }
function down(e: PointerEvent) {
  byKey = false
  quiet = false
  menu.value = null
  if (e.button > 1) return
  fingers.set(e.pointerId, spot(e))
  if (fingers.size === 2) {
    const [a, b] = [...fingers.values()] as [Point, Point]
    drop()
    gesture = { kind: 'pinch', view: view.value, gap: Math.hypot(a.x - b.x, a.y - b.y) || 1, at: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }, sx: 0, sy: 0, moved: true }
    quiet = true
    return
  }
  gesture ??= { kind: 'pan', view: view.value, sx: e.clientX, sy: e.clientY, moved: false }
}
function move(e: PointerEvent) {
  // The button was let go outside: nothing is held any more.
  if (gesture && e.pointerType === 'mouse' && !e.buttons) drop()
  const at = spot(e)
  const g = gesture
  if (!g) {
    if (props.editable && e.pointerType === 'mouse') { const p = toDrawing(view.value, at, props.rtl); near.value = cardAt(boxes.value, p, 14) ? null : (lineAt(lines.value, p, 12 / view.value.k)?.key ?? null) }
    return
  }
  if (fingers.has(e.pointerId)) fingers.set(e.pointerId, at)
  if (g.kind === 'pinch') {
    const [a, b] = [...fingers.values()]
    if (!a || !b) return
    const centre = { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }
    const next = zoomAt(g.view, g.view.k * (Math.hypot(a.x - b.x, a.y - b.y) / g.gap), g.at)
    view.value = { ...next, x: next.x + centre.x - g.at.x, y: next.y + centre.y - g.at.y }
    return
  }
  const dx = e.clientX - g.sx
  const dy = e.clientY - g.sy
  if (!g.moved) {
    if (Math.hypot(dx, dy) < FAR) return
    g.moved = true
    quiet = true
    busy.value = true
    root.value!.setPointerCapture?.(e.pointerId)
  }
  if (g.kind === 'pan') view.value = { ...g.view, x: g.view.x + dx, y: g.view.y + dy }
  if (g.kind === 'card') {
    const free = { ...g.box, x: g.box.x + (props.rtl ? -dx : dx) / view.value.k, y: g.box.y + dy / view.value.k }
    const lined = align(g.id, free, placed.value)
    drag.value = { id: g.id, x: lined.upright === null ? snap(free.x) : lined.x, y: lined.level === null ? snap(free.y) : lined.y, upright: lined.upright, level: lined.level }
  }
  if (g.kind === 'wire') {
    const to = toDrawing(view.value, at, props.rtl)
    const over = cardAt(boxes.value, to, 14)
    wire.value = { port: g.port, to, over: over && over !== START && over !== g.port.from ? over : null }
  }
}
function up(e: PointerEvent) {
  fingers.delete(e.pointerId)
  const g = gesture
  if (!g) return
  if (g.kind === 'pinch') { if (!fingers.size) drop(); return }
  if (g.kind === 'card' && drag.value) emit('move', drag.value.id, drag.value.x, drag.value.y)
  if (g.kind === 'wire' && g.moved && wire.value) {
    if (wire.value.over) emit('connect', wire.value.port, wire.value.over)
    else menu.value = { port: wire.value.port, at: spot(e), back: null }
  }
  if (g.kind === 'pan' && !g.moved && !(e.target as Element).closest('[data-node], .flow-tools, .flow-map')) {
    const line = props.editable ? lineAt(lines.value, toDrawing(view.value, spot(e), props.rtl), 12 / view.value.k) : undefined
    if (line) menu.value = { port: { from: line.from, out: line.out }, at: toScreen(view.value, line.middle, props.rtl), back: null }
    else emit('select', null)
  }
  drop()
}
function cancel(e: PointerEvent) { fingers.delete(e.pointerId); drop() }

const pick = (id: string) => { if (!quiet) emit('select', id) }
function openMenu(port: Port, el: HTMLElement) {
  if (quiet) return
  const a = el.getBoundingClientRect()
  const b = root.value!.getBoundingClientRect()
  menu.value = { port, at: { x: a.left - b.left + a.width / 2, y: a.bottom - b.top }, back: el }
}
function closeMenu() { menu.value?.back?.focus({ preventScroll: true }); menu.value = null }
function add(choice: Choice) { const port = menu.value!.port; menu.value = null; wanted = true; emit('add', port, choice) }
function linkTo(to: string | null) { const { port, back } = menu.value!; menu.value = null; emit('connect', port, to); back?.focus({ preventScroll: true }) }

// ---- keyboard
const STEPS: Record<string, [number, number]> = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }
function key(e: KeyboardEvent) {
  byKey = true
  quiet = false
  const id = (e.target as Element).closest('.flow-face')?.closest<HTMLElement>('[data-node]')?.dataset.node
  if (!id || menu.value) return
  const box = placed.value.get(id)!
  const step = STEPS[e.key]
  if (step) {
    e.preventDefault()
    const [sx, sy] = step
    if (e.shiftKey) { if (props.editable) emit('move', id, snap(box.x) + (props.rtl ? -sx : sx) * GRID, snap(box.y) + sy * GRID); return }
    const here = mirrorBox(box, props.rtl)
    const best = [...placed.value].filter(([other]) => other !== id).map(([other, b]) => {
      const m = mirrorBox(b, props.rtl)
      const dx = m.x + m.w / 2 - here.x - here.w / 2
      const dy = m.y + m.h / 2 - here.y - here.h / 2
      const along = dx * sx + dy * sy
      return { other, along, far: along + Math.abs(sx ? dy : dx) * 2 }
    }).filter((o) => o.along > 20).sort((a, b) => a.far - b.far)[0]
    if (best) focusCard(best.other)
    return
  }
  if (e.key === 'Enter') { e.preventDefault(); emit('open', id) }
  if (e.key === 'Escape') emit('select', null)
  if (!props.editable) return
  if ((e.key === 'Delete' || e.key === 'Backspace') && id !== START) { e.preventDefault(); const before = lines.value.find((r) => r.to === id)?.from ?? START; emit('remove', id); void nextTick(() => { if (!face(id)) focusCard(before) }) }
  if (e.key === '+') {
    const outs = outcomesOf(nodeOf(props.graph, id))
    const out = outs.find((o) => !nextOf(props.graph, { from: id, out: o })) ?? outs[0]
    const el = out && root.value!.querySelector<HTMLElement>(`[data-port="${id}:${out}"]`)
    if (el) { e.preventDefault(); openMenu({ from: id, out: out! }, el) }
  }
}
function focused(e: FocusEvent) { const id = (e.target as Element).closest<HTMLElement>('[data-node]')?.dataset.node; if (byKey && id) show(id) }

const at = (id: string) => { const b = mirrorBox(boxes.value.get(id)!, props.rtl); return { left: b.x, top: b.y } }
const states = (id: string) => ({ ...at(id), graph: props.graph, subject: props.subject, words: props.words, readOnly: !props.editable, selected: props.selected === id, target: wire.value?.over === id, mark: props.marks?.get(id), faint: Boolean(props.marks) && id !== START && !props.marks!.has(id), bad: props.bad?.get(id) ?? (0 as const) })
const wirePath = computed(() => {
  if (!wire.value) return ''
  const node = nodeOf(props.graph, wire.value.port.from)
  const outs = outcomesOf(node)
  const a = mirror(portPoint(boxes.value.get(wire.value.port.from)!, outs.indexOf(wire.value.port.out), outs.length), props.rtl)
  const b = mirror(wire.value.to, props.rtl)
  const bend = Math.max(40, Math.abs(b.y - a.y) / 2)
  return `M${a.x} ${a.y}C${a.x} ${a.y + bend} ${b.x} ${b.y - bend} ${b.x} ${b.y}`
})
const ways = computed(() => lines.value.map((r) => {
  const points = r.points.map((p) => mirror(p, props.rtl))
  const end = points.at(-1)!
  return { key: r.key, out: r.out, d: pathOf(points), tip: `M${end.x - 6} ${end.y - 9}L${end.x} ${end.y}L${end.x + 6} ${end.y - 9}` }
}))
const wayClass = (k: string) => (props.lit ? (props.lit.has(k) ? 'is-lit' : 'is-faint') : near.value === k || (menu.value && portKey(menu.value.port) === k) ? 'is-picked' : '')
const plus = computed(() => { const r = near.value && !drag.value && !wire.value && !menu.value ? lines.value.find((x) => x.key === near.value) : undefined; return r ? mirror(r.middle, props.rtl) : null })
defineExpose({ show, look })
</script>

<template>
  <div ref="root" class="flow-canvas" :class="{ 'can-edit': editable, 'is-busy': busy }" role="group" :aria-label="label" :aria-describedby="help" data-testid="flow-canvas"
    :style="{ backgroundPosition: `${view.x}px ${view.y}px`, backgroundSize: `${24 * view.k}px ${24 * view.k}px` }"
    @pointerdown="down" @pointermove="move" @pointerup="up" @pointercancel="cancel" @pointerleave="near = null" @keydown="key" @focusin="focused" @scroll="($event.currentTarget as HTMLElement).scrollTo(0, 0)">
    <p :id="help" class="sr-only">{{ editable ? t('الأسهم تنقلك بين الخطوات، + تضيف اللي بعدها، Enter يفتح الخطوة، Delete يمسحها، وShift مع الأسهم يحركها.', 'Arrow keys go between steps, + adds the next one, Enter opens a step, Delete removes it, Shift with an arrow moves it.') : t('الأسهم تنقلك بين الخطوات.', 'Arrow keys go between steps.') }}</p>
    <div class="flow-world" :style="{ transform: `translate(${view.x}px,${view.y}px) scale(${view.k})` }">
      <svg class="flow-lines" aria-hidden="true">
        <g v-for="w in ways" :key="w.key" class="flow-line" :class="[w.out, wayClass(w.key)]" :data-line="w.key"><path :d="w.d" /><path :d="w.tip" /></g>
        <path v-if="wire" class="flow-wire" :d="wirePath" />
        <path v-if="drag && drag.upright !== null" class="flow-guide" :d="`M${rtl ? -drag.upright : drag.upright} -99999V99999`" /><path v-if="drag && drag.level !== null" class="flow-guide" :d="`M-99999 ${drag.level}H99999`" />
      </svg>
      <FlowCard v-bind="states(START)" @press="press" @pick="pick" @port="openMenu" @wire="pressPort" />
      <FlowCard v-for="n in inOrder" :key="n.id" :node="n" :number="order.get(n.id)" v-bind="states(n.id)" @press="press" @pick="pick" @port="openMenu" @wire="pressPort" />
      <span v-if="plus" class="flow-add" aria-hidden="true" :style="{ left: `${plus.x}px`, top: `${plus.y}px` }">+</span>
    </div>
    <div class="flow-tools" @pointerdown.stop>
      <button type="button" :aria-label="t('كبّر', 'Zoom in')" @click="zoom(1.25)"><Plus :size="17" /></button><output :aria-label="t('حجم العرض', 'Zoom')">{{ Math.round(view.k * 100) }}%</output><button type="button" :aria-label="t('صغّر', 'Zoom out')" @click="zoom(0.8)"><Minus :size="17" /></button><button type="button" :aria-label="t('وريني الفلو كله', 'Show the whole flow')" @click="look()"><Maximize :size="17" /></button>
    </div>
    <FlowMinimap v-if="boxes.size > 7 && room.w >= 640" :boxes="boxes" :tones="tones" :view="view" :room="room" :rtl="rtl" @go="(p) => (view = { ...view, x: room.w / 2 - p.x * view.k, y: room.h / 2 - p.y * view.k })" />
    <FlowNext v-if="menu && editable" :key="portKey(menu.port)" :graph="graph" :port="menu.port" :subject="subject" :main="main" :words="words" :at="menu.at" :room="room" @add="add" @link="linkTo" @close="closeMenu" />
  </div>
</template>
