<script setup lang="ts">
import { computed, ref } from 'vue'
import { ChevronLeft, ChevronRight } from 'lucide-vue-next'
import type { Plan, ScheduleLine } from '../../api/pm'
import { addDays, addEvery, marksOf, type MarkKind } from '../../lib/pmPlans'
import { useLocaleStore } from '../../stores/locale'

// The month as a wall calendar. Machines of one plan on one day share one label.
export type Pick = { lines: ScheduleLine[]; day: string; date?: string }
const props = defineProps<{ lines: ScheduleLine[]; plans: Record<string, Plan>; today: string; canPlan: boolean }>()
const emit = defineEmits<{ pick: [Pick] }>()
const locale = useLocaleStore()
const ar = computed(() => locale.locale === 'ar')
const tx = (a: string, e: string) => (ar.value ? a : e)
const month = ref(`${props.today.slice(0, 7)}-01`)
const from = computed(() => addDays(month.value, -((new Date(month.value).getUTCDay() + 1) % 7))) // weeks start on Saturday
const days = computed(() => { const next = addEvery(month.value, 1, 'month'); const n = Math.ceil((Date.parse(next) - Date.parse(from.value)) / 864e5 / 7) * 7; return Array.from({ length: n }, (_, i) => addDays(from.value, i)) })
const title = computed(() => new Date(`${month.value}T12:00:00Z`).toLocaleDateString(ar.value ? 'ar-EG-u-nu-latn' : 'en-GB', { month: 'long', year: 'numeric', timeZone: 'UTC' }))
const weekdays = computed(() => days.value.slice(0, 7).map((d) => new Date(`${d}T12:00:00Z`).toLocaleDateString(ar.value ? 'ar-EG' : 'en-GB', { weekday: 'short', timeZone: 'UTC' })))
type Group = { key: string; plan: string; kind: MarkKind; lines: ScheduleLine[]; text: string }
const ORDER: MarkKind[] = ['late', 'order', 'due', 'expected', 'done']
const cells = computed(() => {
  const map: Record<string, Record<string, Group>> = {}
  for (const line of props.lines) for (const m of marksOf(line, props.plans[line.plan], props.today, days.value[0]!, days.value.at(-1)!)) {
    const key = `${m.kind}|${line.plan}`
    const group = ((map[m.day] ??= {})[key] ??= { key, plan: line.plan, kind: m.kind, lines: [], text: '' })
    group.lines.push(line)
  }
  return Object.fromEntries(Object.entries(map).map(([day, groups]) => [day, Object.values(groups).map((g) => ({ ...g, text: `${g.lines.length === 1 ? g.lines[0]!.code : `${g.lines.length} ${tx('ماكينة', 'machines')}`} · ${(ar.value ? props.plans[g.plan]?.name_ar : props.plans[g.plan]?.name_en) ?? ''}` })).sort((a, b) => ORDER.indexOf(a.kind) - ORDER.indexOf(b.kind))]))
})
const movable = (g: Group) => props.canPlan && g.lines.length === 1 && ['late', 'order', 'due'].includes(g.kind)
const dragged = ref<ScheduleLine | null>(null)
const over = ref('')
function drop(day: string) { if (dragged.value && day >= props.today && day !== dragged.value.due) emit('pick', { lines: [dragged.value], day, date: day }); dragged.value = null; over.value = '' }
const all = (day: string) => [...new Set((cells.value[day] ?? []).flatMap((g) => g.lines))]
</script>

<template>
  <div class="surface-card overflow-hidden">
    <header class="flex flex-wrap items-center gap-2 p-3">
      <button type="button" class="btn-outline !px-2.5" :aria-label="tx('الشهر اللي فات', 'Previous month')" @click="month = addEvery(month, -1, 'month')"><component :is="ar ? ChevronRight : ChevronLeft" :size="16" /></button>
      <h2 class="min-w-32 text-center font-extrabold text-brand-navy">{{ title }}</h2>
      <button type="button" class="btn-outline !px-2.5" :aria-label="tx('الشهر الجاي', 'Next month')" @click="month = addEvery(month, 1, 'month')"><component :is="ar ? ChevronLeft : ChevronRight" :size="16" /></button>
      <button v-if="month.slice(0, 7) !== today.slice(0, 7)" type="button" class="btn-outline" @click="month = `${today.slice(0, 7)}-01`">{{ tx('النهارده', 'Today') }}</button>
      <slot />
    </header>
    <div class="grid grid-cols-7 border-t border-slate-100 bg-slate-50 text-center text-xs font-bold text-slate-600"><span v-for="d in weekdays" :key="d" class="py-2">{{ d }}</span></div>
    <div class="grid grid-cols-7">
      <div v-for="day in days" :key="day" class="day" :class="{ out: day.slice(0, 7) !== month.slice(0, 7), 'is-over': over === day }" :data-day="day" @dragover.prevent="over = dragged && day >= today ? day : ''" @drop.prevent="drop(day)">
        <button type="button" class="num" :class="{ now: day === today }" :disabled="!cells[day]" :aria-label="day" @click="emit('pick', { lines: all(day), day })">{{ Number(day.slice(8)) }}</button>
        <button v-for="g in (cells[day] ?? []).slice(0, 3)" :key="g.key" type="button" class="pm-mark" :class="g.kind" :title="g.text" :draggable="movable(g)" @dragstart="dragged = g.lines[0]!" @dragend="dragged = null; over = ''" @click="emit('pick', { lines: g.lines, day })"><span class="max-sm:hidden">{{ g.text }}</span><b class="sm:hidden">{{ g.lines.length }}</b></button>
        <button v-if="(cells[day]?.length ?? 0) > 3" type="button" class="text-[11px] font-bold text-brand hover:underline" @click="emit('pick', { lines: all(day), day })">+{{ cells[day]!.length - 3 }}</button>
      </div>
    </div>
  </div>
</template>

<style scoped>
.day { display: flex; flex-direction: column; gap: 3px; min-width: 0; min-height: 104px; padding: 4px; border-top: 1px solid #eef2f7; border-inline-start: 1px solid #eef2f7; }
.day:nth-child(7n + 1) { border-inline-start: 0; }
.out { background: #f8fafc; }
.out > * { opacity: .55; }
.is-over { background: #e8f0fc; }
.num { align-self: flex-start; min-width: 24px; height: 24px; border-radius: 999px; font-size: 12px; font-weight: 700; color: #334155; }
.num.now { background: #0C4595; color: #fff; }
@media (max-width: 639px) { .day { min-height: 68px; } }
</style>
