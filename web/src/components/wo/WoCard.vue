<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { Camera, CalendarClock, MessageSquare, MoveRight } from 'lucide-vue-next'
import { useLocaleStore } from '../../stores/locale'
import { formatDateTime, priorityInfo, shortId, statusLabel } from '../../lib/workOrders'
import { isOverdue, type BoardStatus } from '../../lib/woBoard'

export type BoardWorkOrder = {
  id: string
  title: string
  status: string
  priority: string
  due_at: string | null
  machineCode: string
  assigneeName: string | null
  photos: number
  comments: number
}

const props = defineProps<{
  wo: BoardWorkOrder
  /** Columns this user may move the card to (from allowedTargets). */
  targets: BoardStatus[]
  draggable?: boolean
}>()
const emit = defineEmits<{ open: [id: string]; move: [id: string, to: BoardStatus] }>()

const locale = useLocaleStore()
const t = locale.t
const menuOpen = ref(false)
const overdue = computed(() => isOverdue(props.wo))
const priority = computed(() => priorityInfo(props.wo.priority, locale.locale))
const priorityBar: Record<string, string> = { critical: 'bg-red-500', high: 'bg-orange-400', medium: 'bg-amber-300', low: 'bg-slate-300' }
const initials = computed(() => (props.wo.assigneeName ?? '').split(/\s+/).filter(Boolean).slice(0, 2).map((p) => p[0]).join('').toUpperCase())

function onDragStart(event: DragEvent) {
  event.dataTransfer?.setData('text/plain', props.wo.id)
  if (event.dataTransfer) event.dataTransfer.effectAllowed = 'move'
}
// The menu is teleported to <body> with fixed positioning so the board
// column's scroll container cannot clip it.
const menuButton = ref<HTMLButtonElement | null>(null)
const menuStyle = ref<Record<string, string>>({})
function toggleMenu() {
  if (menuOpen.value) { menuOpen.value = false; return }
  const rect = menuButton.value?.getBoundingClientRect()
  if (rect) {
    const rtl = document.documentElement.dir === 'rtl'
    menuStyle.value = {
      top: `${Math.min(rect.bottom + 4, window.innerHeight - 220)}px`,
      ...(rtl ? { left: `${Math.max(rect.left, 8)}px` } : { right: `${Math.max(window.innerWidth - rect.right, 8)}px` }),
    }
  }
  menuOpen.value = true
}
function closeMenu() { menuOpen.value = false }
onMounted(() => { window.addEventListener('click', closeMenu); window.addEventListener('scroll', closeMenu, true) })
onUnmounted(() => { window.removeEventListener('click', closeMenu); window.removeEventListener('scroll', closeMenu, true) })
function pick(to: BoardStatus) {
  menuOpen.value = false
  emit('move', props.wo.id, to)
}
</script>

<template>
  <article
    class="group relative shrink-0 overflow-hidden rounded-xl border border-slate-200 bg-white p-3 ps-4 shadow-sm transition hover:border-brand/40 hover:shadow-md"
    :class="draggable ? 'cursor-grab active:cursor-grabbing' : ''"
    :draggable="draggable"
    :data-wo-id="wo.id"
    @dragstart="onDragStart"
  >
    <span class="absolute inset-y-0 start-0 w-1.5" :class="priorityBar[wo.priority] ?? 'bg-slate-300'" :title="priority.label"></span>

    <div class="flex items-start justify-between gap-2">
      <button type="button" class="min-w-0 text-start" @click="emit('open', wo.id)">
        <p class="font-mono text-[11px] font-semibold text-brand-dark" dir="ltr">#{{ shortId(wo.id) }} · {{ wo.machineCode }}</p>
        <p class="mt-0.5 line-clamp-2 text-sm font-bold text-slate-800" dir="auto">{{ wo.title }}</p>
      </button>
      <div class="shrink-0">
        <button
          ref="menuButton"
          type="button"
          class="grid h-7 w-7 place-items-center rounded-lg text-slate-400 transition hover:bg-slate-100 hover:text-brand"
          :aria-label="t('woViews.moveMenuLabel')"
          :title="t('woViews.moveTo')"
          :aria-expanded="menuOpen"
          data-move-menu
          @click.stop="toggleMenu"
        ><MoveRight :size="15" class="rtl:rotate-180" /></button>
        <Teleport to="body">
        <div
          v-if="menuOpen"
          class="fixed z-[60] w-52 rounded-xl border border-slate-200 bg-white p-1.5 text-sm shadow-xl"
          :style="menuStyle"
          :dir="locale.direction"
          role="menu"
          @click.stop
        >
          <p class="px-2 py-1 text-[11px] font-bold text-slate-400">{{ t('woViews.moveTo') }}</p>
          <button
            v-for="to in targets"
            :key="to"
            type="button"
            role="menuitem"
            class="block w-full rounded-lg px-2 py-1.5 text-start font-semibold text-slate-700 hover:bg-brand-50"
            @click="pick(to)"
          >{{ statusLabel(to, locale.locale) }}</button>
          <p v-if="!targets.length" class="px-2 py-1.5 text-xs text-slate-500">{{ t('woViews.noMoves') }}</p>
        </div>
        </Teleport>
      </div>
    </div>

    <div class="mt-2 flex flex-wrap items-center gap-1.5 text-[11px]">
      <span v-if="wo.due_at" class="inline-flex items-center gap-1 rounded-full px-2 py-0.5 font-semibold" :class="overdue ? 'bg-red-50 text-red-700' : 'bg-slate-100 text-slate-600'" :title="formatDateTime(wo.due_at, locale.locale)">
        <CalendarClock :size="12" />{{ overdue ? t('woViews.overdue') : formatDateTime(wo.due_at, locale.locale) }}
      </span>
      <span v-if="wo.photos" class="inline-flex items-center gap-0.5 rounded-full bg-sky-50 px-1.5 py-0.5 font-semibold text-sky-700"><Camera :size="12" />{{ wo.photos }}</span>
      <span v-if="wo.comments" class="inline-flex items-center gap-0.5 rounded-full bg-indigo-50 px-1.5 py-0.5 font-semibold text-indigo-700"><MessageSquare :size="12" />{{ wo.comments }}</span>
      <span
        v-if="initials"
        class="ms-auto grid h-6 w-6 place-items-center rounded-full bg-gradient-to-br from-brand to-accent text-[10px] font-extrabold text-white"
        :title="wo.assigneeName ?? ''"
      >{{ initials }}</span>
    </div>
  </article>
</template>
