<script setup lang="ts">
import { computed, ref } from 'vue'
import { useLocaleStore } from '../../stores/locale'
import { statusLabel } from '../../lib/workOrders'
import { BOARD_COLUMNS, type BoardStatus } from '../../lib/woBoard'
import WoCard, { type BoardWorkOrder } from './WoCard.vue'

const props = defineProps<{
  rows: BoardWorkOrder[]
  targetsFor: (wo: BoardWorkOrder) => BoardStatus[]
}>()
const emit = defineEmits<{ open: [id: string]; move: [id: string, to: BoardStatus] }>()

const locale = useLocaleStore()
const t = locale.t
const hoverColumn = ref<BoardStatus | null>(null)
const dragging = ref<BoardWorkOrder | null>(null)

const columns = computed(() => BOARD_COLUMNS.map((status) => ({
  status,
  items: props.rows.filter((row) => row.status === status),
})))

const columnTone: Record<BoardStatus, string> = {
  open: 'border-t-sky-400', assigned: 'border-t-indigo-400', inProgress: 'border-t-amber-400', pendingParts: 'border-t-orange-400',
  completed: 'border-t-emerald-400', verified: 'border-t-teal-500', verifiedClosed: 'border-t-slate-400',
}

/** While dragging, only columns this user may drop into light up. */
const droppable = computed(() => new Set(dragging.value ? props.targetsFor(dragging.value) : []))

function onDragStart(event: DragEvent) {
  const id = (event.target as HTMLElement | null)?.closest('[data-wo-id]')?.getAttribute('data-wo-id')
  dragging.value = props.rows.find((row) => row.id === id) ?? null
}
function onDragOver(event: DragEvent, status: BoardStatus) {
  if (!droppable.value.has(status)) return
  event.preventDefault() // allow drop
  hoverColumn.value = status
}
function onDrop(event: DragEvent, status: BoardStatus) {
  event.preventDefault()
  const id = event.dataTransfer?.getData('text/plain') || dragging.value?.id
  hoverColumn.value = null
  dragging.value = null
  if (id) emit('move', id, status)
}
function onDragEnd() { hoverColumn.value = null; dragging.value = null }
</script>

<template>
  <div
    class="table-scroll -mx-1 flex snap-x snap-mandatory gap-3 overflow-x-auto px-1 pb-3"
    role="list"
    :aria-label="t('woViews.board')"
    @dragstart="onDragStart"
    @dragend="onDragEnd"
  >
    <section
      v-for="column in columns"
      :key="column.status"
      role="listitem"
      class="flex w-[78vw] shrink-0 snap-start flex-col rounded-2xl border border-t-4 bg-slate-50/80 sm:w-72"
      :class="[columnTone[column.status], hoverColumn === column.status ? 'ring-2 ring-brand/50' : '', dragging && !droppable.has(column.status) && dragging.status !== column.status ? 'opacity-50' : '']"
      :data-column="column.status"
      @dragover="onDragOver($event, column.status)"
      @dragleave="hoverColumn = hoverColumn === column.status ? null : hoverColumn"
      @drop="onDrop($event, column.status)"
    >
      <header class="flex items-center justify-between gap-2 px-3 py-2.5">
        <h3 class="text-sm font-extrabold text-brand-navy">{{ statusLabel(column.status, locale.locale) }}</h3>
        <span class="rounded-full bg-white px-2 py-0.5 text-xs font-bold text-slate-600 shadow-sm">{{ column.items.length }}</span>
      </header>
      <div class="flex max-h-[68vh] min-h-24 flex-col gap-2 overflow-y-auto px-2 pb-2">
        <WoCard
          v-for="wo in column.items"
          :key="wo.id"
          :wo="wo"
          :targets="targetsFor(wo)"
          :draggable="targetsFor(wo).length > 0"
          @open="emit('open', $event)"
          @move="(id, to) => emit('move', id, to)"
        />
        <p v-if="!column.items.length" class="py-6 text-center text-xs text-slate-400">
          {{ dragging && droppable.has(column.status) ? t('woViews.dropHere') : t('woViews.cardsEmpty') }}
        </p>
      </div>
    </section>
  </div>
</template>
