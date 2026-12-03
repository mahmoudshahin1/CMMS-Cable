<script setup lang="ts">
import { computed, ref } from 'vue'
import { ChevronLeft, ChevronRight } from 'lucide-vue-next'
import { useLocaleStore } from '../../stores/locale'
import { calendarMonthGrid, cairoDateKey, isOverdue } from '../../lib/woBoard'
import WoCard, { type BoardWorkOrder } from './WoCard.vue'
import type { BoardStatus } from '../../lib/woBoard'

const props = defineProps<{
  rows: BoardWorkOrder[]
  targetsFor: (wo: BoardWorkOrder) => BoardStatus[]
}>()
const emit = defineEmits<{ open: [id: string]; move: [id: string, to: BoardStatus] }>()

const locale = useLocaleStore()
const t = locale.t
const MAX_CHIPS = 3

const todayKey = cairoDateKey(new Date())
const [ty, tm] = todayKey.split('-').map(Number)
const year = ref(ty)
const month = ref(tm) // 1–12
const selected = ref<string | null>(null)

const grid = computed(() => calendarMonthGrid(year.value, month.value, props.rows))
const intlLocale = computed(() => (locale.locale === 'ar' ? 'ar-EG' : 'en-GB'))
const monthTitle = computed(() => new Intl.DateTimeFormat(intlLocale.value, { month: 'long', year: 'numeric', timeZone: 'UTC' })
  .format(new Date(Date.UTC(year.value, month.value - 1, 15))))
// Saturday-first weekday headers (1 Aug 2026 is a Saturday).
const weekdays = computed(() => Array.from({ length: 7 }, (_, i) => new Intl.DateTimeFormat(intlLocale.value, { weekday: 'short', timeZone: 'UTC' })
  .format(new Date(Date.UTC(2026, 7, 1 + i, 12)))))
const selectedCell = computed(() => grid.value.find((cell) => cell.date === selected.value) ?? null)

function shift(delta: number) {
  const m = month.value - 1 + delta
  year.value += Math.floor(m / 12)
  month.value = ((m % 12) + 12) % 12 + 1
  selected.value = null
}
function goToday() { year.value = ty; month.value = tm; selected.value = todayKey }
function formatDay(date: string) {
  return new Intl.DateTimeFormat(intlLocale.value, { weekday: 'long', day: 'numeric', month: 'long', timeZone: 'UTC' }).format(new Date(`${date}T12:00:00Z`))
}
</script>

<template>
  <div class="grid gap-4 xl:grid-cols-[1fr_340px]">
    <section class="surface-card overflow-hidden p-3 sm:p-4" :aria-label="t('woViews.calendar')">
      <header class="mb-3 flex items-center justify-between gap-2">
        <div class="flex items-center gap-1">
          <button type="button" class="grid h-8 w-8 place-items-center rounded-lg border border-slate-200 hover:bg-slate-50" :aria-label="t('woViews.prevMonth')" @click="shift(-1)"><ChevronRight v-if="locale.locale === 'ar'" :size="16" /><ChevronLeft v-else :size="16" /></button>
          <button type="button" class="grid h-8 w-8 place-items-center rounded-lg border border-slate-200 hover:bg-slate-50" :aria-label="t('woViews.nextMonth')" @click="shift(1)"><ChevronLeft v-if="locale.locale === 'ar'" :size="16" /><ChevronRight v-else :size="16" /></button>
        </div>
        <h3 class="text-base font-extrabold text-brand-navy">{{ monthTitle }}</h3>
        <button type="button" class="chip" @click="goToday">{{ t('woViews.today') }}</button>
      </header>

      <div class="grid grid-cols-7 gap-px overflow-hidden rounded-xl border border-slate-200 bg-slate-200 text-xs">
        <div v-for="name in weekdays" :key="name" class="bg-slate-50 px-1 py-2 text-center font-bold text-slate-500">{{ name }}</div>
        <button
          v-for="cell in grid"
          :key="cell.date"
          type="button"
          class="flex min-h-[64px] flex-col gap-1 bg-white p-1 text-start transition hover:bg-brand-50/60 sm:min-h-[92px] sm:p-1.5"
          :class="[!cell.inMonth ? 'bg-slate-50 text-slate-400' : '', selected === cell.date ? 'ring-2 ring-inset ring-brand' : '']"
          :data-date="cell.date"
          @click="selected = cell.date"
        >
          <span class="grid h-6 w-6 place-items-center rounded-full text-[12px] font-bold" :class="cell.date === todayKey ? 'bg-accent text-white' : ''">{{ cell.day }}</span>
          <span
            v-for="wo in cell.items.slice(0, MAX_CHIPS)"
            :key="wo.id"
            class="hidden truncate rounded px-1 py-0.5 text-[10.5px] font-semibold sm:block"
            :class="isOverdue(wo) ? 'bg-red-100 text-red-800' : 'bg-brand-50 text-brand-dark'"
            dir="auto"
          >{{ wo.machineCode }} · {{ wo.title }}</span>
          <span v-if="cell.items.length > MAX_CHIPS" class="hidden text-[10.5px] font-bold text-slate-500 sm:block">{{ t('woViews.more').replace('{n}', String(cell.items.length - MAX_CHIPS)) }}</span>
          <!-- phones: a dot count instead of chips -->
          <span v-if="cell.items.length" class="mt-auto rounded-full px-1.5 text-center text-[10px] font-extrabold sm:hidden" :class="cell.items.some((w) => isOverdue(w)) ? 'bg-red-100 text-red-700' : 'bg-brand-50 text-brand-dark'">{{ cell.items.length }}</span>
        </button>
      </div>
    </section>

    <aside class="surface-card p-4" aria-live="polite">
      <template v-if="selectedCell">
        <h3 class="mb-3 text-sm font-extrabold text-brand-navy">{{ t('woViews.dayTitle').replace('{date}', formatDay(selectedCell.date)) }}</h3>
        <div class="flex flex-col gap-2">
          <WoCard v-for="wo in selectedCell.items" :key="wo.id" :wo="wo" :targets="targetsFor(wo)" @open="emit('open', $event)" @move="(id, to) => emit('move', id, to)" />
          <p v-if="!selectedCell.items.length" class="text-sm text-slate-500">{{ t('woViews.dayEmpty') }}</p>
        </div>
      </template>
      <p v-else class="text-sm text-slate-500">{{ t('woViews.dayEmpty') }}</p>
    </aside>
  </div>
</template>
