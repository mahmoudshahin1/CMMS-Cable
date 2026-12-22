<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { AlarmClock, CalendarClock, CalendarDays, ChartNoAxesGantt, CircleCheckBig, ClipboardList, Copy, List, Pencil, Plus, Trash2, Wrench, X } from 'lucide-vue-next'
import { fetchBoard, moveDate, orderNow, setPlan, type Board, type Plan, type ScheduleLine } from '../api/pm'
import { liveChannel, supabase } from '../api/supabase'
import Notices from '../components/admin/Notices.vue'
import IsoIcon from '../components/IsoIcon.vue'
import PlanCalendar from '../components/pm/PlanCalendar.vue'
import PlanEditor from '../components/pm/PlanEditor.vue'
import PlanGantt from '../components/pm/PlanGantt.vue'
import PlanLine from '../components/pm/PlanLine.vue'
import StatTile from '../components/StatTile.vue'
import { useSave } from '../lib/adminUi'
import { createLiveRefresh } from '../lib/liveRefresh'
import { bucketOf, everyText, onTime, STARTERS, type Bucket, type Starter } from '../lib/pmPlans'
import { departmentLabel } from '../lib/workOrders'
import { useConfigStore } from '../stores/config'
import { useLocaleStore } from '../stores/locale'

// Preventive maintenance: what is due and when, and the plans behind it.
// Orders make themselves; nothing here has to be pressed for that.
const locale = useLocaleStore()
const config = useConfigStore()
const { busy, error, notice, run, tx } = useSave()
const ar = computed(() => locale.locale === 'ar')
const canPlan = computed(() => config.can('pm_manage'))

const board = ref<Board | null>(null)
type Tab = 'calendar' | 'gantt' | 'list' | 'plans'
const KEY = 'cmms.pm.view'
const stored = localStorage.getItem(KEY) as Tab | null
const tab = ref<Tab>(stored && ['calendar', 'gantt', 'list'].includes(stored) ? stored : 'calendar')
function show(next: Tab) { tab.value = next; if (next !== 'plans') localStorage.setItem(KEY, next) }
const tabs = computed(() => [
  { key: 'calendar' as const, label: tx('كالندر', 'Calendar'), icon: CalendarDays },
  { key: 'gantt' as const, label: tx('جانت شارت', 'Gantt chart'), icon: ChartNoAxesGantt },
  { key: 'list' as const, label: tx('قايمة', 'List'), icon: List },
  { key: 'plans' as const, label: tx('الخطط', 'Plans'), icon: ClipboardList },
])
const bucket = ref<Bucket | ''>('')
const department = ref('')
const editor = ref<{ plan?: Plan | null; copy?: boolean; starter?: Starter | null } | null>(null)
const choosing = ref(false)
const removing = ref('')

const load = async () => { board.value = await fetchBoard(); if (!board.value.plans.length && canPlan.value) tab.value = 'plans' }
const live = createLiveRefresh(() => load().catch(() => undefined))
let channel: RealtimeChannel | null = null
onMounted(async () => {
  await run(load)
  channel = liveChannel('web-pm').on('postgres_changes', { event: '*', schema: 'public', table: 'pm_schedule' }, () => live.request()).on('postgres_changes', { event: '*', schema: 'public', table: 'pm_templates' }, () => live.request()).subscribe()
})
onUnmounted(() => { live.dispose(); if (supabase && channel) void supabase.removeChannel(channel) })

const today = computed(() => board.value?.today ?? new Date().toLocaleDateString('en-CA'))
const planOf = computed(() => Object.fromEntries((board.value?.plans ?? []).map((p) => [p.id, p])))
const lines = computed(() => (board.value?.schedule ?? []).map((l) => ({ ...l, key: `${l.plan}|${l.machine}`, bucket: bucketOf(l, planOf.value[l.plan], today.value) })))
const departments = computed(() => [...new Set(lines.value.map((l) => l.department))].sort())
const shown = computed(() => lines.value.filter((l) => !department.value || l.department === department.value))
const count = (b: Bucket) => shown.value.filter((l) => l.bucket === b).length
const rate = computed(() => (board.value ? onTime(board.value.done) : null))
const tiles = computed(() => [
  { key: 'late', label: tx('متأخرة', 'Late'), value: count('late'), tone: 'red', icon: AlarmClock },
  { key: 'week', label: tx('الأسبوع ده', 'This week'), value: count('week'), tone: 'amber', icon: CalendarClock },
  { key: 'month', label: tx('خلال 30 يوم', 'Next 30 days'), value: count('month'), tone: 'brand', icon: CalendarDays },
] as const)
const GROUPS: [Bucket, string, string][] = [['late', 'متأخرة', 'Late'], ['week', 'الأسبوع ده', 'This week'], ['month', 'خلال 30 يوم', 'Next 30 days'], ['later', 'بعد كده', 'Later']]
const groups = computed(() => GROUPS.filter(([b]) => !bucket.value || b === bucket.value).map(([b, a, e]) => ({ b, title: tx(a, e), rows: shown.value.filter((l) => l.bucket === b) })).filter((g) => g.rows.length))
/** What was pressed in the calendar or on the chart; keys, so it stays right after a refresh. */
const picked = ref<{ keys: string[]; day: string; date?: string } | null>(null)
const keyOf = (l: ScheduleLine) => `${l.plan}|${l.machine}`
const pickedLines = computed(() => lines.value.filter((l) => picked.value?.keys.includes(l.key)))
function pick(p: { lines: ScheduleLine[]; day: string; date?: string }) { picked.value = { keys: p.lines.map(keyOf), day: p.day, date: p.date } }
const byHours = computed(() => shown.value.filter((l) => !planOf.value[l.plan]?.every_count).length)
const LEGEND = computed(() => [['late', tx('متأخرة', 'Late')], ['order', tx('أمرها اتعمل', 'Order made')], ['due', tx('ميعادها الجاي', 'Next date')], ['expected', tx('متوقعة', 'Expected')], ['done', tx('اتعملت', 'Done')]])
const dayText = (d: string) => new Date(`${d}T12:00:00Z`).toLocaleDateString(ar.value ? 'ar-EG-u-nu-latn' : 'en-GB', { weekday: 'short', day: 'numeric', month: 'short', timeZone: 'UTC' })
const machinesText = (p: Plan) => (p.machine_ids.length ? p.machine_ids.length <= 4 ? p.machine_ids.join('، ') : tx(`${p.machine_ids.length} ماكينة`, `${p.machine_ids.length} machines`) : tx('كل ماكينات القسم', 'every machine'))

const refresh = (work: () => PromiseLike<unknown>, text: string) => run(async () => { await work(); await load() }, text)
const makeNow = (l: ScheduleLine) => refresh(() => orderNow(l.plan, l.machine), tx('الأمر اتعمل', 'Order made'))
async function saveMove(l: ScheduleLine, date: string, reason: string) { if (await refresh(() => moveDate(l.plan, l.machine, date, reason), tx('الميعاد اتغير', 'Date moved'))) picked.value = null }
async function saved() { editor.value = null; choosing.value = false; await run(load, tx('الخطة اتحفظت', 'Plan saved')) }
</script>

<template>
  <section class="space-y-4">
    <header class="page-head !mb-0"><div><h1>{{ tx('الصيانة الوقائية', 'Preventive maintenance') }}</h1><p class="sub">{{ tx('الأوامر بتتعمل لوحدها قبل ميعادها، والميعاد الجاي بيتحسب لما الشغل يخلص.', 'Orders make themselves ahead of time; the next date is set when the work is done.') }}</p></div>
      <button v-if="canPlan" type="button" class="btn-blue" @click="choosing = !choosing; tab = 'plans'"><Plus :size="15" />{{ tx('خطة جديدة', 'New plan') }}</button></header>
    <Notices :error="error" :notice="notice" />
    <div v-if="!board" class="space-y-3" role="status"><div v-for="i in 4" :key="i" class="skeleton h-14 rounded-xl"></div></div>

    <template v-else>
      <div class="grid grid-cols-2 gap-3 lg:grid-cols-4"><StatTile v-for="t in tiles" :key="t.key" interactive :active="tab === 'list' && bucket === t.key" :label="t.label" :value="t.value" :tone="t.tone" :icon="t.icon" @select="bucket = tab === 'list' && bucket === t.key ? '' : t.key; show('list')" /><StatTile :label="tx('اتعمل في ميعاده', 'Done on time')" :value="rate === null ? '—' : `${rate}%`" tone="emerald" :icon="CircleCheckBig" :hint="tx('آخر 90 يوم', 'Last 90 days')" /></div>
      <div class="flex flex-wrap items-center gap-2"><button v-for="t in tabs" :key="t.key" type="button" class="chip" :class="{ 'is-on': tab === t.key }" :aria-pressed="tab === t.key" @click="bucket = ''; show(t.key)"><component :is="t.icon" :size="15" />{{ t.label }}<b v-if="t.key === 'plans'">{{ board.plans.length }}</b></button>
        <select v-if="tab !== 'plans' && departments.length > 1" v-model="department" class="form-control !min-h-10 !w-auto !py-2 !text-sm" :aria-label="tx('القسم', 'Department')"><option value="">{{ tx('كل الأقسام', 'All departments') }}</option><option v-for="d in departments" :key="d" :value="d">{{ departmentLabel(d, locale.locale) }}</option></select></div>

      <p v-if="tab !== 'plans' && !lines.length" class="surface-card grid justify-items-center gap-3 p-10 text-center text-sm text-slate-600"><IsoIcon name="calendar" :size="96" />{{ tx('مفيش خطط شغالة. راجع خطة وشغّلها من "الخطط".', 'No plan is on. Review one and switch it on under Plans.') }}</p>
      <template v-else-if="tab === 'calendar' || tab === 'gantt'">
        <component :is="tab === 'calendar' ? PlanCalendar : PlanGantt" :lines="shown" :plans="planOf" :today="today" :can-plan="canPlan" @pick="pick">
          <span class="ms-auto flex flex-wrap items-center gap-x-3 gap-y-1 text-[11px] font-semibold text-slate-600"><span v-for="[k, text] in LEGEND" :key="k" class="inline-flex items-center gap-1"><i class="pm-mark !h-2.5 !w-4 !p-0" :class="k"></i>{{ text }}</span></span>
        </component>
        <p class="text-xs text-slate-600"><template v-if="canPlan">{{ tx('عشان تغيّر ميعاد: اسحبه لليوم الجديد، أو دوس عليه.', 'To move a date, drag it to the new day or press it.') }} </template><button v-if="byHours" type="button" class="font-bold text-brand hover:underline" @click="show('list')">{{ tx(`${byHours} بساعات التشغيل، شوفها في القايمة`, `${byHours} by running hours: see the list`) }}</button></p>
      </template>
      <template v-else-if="tab === 'list'">
        <p v-if="!groups.length" class="surface-card p-10 text-center text-sm text-slate-500">{{ tx('مفيش حاجة هنا.', 'Nothing here.') }}</p>
        <section v-for="g in groups" :key="g.b"><h2 class="mb-2 text-sm font-extrabold" :class="g.b === 'late' ? 'text-red-700' : 'text-brand-navy'">{{ g.title }} ({{ g.rows.length }})</h2>
          <ul class="surface-card divide-y divide-slate-100"><li v-for="l in g.rows" :key="l.key" class="p-3 sm:px-4"><PlanLine :line="l" :plan="planOf[l.plan]" :today="today" :can-plan="canPlan" :busy="busy" @now="makeNow(l)" @move="(d, r) => saveMove(l, d, r)" /></li></ul></section>
      </template>

      <template v-else>
        <section v-if="choosing || !board.plans.length" class="surface-card p-4"><h2 class="font-extrabold text-brand-navy">{{ tx('ابدأ من قايمة جاهزة وعدّل فيها', 'Start from a ready list and change it') }}</h2><p class="mt-1 text-xs text-slate-500">{{ tx('دي نقطة بداية عامة. المهندس يراجعها على كتالوج الماكينة ويضيف الأرقام المسموحة.', 'A general starting point. The engineer checks it against the machine manual and adds limits.') }}</p>
          <div class="mt-3 grid gap-2 sm:grid-cols-2 lg:grid-cols-3"><button v-for="s in STARTERS" :key="s.key" type="button" class="rounded-xl border border-slate-200 bg-white p-3 text-start hover:border-brand" :disabled="!canPlan" @click="editor = { starter: s }"><b class="block text-sm text-slate-900">{{ tx(s.ar, s.en) }}</b><small class="text-xs text-slate-600">{{ s.checks.length }} {{ tx('بند', 'checks') }} · {{ everyText({ every_count: s.every[0], every_unit: s.every[1], run_hours: null }, ar) }}</small></button><button type="button" class="rounded-xl border-2 border-dashed border-slate-300 p-3 text-start hover:border-brand" :disabled="!canPlan" @click="editor = {}"><b class="block text-sm text-slate-900">{{ tx('خطة فاضية', 'Empty plan') }}</b><small class="text-xs text-slate-600">{{ tx('أو الصق البنود من ورقة أو Excel', 'or paste the checks from Excel') }}</small></button></div></section>
        <div class="grid gap-3 lg:grid-cols-2"><article v-for="p in board.plans" :key="p.id" class="surface-card p-4" :class="{ 'opacity-70': !p.is_active }">
          <div class="flex items-start justify-between gap-3"><div class="min-w-0"><h3 class="font-extrabold text-brand-navy">{{ ar ? p.name_ar : p.name_en }}</h3><p class="mt-0.5 text-sm font-semibold text-slate-700">{{ everyText(p, ar) }}</p></div>
            <button v-if="canPlan" type="button" role="switch" :aria-checked="p.is_active" :aria-label="tx('شغالة', 'On')" class="relative h-6 w-11 shrink-0 rounded-full transition-colors" :class="p.is_active ? 'bg-brand' : 'bg-slate-300'" :disabled="busy" @click="refresh(() => setPlan(p.id, !p.is_active), p.is_active ? tx('الخطة وقفت', 'Plan is off') : tx('الخطة اشتغلت', 'Plan is on'))"><i class="absolute top-0.5 h-5 w-5 rounded-full bg-white shadow transition-all" :class="p.is_active ? 'start-[22px]' : 'start-0.5'"></i></button>
            <span v-else class="rounded-full px-2.5 py-1 text-xs font-bold" :class="p.is_active ? 'bg-emerald-50 text-emerald-800' : 'bg-slate-200 text-slate-600'">{{ p.is_active ? tx('شغالة', 'On') : tx('واقفة', 'Off') }}</span></div>
          <p class="mt-2 text-xs leading-6 text-slate-600">{{ departmentLabel(p.department, locale.locale) }}: {{ machinesText(p) }}<br />{{ p.items.length }} {{ tx('بند', 'checks') }}<template v-if="p.parts.length"> · {{ p.parts.length }} {{ tx('قطعة', 'parts') }}</template><template v-if="p.technician"> · {{ p.technician }}</template><template v-if="p.minutes"> · {{ p.minutes }} {{ tx('دقيقة', 'min') }}</template><template v-if="p.needs_stop"> · {{ tx('الماكينة تقف', 'machine stopped') }}</template></p>
          <p v-if="!p.is_active" class="mt-2 rounded-lg bg-amber-50 px-3 py-2 text-xs font-bold text-amber-900">{{ tx('واقفة: مش بتعمل أوامر. راجعها وشغّلها.', 'Off: it makes no orders. Review it and switch it on.') }}</p>
          <details class="mt-2 text-xs"><summary class="cursor-pointer font-bold text-brand">{{ tx('البنود', 'Checks') }}</summary><ol class="mt-1 list-decimal space-y-0.5 ps-5 text-slate-700"><li v-for="i in p.items" :key="i.id">{{ ar ? i.label : i.label_en }}<span v-if="i.type === 'numeric'" class="text-slate-500" dir="ltr"> {{ i.min }}–{{ i.max }} {{ i.unit }}</span></li></ol></details>
          <div v-if="canPlan" class="mt-3 flex flex-wrap gap-2 border-t border-slate-100 pt-3"><button type="button" class="btn-outline" @click="editor = { plan: p }"><Pencil :size="14" />{{ tx('تعديل', 'Edit') }}</button><button type="button" class="btn-outline" @click="editor = { plan: p, copy: true }"><Copy :size="14" />{{ tx('نسخ لقسم تاني', 'Copy') }}</button>
            <button v-if="removing !== p.id" type="button" class="btn-danger ms-auto" @click="removing = p.id"><Trash2 :size="14" />{{ tx('شيل', 'Remove') }}</button><span v-else class="ms-auto inline-flex items-center gap-2 text-xs font-bold text-red-700">{{ tx('أوامرها القديمة هتفضل. تشيلها؟', 'Its old orders stay. Remove it?') }}<button type="button" class="btn-danger" :disabled="busy" @click="refresh(() => setPlan(p.id, false, true), tx('الخطة اتشالت', 'Plan removed')); removing = ''">{{ tx('شيلها', 'Remove') }}</button><button type="button" class="btn-outline" @click="removing = ''">{{ tx('لأ', 'No') }}</button></span></div>
        </article></div>
        <p v-if="!board.plans.length && !canPlan" class="surface-card p-10 text-center text-sm text-slate-500"><Wrench :size="26" class="mx-auto mb-2 text-slate-400" />{{ tx('مفيش خطط لسه.', 'No plans yet.') }}</p>
      </template>
    </template>
    <Teleport to="body"><div v-if="picked && pickedLines.length" class="fixed inset-0 z-50 grid place-items-center bg-slate-950/50 p-3" :dir="locale.direction" @click.self="picked = null" @keydown.esc="picked = null">
      <section role="dialog" aria-modal="true" :aria-label="dayText(picked.day)" class="flex max-h-[88vh] w-full max-w-3xl flex-col rounded-2xl bg-white shadow-xl"><header class="flex items-center justify-between gap-3 border-b border-slate-100 px-4 py-3"><h2 class="font-extrabold text-brand-navy">{{ dayText(picked.day) }}</h2><button type="button" class="grid h-10 w-10 place-items-center rounded-lg hover:bg-slate-100" :aria-label="tx('إغلاق', 'Close')" @click="picked = null"><X :size="18" /></button></header>
        <Notices :error="error" notice="" /><ul class="divide-y divide-slate-100 overflow-auto"><li v-for="l in pickedLines" :key="l.key" class="p-4"><PlanLine :line="l" :plan="planOf[l.plan]" :today="today" :can-plan="canPlan" :busy="busy" :new-date="picked.date" @now="makeNow(l)" @move="(d, r) => saveMove(l, d, r)" /></li></ul></section></div></Teleport>
    <PlanEditor v-if="editor" :plan="editor.plan" :copy="editor.copy" :starter="editor.starter" :today="today" @close="editor = null" @saved="saved" />
  </section>
</template>
