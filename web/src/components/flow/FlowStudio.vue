<script setup lang="ts">
import { computed, onMounted, ref, shallowRef, watch } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { ArrowLeft, Plus, Workflow } from 'lucide-vue-next'
import { flowApi, loadChoices, type FlowDetail, type FlowRow } from '../../lib/flow/api'
import { EVENTS, SUBJECTS, type FlowGraph, type Subject } from '../../lib/flow/model'
import { noChoices, wordsFor, type Choices } from '../../lib/flow/words'
import { useSave } from '../../lib/adminUi'
import { useLocaleStore } from '../../stores/locale'
import Notices from '../admin/Notices.vue'
import FlowBuilder from './FlowBuilder.vue'
import FlowDialog from './FlowDialog.vue'
import FlowState from './FlowState.vue'
import './flow.css'

// Every flow there is; ?flow=<id> opens one.
const route = useRoute()
const router = useRouter()
const locale = useLocaleStore()
const { busy, error, run, tx } = useSave()
const flows = ref<FlowRow[]>([])
const names = shallowRef<{ ar: Choices; en: Choices } | null>(null)
const open = shallowRef<FlowDetail | null>(null)
const words = computed(() => wordsFor(locale.locale === 'ar' ? 'ar' : 'en', names.value?.[locale.locale === 'ar' ? 'ar' : 'en'] ?? noChoices()))
const making = ref(false)
const form = ref({ ar: '', en: '', event: 'order_waiting' })

async function load() {
  await run(async () => {
    names.value ??= await loadChoices()
    const id = typeof route.query.flow === 'string' ? route.query.flow : ''
    if (id) open.value = await flowApi.open(id)
    else { open.value = null; flows.value = await flowApi.list() }
  })
}
onMounted(load)
watch(() => route.query.flow, load)
const show = (id: string) => router.push({ path: '/admin/flows', query: { flow: id } })
const back = () => router.push('/admin/flows')
const events = computed(() => (Object.keys(SUBJECTS) as Subject[]).map((s) => ({ name: words.value.l(SUBJECTS[s]), list: Object.entries(EVENTS).filter(([, e]) => e.subject === s) })))
async function create() {
  const event = EVENTS[form.value.event]!
  const graph: FlowGraph = { start: { event: form.value.event, departments: [], ...(event.hours ? { hours: 2 } : {}), title: { ar: '', en: '' }, x: 0, y: 0 }, first: null, nodes: [] }
  let id = ''
  if (await run(async () => { id = await flowApi.create(form.value.ar.trim(), form.value.en.trim(), event.subject, graph) })) { making.value = false; form.value = { ar: '', en: '', event: 'order_waiting' }; await show(id) }
}
</script>

<template>
  <div class="flow-ui">
    <FlowBuilder v-if="open && names" :key="open.id" :flow="open" :choices="names" @back="back" />
    <div v-else class="space-y-4">
      <div class="flex flex-wrap items-center justify-between gap-3"><p class="max-w-2xl text-sm leading-6 text-slate-600">{{ tx('ارسم الخطوات بالسحب، جرّبها على ماكينة التجربة، وبعدين اعتمدها. قبل الاعتماد مفيش حاجة بتتغير في البلاغات الحقيقية.', 'Draw the steps by dragging, try them on the trial machine, then confirm. Nothing changes for real reports before that.') }}</p><button type="button" class="btn-blue" data-testid="new-flow" @click="making = true"><Plus :size="16" />{{ tx('فلو جديد', 'New flow') }}</button></div>
      <Notices :error="error" />
      <ul class="grid gap-3 lg:grid-cols-2">
        <li v-for="f in flows" :key="f.id"><button type="button" class="surface-card flex h-full w-full items-start gap-3 p-4 text-start hover:!border-brand" :data-testid="`flow-${f.key ?? 'own'}`" @click="show(f.id)">
          <span class="flow-icon"><Workflow :size="20" /></span>
          <span class="min-w-0 flex-1 space-y-1.5"><b class="block text-slate-900">{{ words.l({ ar: f.name_ar, en: f.name_en }) }}</b><span class="block text-xs leading-5 text-slate-600">{{ tx('يبدأ لما', 'Starts when') }} {{ words.start(f.start) }} · {{ words.scope(f.start) }}</span><FlowState :flow="f" />
            <span class="block text-xs text-slate-500">{{ tx(`${f.running} ماشيين دلوقتي · ${f.finished} خلصوا`, `${f.running} on the way · ${f.finished} finished`) }}<b v-if="f.late" class="text-red-700"> · {{ tx(`${f.late} رد متأخر`, `${f.late} late answers`) }}</b></span></span>
        </button></li>
      </ul>
      <RouterLink to="/admin/request-kinds" class="surface-card flex items-center justify-between gap-3 p-4 text-sm hover:!border-brand"><span><b class="block text-slate-900">{{ tx('خطوات الطلبات (الورشة والفورك ليفت وغيرهم)', 'Steps of the requests (workshop, forklift and others)') }}</b><span class="text-xs text-slate-600">{{ tx('كل نوع طلب خطواته بتتعدل في صفحته. ولو عايز إشعار أو موافقة زيادة مع الطلب، اعمل فلو جديد يبدأ مع الطلب.', 'Each kind keeps its steps on its own page. For an extra notice or approval with a request, make a new flow that starts with it.') }}</span></span><ArrowLeft :size="18" class="shrink-0 text-slate-500 ltr:rotate-180" /></RouterLink>
      <p v-if="!flows.length && busy" class="p-8 text-center text-sm text-slate-500">{{ tx('بيحمّل…', 'Loading…') }}</p>
    </div>
    <FlowDialog v-if="making" :title="tx('فلو جديد', 'New flow')" @close="making = false">
      <form id="new-flow" class="space-y-4" @submit.prevent="create">
        <label class="block font-bold">{{ tx('اسمه', 'Its name') }}<input v-model="form.ar" required minlength="2" maxlength="80" class="form-control mt-1" dir="auto" :placeholder="tx('مثال: بلاغ محدش بدأه', 'For example: a report nobody started')" /></label>
        <label class="block font-bold">{{ tx('بالإنجليزي (اختياري)', 'In English (optional)') }}<input v-model="form.en" maxlength="80" class="form-control mt-1" dir="ltr" /></label>
        <fieldset><legend class="mb-2 font-bold">{{ tx('يبدأ لما', 'Starts when') }}</legend><div v-for="g in events" :key="g.name" class="mb-3"><p class="mb-1 text-xs font-extrabold text-slate-500">{{ g.name }}</p><label v-for="[key, e] in g.list" :key="key" class="flex cursor-pointer items-center gap-2.5 rounded-lg px-2 py-1.5 hover:bg-slate-50"><input v-model="form.event" type="radio" name="event" :value="key" />{{ words.l(e.name) }}</label></div></fieldset>
      </form>
      <Notices :error="error" />
      <template #footer><button type="button" class="btn-outline" @click="making = false">{{ tx('رجوع', 'Back') }}</button><button type="submit" form="new-flow" class="btn-blue" :disabled="busy">{{ tx('اعمله وارسمه', 'Create and draw it') }}</button></template>
    </FlowDialog>
  </div>
</template>
