<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { ArrowRight, RefreshCw, Trash2 } from 'lucide-vue-next'
import { flowApi, type FlowRow, type FlowRun, type RunDetail, type RunLog } from '../../lib/flow/api'
import { nodeOf, outcomeName, PRIORITIES, RESULTS, type NodeOf, type Outcome, type Priority } from '../../lib/flow/model'
import { placed } from '../../lib/flow/layout'
import type { Words } from '../../lib/flow/words'
import { useSave } from '../../lib/adminUi'
import { formatDateTime } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'
import Notices from '../admin/Notices.vue'
import type { Mark } from './FlowCard.vue'
import FlowCanvas from './FlowCanvas.vue'

// The reports that went through a flow: where each one is, and every step it took on the drawing it follows.
const props = defineProps<{ flow: FlowRow; words: Words; trial: boolean }>()
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const trial = ref(props.trial)
const rows = ref<FlowRun[]>([])
const open = ref<{ row: FlowRun; detail: RunDetail } | null>(null)
const load = () => run(async () => { rows.value = await flowApi.runs(props.flow.id, trial.value) })
onMounted(load)
const show = (row: FlowRun) => run(async () => { open.value = { row, detail: await flowApi.run(row.id) } })
async function clear() {
  if (!window.confirm(tx('تمسح كل بلاغات ماكينة التجربة؟ البلاغات الحقيقية مش هتتلمس.', 'Delete every report of the trial machine? Real reports are not touched.'))) return
  let n = 0
  if (await run(async () => { n = await flowApi.clearTrial() })) { await load(); notice.value = tx(`اتمسح ${n}`, `${n} deleted`) }
}
const when = (at: string) => formatDateTime(at, locale.locale)
const about = (r: FlowRun) => [r.about.code, r.about.machine_name, r.about.title].filter(Boolean).join(' · ')
const state = (r: FlowRun) => (r.status === 'done' ? props.words.l(RESULTS[(r.result ?? 'none') as NodeOf<'end'>['result']]) : r.waits_for ? `${tx('مستني', 'Waits for')}: ${props.words.l(r.waits_for)}` : tx('ماشي', 'On the way'))
const late = (r: FlowRun) => Boolean(r.waits_for?.due_at && new Date(r.waits_for.due_at).getTime() < Date.now())
const marks = computed(() => {
  const m = new Map<string, Mark>()
  for (const g of open.value?.detail.log ?? []) {
    if (!g.node) continue
    if (g.what === 'asked' || g.what === 'waiting') m.set(g.node, 'waiting')
    else if (g.what !== 'late' && g.what !== 'error' && !(g.what === 'answered' && g.info.part)) m.set(g.node, 'done')
  }
  if (open.value?.detail.status === 'done') for (const [k, v] of m) if (v === 'waiting') m.delete(k)
  return m
})
function say(g: RunLog): string {
  const n = nodeOf(open.value!.detail.graph, g.node)
  const name = n ? `«${props.words.name(n, props.flow.subject)}»` : ''
  const people = g.people?.length ? g.people.join('، ') : ''
  switch (g.what) {
    case 'started': return tx('بدأ', 'Started')
    case 'condition': return `${name}: ${props.words.l(outcomeName(n, g.info.out as Outcome))}`
    case 'notified': return tx(`إشعار ${name} راح لـ ${people || 'محدش'}`, `Notice ${name} went to ${people || 'nobody'}`)
    case 'priority': return tx(`الأولوية بقت ${props.words.l(PRIORITIES[g.info.value as Priority])}`, `The priority became ${props.words.l(PRIORITIES[g.info.value as Priority])}`)
    case 'asked': return tx(`${name} اتطلبت من ${people || 'الأدمن'}`, `${name} was asked of ${people || 'the admins'}`)
    case 'answered': return `${name}: ${props.words.l(outcomeName(n, g.info.answer as Outcome))}${g.info.part ? tx(' (لسه الباقي)', ' (others to come)') : ''}${g.info.note ? ` · ${g.info.note}` : ''}`
    case 'late': return tx(`${name} عدّت المهلة`, `${name} is past its time`)
    case 'waiting': return name
    case 'stage': return tx(`وصل ${name}`, `Reached ${name}`)
    case 'skipped': return tx(`عدّى ${name}`, `Went past ${name}`)
    case 'back': return tx(`رجع لـ ${name}`, `Went back to ${name}`)
    case 'placed': return tx(`اتحط عند ${name || 'الأول'}`, `Was put at ${name || 'the start'}`)
    case 'ended': return props.words.l(RESULTS[(g.info.result ?? 'none') as NodeOf<'end'>['result']])
    default: return tx('حصل خطأ في الفلو، والبلاغ كمّل عادي', 'The flow had an error; the report went on')
  }
}
const link = (r: FlowRun) => (r.subject === 'order' ? `/work-orders/${r.subject_id}` : r.subject === 'request' ? `/requests/${r.subject_id}` : '/internal-stops')
</script>

<template>
  <div class="space-y-4">
    <Notices :error="error" :notice="notice" />
    <template v-if="open">
      <div class="flex flex-wrap items-center justify-between gap-3"><button type="button" class="btn-outline" @click="open = null"><ArrowRight :size="16" class="ltr:rotate-180" />{{ tx('كل البلاغات', 'All reports') }}</button><RouterLink :to="link(open.row)" class="text-sm font-bold text-brand underline">{{ about(open.row) }}</RouterLink></div>
      <div class="grid gap-4 lg:grid-cols-[minmax(0,1fr)_21rem]">
        <div class="h-[62vh]"><FlowCanvas :key="open.row.id" :graph="placed(open.detail.graph)" :subject="flow.subject" :main="Boolean(flow.key)" :words="words" :rtl="locale.locale === 'ar'" :marks="marks" :label="tx('طريق البلاغ', 'The way of the report')" /></div>
        <ol class="surface-card max-h-[62vh] space-y-3 overflow-y-auto p-4 text-sm"><li v-for="(g, i) in open.detail.log" :key="i" class="border-s-2 border-slate-200 ps-3"><b class="text-slate-800">{{ say(g) }}</b><small class="block text-xs text-slate-500">{{ when(g.at) }}<template v-if="g.by"> · {{ g.by }}</template></small></li></ol>
      </div>
    </template>
    <template v-else>
      <div class="flex flex-wrap items-center justify-between gap-3">
        <div class="flex gap-2" role="group"><button v-for="[v, ar, en] in ([[false, 'بلاغات حقيقية', 'Real reports'], [true, 'بلاغات التجربة', 'Trial reports']] as const)" :key="String(v)" type="button" class="chip" :class="{ 'is-on': trial === v }" :aria-pressed="trial === v" @click="trial = v; load()">{{ tx(ar, en) }}</button></div>
        <div class="flex gap-2"><button v-if="trial && rows.length" type="button" class="btn-danger" :disabled="busy" @click="clear"><Trash2 :size="15" />{{ tx('امسح بلاغات التجربة', 'Delete trial reports') }}</button><button type="button" class="btn-outline" :disabled="busy" @click="load"><RefreshCw :size="15" />{{ tx('حدّث', 'Refresh') }}</button></div>
      </div>
      <ul class="surface-card divide-y divide-slate-100"><li v-if="!rows.length && !busy" class="p-8 text-center text-sm text-slate-500">{{ tx('لسه مفيش بلاغات مشيت على الفلو ده.', 'No reports have gone through this flow yet.') }}</li>
        <li v-for="r in rows" :key="r.id"><button type="button" class="flex w-full flex-wrap items-center justify-between gap-2 px-4 py-3 text-start hover:bg-slate-50" @click="show(r)"><span class="min-w-0"><b class="block truncate text-sm text-slate-800">{{ about(r) }}</b><small class="text-xs text-slate-500">{{ when(r.started_at) }} · {{ tx('نسخة', 'version') }} {{ r.version }}</small></span><span class="text-xs font-bold" :class="late(r) ? 'text-red-700' : r.status === 'open' ? 'text-amber-700' : 'text-emerald-700'">{{ state(r) }}</span></button></li></ul>
    </template>
  </div>
</template>
