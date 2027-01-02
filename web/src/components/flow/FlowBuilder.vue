<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, shallowRef, toRef, watch } from 'vue'
import { onBeforeRouteLeave, onBeforeRouteUpdate } from 'vue-router'
import { ArrowRight, CircleAlert, FlaskConical, History, LayoutList, ListTree, Map as MapIcon, Redo2, Trash2, Undo2, Wand2, X } from 'lucide-vue-next'
import { flowApi, type FlowDetail } from '../../lib/flow/api'
import { named, useFlowEditor } from '../../lib/flow/editor'
import { isMandatory, KINDS, nodeOf, openPorts, START, toneOf, type Choice, type Port, type Problem } from '../../lib/flow/model'
import { wordsFor, type Choices } from '../../lib/flow/words'
import { useSave } from '../../lib/adminUi'
import { useAuthStore } from '../../stores/auth'
import { useLocaleStore } from '../../stores/locale'
import Notices from '../admin/Notices.vue'
import type { Mark } from './FlowCard.vue'
import FlowCanvas from './FlowCanvas.vue'
import FlowConfirmDialog from './FlowConfirmDialog.vue'
import FlowIcon from './FlowIcon.vue'
import FlowOutline from './FlowOutline.vue'
import FlowRuns from './FlowRuns.vue'
import FlowStartForm from './FlowStartForm.vue'
import FlowState from './FlowState.vue'
import FlowStepForm from './FlowStepForm.vue'
import FlowTrialDialog from './FlowTrialDialog.vue'
import FlowTry from './FlowTry.vue'
import FlowVersions from './FlowVersions.vue'

// One flow, open: the drawing, what is chosen beside it, and the way from a drawing to a running flow.
const props = defineProps<{ flow: FlowDetail; choices: { ar: Choices; en: Choices } }>()
const emit = defineEmits<{ back: [] }>()
const auth = useAuthStore()
const locale = useLocaleStore()
const arabic = computed(() => locale.locale === 'ar')
const { busy, error, notice, run, tx } = useSave()
const editor = useFlowEditor(props.flow, toRef(props, 'choices'), arabic)
const { graph, doc, problems, selected, act, flow, subject, state, canUndo, canRedo } = editor
const main = Boolean(flow.value.key)
const choices = computed(() => props.choices[arabic.value ? 'ar' : 'en'])
const words = computed(() => wordsFor(arabic.value ? 'ar' : 'en', choices.value))

const small = ref(false)
const tab = ref<'draw' | 'runs'>('draw')
const asList = ref<boolean | null>(null)     // null = by the size of the screen
const list = computed(() => asList.value ?? small.value)
const trying = ref(false)
const lights = shallowRef<{ marks: Map<string, Mark>; lit: Set<string> } | null>(null)
const dialog = ref<'trial' | 'confirm' | 'versions' | null>(null)
const goTo = ref<{ id: string } | null>(null)
watch(trying, (on) => { if (!on) lights.value = null })

const stops = computed(() => problems.value.filter((p) => p.stops))
const bad = computed(() => { const m = new Map<string, 1 | 2>(); for (const p of problems.value) if (p.node && m.get(p.node) !== 2) m.set(p.node, p.stops ? 2 : 1); return m })
const node = computed(() => nodeOf(graph.value, selected.value))
const mine = computed(() => problems.value.filter((p) => p.node === selected.value))
const open = computed(() => openPorts(graph.value).filter((p) => p.from !== START).length)
const head = computed(() => (trying.value ? { kind: tx('تجربة على الورق', 'On paper'), title: tx('هيحصل إيه؟', 'What would happen?') }
  : selected.value === START ? { kind: tx('البداية', 'Start'), title: tx('يبدأ إمتى؟', 'When does it start?') }
    : node.value ? { kind: words.value.l(KINDS[node.value.kind].name), title: words.value.name(node.value, subject) } : { kind: tx('الفلو', 'The flow'), title: tx('الاسم واللي ناقص', 'Name and what is missing') }))
const sheet = computed(() => small.value && (trying.value || selected.value !== null))

function go(p: Problem | string) {
  const id = typeof p === 'string' ? p : (p.node ?? START)
  trying.value = trying.value && typeof p === 'string'
  if (!trying.value) editor.select(id)
  goTo.value = { id }
}
function add(port: Port, choice: Choice) { trying.value = false; act.add(port, choice) }
function leave() { trying.value = false; editor.select(null) }
function removeStep(id: string) { act.remove(id) }
async function startTrial() { if (await editor.settled()) dialog.value = 'trial' }
const stopTrial = () => run(async () => editor.take(await flowApi.stopTrial(flow.value.id)), tx('التجربة وقفت', 'The trial is over'))
const turn = () => run(async () => { const on = !flow.value.is_on; await flowApi.turn(flow.value.id, on); editor.take({ ...flow.value, is_on: on }) }, flow.value.is_on ? tx('الفلو وقف', 'Switched off') : tx('الفلو اشتغل', 'Switched on'))
let gone = false
async function removeFlow() {
  if (!window.confirm(tx('تمسح الفلو ده؟', 'Delete this flow?'))) return
  if (await run(() => flowApi.remove(flow.value.id))) { gone = true; editor.giveUp(); emit('back') }
}
const fetchAgain = () => run(async () => editor.reopen(await flowApi.open(flow.value.id)))
const refresh = () => run(async () => { if (await editor.settled()) editor.take(await flowApi.open(flow.value.id)) })
/** Nothing is left behind without asking. */
async function mayLeave() {
  // Signed out: there is nobody to ask, and nothing can be saved.
  if (gone || !auth.isAuthenticated) { editor.giveUp(); return true }
  if (await editor.settled()) return true
  if (!window.confirm(tx('آخر تعديلات متحفظتش. تخرج من غيرها؟', 'The last changes are not saved. Leave without them?'))) return false
  editor.giveUp()
  return true
}
onBeforeRouteLeave(mayLeave)
onBeforeRouteUpdate((to, from) => to.query.flow === from.query.flow && to.path === from.path ? true : mayLeave())
function done(text: string) { dialog.value = null; notice.value = text }

const SAVING = computed(() => ({ saved: tx('اتحفظ', 'Saved'), waiting: tx('بيتحفظ…', 'Saving…'), saving: tx('بيتحفظ…', 'Saving…'), failed: tx('متحفظش', 'Not saved'), elsewhere: tx('اتغيّر من مكان تاني', 'Changed elsewhere') })[state.value])

function keys(e: KeyboardEvent) {
  const el = e.target as HTMLElement | null
  if (!(e.ctrlKey || e.metaKey) || tab.value !== 'draw' || dialog.value || el?.closest('input, textarea, select, [role=dialog]')) return
  // By the place of the key where the keyboard is an Arabic one.
  const k = /^[a-z]$/i.test(e.key) ? e.key.toLowerCase() : e.code.slice(3).toLowerCase()
  if (k === 'z' && !e.shiftKey) { e.preventDefault(); act.undo() }
  if (k === 'y' || (k === 'z' && e.shiftKey)) { e.preventDefault(); act.redo() }
}
let screen: MediaQueryList | undefined
const measure = () => { small.value = Boolean(screen?.matches) }
const warn = (e: BeforeUnloadEvent) => { if (state.value !== 'saved') e.preventDefault() }
onMounted(() => { screen = window.matchMedia?.('(max-width: 900px)'); screen?.addEventListener('change', measure); measure(); addEventListener('keydown', keys); addEventListener('beforeunload', warn) })
onUnmounted(() => { screen?.removeEventListener('change', measure); removeEventListener('keydown', keys); removeEventListener('beforeunload', warn) })
</script>

<template>
  <div class="flow-ui space-y-3" data-testid="flow-builder">
    <header class="flex flex-wrap items-center gap-x-3 gap-y-2">
      <button type="button" class="btn-outline" @click="emit('back')"><ArrowRight :size="16" class="ltr:rotate-180" />{{ tx('كل الفلوهات', 'All flows') }}</button>
      <h1 class="min-w-0 truncate text-lg font-extrabold text-brand-navy">{{ words.l(doc.name) }}</h1>
      <FlowState :flow="flow" />
      <span class="text-xs font-bold" :class="state === 'failed' || state === 'elsewhere' ? 'text-red-700' : 'text-slate-500'" role="status" data-testid="flow-saved">{{ SAVING }}</span>
      <span class="flex-1" />
      <button v-if="!main && flow.live_version" type="button" class="btn-outline" :disabled="busy" @click="turn">{{ flow.is_on ? tx('وقّفه', 'Switch off') : tx('شغّله', 'Switch on') }}</button>
      <button v-if="!main && !flow.live_version" type="button" class="btn-danger" :disabled="busy" @click="removeFlow"><Trash2 :size="15" />{{ tx('امسحه', 'Delete') }}</button>
      <button v-if="flow.versions.length" type="button" class="btn-outline" @click="dialog = 'versions'"><History :size="15" />{{ tx('النسخ', 'Versions') }}</button>
      <button v-if="flow.trial_version" type="button" class="btn-outline" :disabled="busy" @click="stopTrial">{{ tx('وقّف التجربة', 'End the trial') }}</button>
      <button v-if="flow.changed || !flow.trial_version" type="button" :class="flow.trial_version ? 'btn-outline' : 'btn-blue'" :disabled="busy || !flow.changed || stops.length > 0 || state !== 'saved'" data-testid="open-trial" :title="stops.length ? tx('كمّل اللي ناقص الأول', 'Finish what is missing first') : !flow.changed ? tx('مفيش تغيير عن النسخة الشغالة', 'Nothing differs from the running version') : ''" @click="startTrial"><FlaskConical :size="15" />{{ flow.trial_version ? tx('جدّد التجربة بالتعديلات', 'Renew the trial') : tx('ابدأ التجربة', 'Start the trial') }}</button>
      <button v-if="flow.trial_version" type="button" class="btn-primary" :disabled="busy" data-testid="open-confirm" @click="dialog = 'confirm'">{{ tx('اعتمد', 'Confirm') }}</button>
    </header>

    <Notices :error="error" :notice="notice" />
    <div v-if="state === 'elsewhere' || state === 'failed'" class="flex flex-wrap items-center gap-3 rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700" role="alert"><span class="flex-1">{{ editor.error.value }}</span><button v-if="state === 'elsewhere'" type="button" class="btn-outline" @click="fetchAgain">{{ tx('افتح آخر نسخة محفوظة', 'Open what was saved') }}</button><button v-else type="button" class="btn-outline" @click="editor.settled()">{{ tx('جرّب تاني', 'Try again') }}</button></div>
    <p v-if="flow.trial_version" class="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl bg-amber-50 px-4 py-2.5 text-sm font-semibold text-amber-900"><span>{{ tx(`النسخة ${flow.trial_version} في التجربة على ماكينة التجربة. بلاغات التجربة: ${flow.trial_runs}، خلص منها ${flow.trial_finished}.`, `Version ${flow.trial_version} is on trial on the trial machine. Trial reports: ${flow.trial_runs}, finished: ${flow.trial_finished}.`) }}</span><RouterLink v-if="flow.trial.machine" :to="{ path: { order: '/work-orders/new', internal_stop: '/internal-stops', request: '/requests' }[subject], query: { machine: flow.trial.machine.id } }" class="underline">{{ subject === 'request' ? tx('ابعت طلب على ماكينة التجربة', 'Send a request on the trial machine') : tx('اعمل بلاغ تجربة', 'Make a trial report') }}</RouterLink><button type="button" class="underline" @click="refresh">{{ tx('حدّث', 'Refresh') }}</button><button v-if="!flow.changed" type="button" class="underline" @click="dialog = 'trial'">{{ tx('مين بيجرّب؟', 'Who tries it?') }}</button></p>

    <div class="flex flex-wrap items-center gap-2">
      <button type="button" class="chip" :class="{ 'is-on': tab === 'draw' }" :aria-pressed="tab === 'draw'" @click="tab = 'draw'">{{ tx('الرسمة', 'Drawing') }}</button>
      <button v-if="flow.versions.length" type="button" class="chip" :class="{ 'is-on': tab === 'runs' }" :aria-pressed="tab === 'runs'" @click="tab = 'runs'"><ListTree :size="14" />{{ tx('البلاغات اللي مشيت عليه', 'Reports that went through') }}</button>
      <template v-if="tab === 'draw'"><span class="flex-1" />
        <button type="button" class="flow-x" :aria-label="tx('ارجع خطوة', 'Undo')" :disabled="!canUndo" @click="act.undo()"><Undo2 :size="18" class="rtl:-scale-x-100" /></button><button type="button" class="flow-x" :aria-label="tx('عيد الخطوة', 'Redo')" :disabled="!canRedo" @click="act.redo()"><Redo2 :size="18" class="rtl:-scale-x-100" /></button>
        <button v-if="!list" type="button" class="btn-outline" @click="act.tidy()"><Wand2 :size="15" />{{ tx('رتّب', 'Tidy') }}</button>
        <button type="button" class="btn-outline" :aria-pressed="list" @click="asList = !list"><component :is="list ? MapIcon : LayoutList" :size="15" />{{ list ? tx('رسمة', 'Drawing') : tx('قايمة', 'List') }}</button>
        <button type="button" class="btn-outline" :class="{ '!border-brand !bg-brand-50': trying }" :aria-pressed="trying" data-testid="try-paper" @click="trying = !trying">{{ tx('جرّب على الورق', 'Try on paper') }}</button></template>
    </div>

    <FlowRuns v-if="tab === 'runs'" :flow="flow" :words="words" :trial="Boolean(flow.trial_version) || !flow.live_version" />
    <div v-else class="grid gap-3" :class="small ? '' : 'h-[max(30rem,calc(100vh-17rem))] grid-cols-[minmax(0,1fr)_22rem]'">
      <div class="min-h-0" :class="[list && !small && 'overflow-y-auto pe-2', !list && small && 'h-[62vh]']">
        <FlowOutline v-if="list" :graph="graph" :subject="subject" :main="main" :words="words" :problems="problems" :selected="selected" editable @open="(id) => { trying = false; editor.select(id) }" @add="add" @connect="act.connect" @remove="removeStep" />
        <FlowCanvas v-else :graph="graph" :subject="subject" :main="main" :words="words" :rtl="arabic" :label="words.l(doc.name)" :selected="selected" editable :bad="bad" :marks="lights?.marks" :lit="lights?.lit" :go-to="goTo" @select="(id) => { if (!trying) editor.select(id) }" @open="(id) => { trying = false; editor.select(id) }" @add="add" @connect="act.connect" @move="act.move" @remove="removeStep" />
      </div>

      <!-- Beside the drawing; on a small screen a sheet from below. -->
      <aside v-if="!small || sheet || !selected" :class="sheet ? 'fixed inset-x-0 bottom-0 z-[60] max-h-[82vh] rounded-t-2xl shadow-2xl' : 'surface-card min-h-0'" class="flex flex-col overflow-hidden bg-white" :aria-label="tx('تفاصيل', 'Details')" data-testid="flow-panel" @keydown.esc="leave">
        <header class="flex items-center gap-3 border-b border-slate-200 p-3.5" :data-kind="trying || !selected ? '' : toneOf(node)"><FlowIcon v-if="selected && !trying" :node="node" :class="{ '!bg-brand-navy !text-white': selected === START }" /><div class="min-w-0 flex-1"><small class="block text-xs font-bold text-slate-500">{{ head.kind }}</small><h2 class="truncate font-extrabold text-brand-navy">{{ head.title }}</h2></div><button v-if="trying || selected" type="button" class="flow-x" :aria-label="tx('إغلاق', 'Close')" @click="leave"><X :size="18" /></button></header>
        <div class="min-h-0 flex-1 space-y-4 overflow-y-auto p-4">
          <FlowTry v-if="trying" :graph="graph" :subject="subject" :words="words" :choices="choices" @lights="(marks, lit) => (lights = { marks, lit })" @go="go" />
          <template v-else-if="selected">
            <ul v-if="mine.length" class="space-y-1.5"><li v-for="(p, i) in mine" :key="i" class="flex gap-2 text-sm font-semibold" :class="p.stops ? 'text-red-700' : 'text-amber-700'"><CircleAlert :size="17" class="mt-0.5 shrink-0" />{{ words.l(p) }}</li></ul>
            <FlowStartForm v-if="selected === START" :graph="graph" :subject="subject" :main="main" :words="words" :choices="choices" @change="act.start($event)" />
            <FlowStepForm v-else-if="node" :key="node.id" :node="node" :graph="graph" :subject="subject" :main="main" :words="words" :choices="choices" @change="act.node($event)" />
            <button v-if="node && !isMandatory(node)" type="button" class="btn-danger" data-testid="delete-step" @click="removeStep(node.id)"><Trash2 :size="15" />{{ tx('امسح الخطوة', 'Delete the step') }}</button>
          </template>
          <template v-else>
            <label class="block text-sm font-bold text-slate-700">{{ tx('اسم الفلو', 'Name of the flow') }}<input class="form-control mt-1 !min-h-11 !bg-white !py-2" dir="auto" maxlength="80" :value="doc.name.ar" @input="act.name({ ...doc.name, ar: ($event.target as HTMLInputElement).value })" /><small v-if="!named(doc.name)" class="mt-1 block font-semibold text-red-700">{{ tx('اكتب حرفين على الأقل، وإلا الاسم القديم هيفضل', 'Two letters at least, otherwise the old name stays') }}</small></label>
            <label class="block text-sm font-bold text-slate-700">{{ tx('بالإنجليزي', 'In English') }}<input class="form-control mt-1 !min-h-11 !bg-white !py-2" dir="ltr" maxlength="80" :value="doc.name.en" @input="act.name({ ...doc.name, en: ($event.target as HTMLInputElement).value })" /></label>
            <section><h3 class="mb-2 text-sm font-extrabold text-brand-navy">{{ stops.length ? tx('كمّل دول قبل التجربة', 'Finish these before the trial') : problems.length ? tx('راجع دول', 'Have a look at these') : tx('الفلو كامل', 'The flow is complete') }}</h3>
              <ul v-if="problems.length" class="space-y-2" data-testid="flow-problems"><li v-for="(p, i) in problems" :key="i"><button type="button" class="flex w-full items-start gap-2 rounded-xl p-3 text-start text-sm" :class="p.stops ? 'bg-red-50 text-red-900' : 'bg-amber-50 text-amber-900'" @click="go(p)"><CircleAlert :size="17" class="mt-0.5 shrink-0" /><span><b v-if="nodeOf(graph, p.node)" class="block">{{ words.name(nodeOf(graph, p.node)!, subject) }}</b>{{ words.l(p) }}</span></button></li></ul>
              <p v-else class="text-sm leading-6 text-slate-600">{{ tx('دوس على أي كارت تعدّله، أو على + تضيف بعده، أو اسحب من مخرج كارت لكارت تاني توصّلهم.', 'Press a card to edit it, a + to add after it, or drag from an exit to another card to join them.') }}</p>
              <button v-if="open > 1" type="button" class="btn-outline mt-3" @click="act.close()">{{ tx(`حط نهاية للطرق المفتوحة (${open})`, `End the open ways (${open})`) }}</button></section>
          </template>
        </div>
      </aside>
    </div>

    <FlowTrialDialog v-if="dialog === 'trial'" :editor="editor" :choices="choices" @close="dialog = null" @done="(only) => done(only ? tx('اتحفظ', 'Saved') : tx('التجربة بدأت على ماكينة التجربة', 'The trial has started on the trial machine'))" />
    <FlowConfirmDialog v-if="dialog === 'confirm'" :editor="editor" :words="words" @close="dialog = null" @done="done(tx('اتعتمد. كل بلاغ جديد هيمشي عليه', 'Confirmed. Every new report follows it'))" />
    <FlowVersions v-if="dialog === 'versions'" :editor="editor" :words="words" @close="dialog = null" @done="done(flow.is_on ? tx('رجعنا للنسخة دي. كل بلاغ جديد هيمشي عليها', 'Back to that version. Every new report follows it') : tx('رجعنا للنسخة دي. الفلو لسه واقف، شغّله علشان يمشي', 'Back to that version. The flow is still switched off'))" />
  </div>
</template>
