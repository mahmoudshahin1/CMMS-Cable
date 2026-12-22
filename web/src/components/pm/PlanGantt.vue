<script setup lang="ts">
import { computed, ref } from 'vue'
import { RouterLink } from 'vue-router'
import type { Plan, ScheduleLine } from '../../api/pm'
import { isoForDepartment } from '../../lib/isoLookup'
import { addDays, dayDiff, marksOf, type Mark } from '../../lib/pmPlans'
import { departmentLabel } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'
import IsoIcon from '../IsoIcon.vue'

// Machines down the side, time across. A bar runs from the day its order opens to the day it is due;
// a late one keeps growing until today.
const props = defineProps<{ lines: ScheduleLine[]; plans: Record<string, Plan>; today: string; canPlan: boolean }>()
const emit = defineEmits<{ pick: [{ lines: ScheduleLine[]; day: string; date?: string }] }>()
const locale = useLocaleStore()
const ar = computed(() => locale.locale === 'ar')
const tx = (a: string, e: string) => (ar.value ? a : e)
const SPANS = [{ days: 35, px: 26, ar: 'شهر', en: 'Month' }, { days: 95, px: 11, ar: '3 شهور', en: '3 months' }, { days: 370, px: 3.4, ar: 'سنة', en: 'Year' }]
const span = ref(1)
const PAST = 14
const px = computed(() => SPANS[span.value]!.px)
const total = computed(() => PAST + SPANS[span.value]!.days)
const from = computed(() => addDays(props.today, -PAST))
const to = computed(() => addDays(from.value, total.value - 1))
const at = (day: string) => dayDiff(from.value, day) * px.value
const text = (day: string, o: Intl.DateTimeFormatOptions) => new Date(`${day}T12:00:00Z`).toLocaleDateString(ar.value ? 'ar-EG-u-nu-latn' : 'en-GB', { ...o, timeZone: 'UTC' })
const months = computed(() => {
  const out: { day: string; x: number; w: number }[] = []
  for (let d = from.value; d <= to.value;) { const next = addDays(`${d.slice(0, 7)}-28`, 4).slice(0, 8) + '01'; const end = next > to.value ? addDays(to.value, 1) : next; out.push({ day: d, x: at(d), w: at(end) - at(d) }); d = next }
  return out
})
const ticks = computed(() => (span.value === 2 ? [] : Array.from({ length: total.value }, (_, i) => addDays(from.value, i)).filter((d) => span.value === 0 || new Date(d).getUTCDay() === 6)))
type Bar = Mark & { x: number; w: number; line: ScheduleLine; name: string }
const LANE = 22
const groups = computed(() => {
  const machines = new Map<string, { id: string; code: string; name: string; department: string; lanes: Bar[][] }>()
  for (const line of props.lines) {
    const plan = props.plans[line.plan]
    if (!plan?.every_count) continue
    const row = machines.get(line.machine) ?? { id: line.machine, code: line.code, name: line.machine_name, department: line.department, lanes: [] }
    machines.set(line.machine, row)
    row.lanes.push(marksOf(line, plan, props.today, from.value, to.value).concat(line.due < from.value ? [{ day: line.due, kind: 'late' }] : []).map((m) => {
      const start = m.kind === 'done' ? m.day : m.kind === 'late' ? m.day : addDays(m.day, -plan.lead_days)
      const end = m.kind === 'late' ? props.today : m.day
      const x = Math.max(0, at(start)); const w = Math.max(at(addDays(end, 1)) - x, 9)
      return { ...m, x, w, line, name: ar.value ? plan.name_ar : plan.name_en }
    }))
  }
  const byDept = new Map<string, { id: string; code: string; name: string; department: string; lanes: Bar[][] }[]>()
  for (const row of [...machines.values()].sort((a, b) => a.code.localeCompare(b.code))) byDept.set(row.department, [...(byDept.get(row.department) ?? []), row])
  return [...byDept].sort(([a], [b]) => a.localeCompare(b))
})
const KIND = computed(() => ({ late: tx('متأخرة', 'Late'), order: tx('أمرها اتعمل', 'Order made'), due: tx('ميعادها الجاي', 'Next date'), expected: tx('متوقعة بعد كده', 'Expected after'), done: tx('اتعملت', 'Done') }))
const tip = (b: Bar) => `${b.line.code} · ${b.name}\n${KIND.value[b.kind]}: ${text(b.day, { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' })}`

// Pull the bar along the line to pick another day; letting go asks for the reason.
const drag = ref<{ key: string; x0: number; days: number } | null>(null)
const keyOf = (b: Bar) => `${b.line.plan}|${b.line.machine}|${b.kind}`
const canDrag = (b: Bar) => props.canPlan && (b.kind === 'due' || b.kind === 'order' || b.kind === 'late')
function down(e: PointerEvent, b: Bar) { if (canDrag(b) && e.button === 0) { drag.value = { key: keyOf(b), x0: e.clientX, days: 0 }; (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId) } }
function pull(e: PointerEvent) { if (drag.value) drag.value.days = Math.round(((e.clientX - drag.value.x0) * (ar.value ? -1 : 1)) / px.value) }
function up(b: Bar) {
  const days = drag.value?.days ?? 0
  drag.value = null
  const base = b.kind === 'late' ? props.today : b.day
  const date = addDays(base, days)
  emit('pick', days && date >= props.today ? { lines: [b.line], day: b.day, date } : { lines: [b.line], day: b.day })
}
const moved = (b: Bar) => (drag.value?.key === keyOf(b) ? drag.value.days : 0)
</script>

<template>
  <div class="surface-card overflow-hidden">
    <header class="flex flex-wrap items-center gap-2 p-3">
      <button v-for="(s, i) in SPANS" :key="s.days" type="button" class="chip" :class="{ 'is-on': span === i }" @click="span = i">{{ tx(s.ar, s.en) }}</button>
      <slot />
    </header>
    <p v-if="!groups.length" class="border-t border-slate-100 p-10 text-center text-sm text-slate-500">{{ tx('مفيش مواعيد هنا.', 'No dates here.') }}</p>
    <div v-else class="table-scroll max-h-[70vh] overflow-auto border-t border-slate-100">
      <div class="relative" :style="{ width: `calc(var(--side) + ${total * px}px)` }">
        <div class="head">
          <span class="side !bg-slate-50 text-xs font-bold text-slate-600">{{ tx('الماكينة', 'Machine') }}</span>
          <div class="relative h-11 flex-1 bg-slate-50">
            <span v-for="m in months" :key="m.day" class="month" :style="{ insetInlineStart: `${m.x}px`, width: `${m.w}px` }">{{ m.w > 70 ? text(m.day, { month: 'long', year: span === 2 ? undefined : 'numeric' }) : m.w > 26 ? text(m.day, { month: 'short' }) : '' }}</span>
            <span v-for="d in ticks" :key="d" class="tick" :style="{ insetInlineStart: `${at(d)}px`, width: `${px * (span ? 7 : 1)}px` }">{{ Number(d.slice(8)) }}</span>
          </div>
        </div>
        <template v-for="[dept, rows] in groups" :key="dept">
          <div class="flex bg-slate-100/80"><span class="side !bg-slate-100 !py-1.5 text-xs font-extrabold text-brand-navy"><IsoIcon :name="isoForDepartment(dept)" :size="22" />{{ departmentLabel(dept, locale.locale) }}</span></div>
          <div v-for="row in rows" :key="row.id" class="flex border-t border-slate-100">
            <RouterLink :to="`/machines/${row.id}`" class="side" :title="row.name"><span class="code-plate">{{ row.code }}</span></RouterLink>
            <div class="lanes" :style="{ height: `${row.lanes.length * LANE + 10}px`, '--week': `${px * 7}px` }">
              <template v-for="(lane, li) in row.lanes" :key="li">
                <button v-for="b in lane" :key="`${b.kind}${b.day}`" type="button" class="pm-mark bar" :class="[b.kind, { pulling: moved(b) }]" :title="tip(b)" :style="{ insetInlineStart: `${b.x + moved(b) * px}px`, width: `${b.w}px`, top: `${li * LANE + 6}px`, touchAction: canDrag(b) ? 'pan-y' : undefined }" @pointerdown="down($event, b)" @pointermove="pull" @pointerup="drag && up(b)" @pointercancel="drag = null" @click="!canDrag(b) && emit('pick', { lines: [b.line], day: b.day })" @keydown.enter.prevent="emit('pick', { lines: [b.line], day: b.day })"><span v-if="b.w > 60">{{ b.name }}</span><i v-if="moved(b)" class="flag">{{ text(addDays(b.kind === 'late' ? today : b.day, moved(b)), { day: 'numeric', month: 'short' }) }}</i></button>
              </template>
            </div>
          </div>
        </template>
        <span class="today" :style="{ insetInlineStart: `calc(var(--side) + ${at(today) + px / 2}px)` }" aria-hidden="true"></span>
      </div>
    </div>
  </div>
</template>

<style scoped>
.table-scroll { --side: 132px; }
.head { position: sticky; top: 0; z-index: 4; display: flex; border-bottom: 1px solid #e2e8f0; }
.side { position: sticky; inset-inline-start: 0; z-index: 3; display: flex; flex: none; align-items: center; gap: .4rem; width: var(--side); padding: .4rem .7rem; background: #fff; white-space: nowrap; }
.month { position: absolute; top: 0; height: 22px; padding-inline-start: 6px; overflow: hidden; border-inline-start: 1px solid #dbe3ee; font-size: 11px; font-weight: 800; line-height: 22px; color: #082957; white-space: nowrap; }
.tick { position: absolute; bottom: 0; height: 20px; border-inline-start: 1px solid #e2e8f0; font-size: 10.5px; line-height: 20px; text-align: center; color: #64748b; }
.lanes { position: relative; flex: 1; overflow: hidden; }
.bar { position: absolute; height: 17px; }
.bar.pulling { z-index: 2; overflow: visible; cursor: grabbing; }
.flag { position: absolute; inset-inline-start: 0; top: -2px; padding: 1px 6px; border-radius: 5px; background: #0B2A5B; color: #fff; font-size: 11px; font-style: normal; font-weight: 800; white-space: nowrap; }
.today { position: absolute; top: 22px; bottom: 0; z-index: 2; width: 2px; background: #F04E37; pointer-events: none; }
@media (max-width: 639px) { .table-scroll { --side: 104px; } }
</style>
