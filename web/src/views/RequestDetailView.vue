<script setup lang="ts">
import { computed, onUnmounted, ref, watch } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { ArrowLeft, ArrowRight, Check, Factory, FileText, Printer, ShoppingCart, Trash2 } from 'lucide-vue-next'
import { liveChannel, supabase } from '../api/supabase'
import { fetchDepartments, type FactoryDepartment } from '../api/adminUsers'
import { attachFile, fetchFlows, fetchRequest, fetchWaitingForMe, fetchWorkshops, isLate, openFile, peopleNames, stepsOf, type FlowStep, type RequestEvent, type RequestFile, type RequestFlow, type RequestRow, type Route, type Workshop } from '../api/requests'
import Notices from '../components/admin/Notices.vue'
import FlowTrail from '../components/flow/FlowTrail.vue'
import FieldInputs from '../components/requests/FieldInputs.vue'
import { useSave } from '../lib/adminUi'
import { createLiveRefresh } from '../lib/liveRefresh'
import { formatDateTime } from '../lib/workOrders'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'

// One request: where it stands, the step that is waiting, and everything that happened.
const auth = useAuthStore()
const locale = useLocaleStore()
const route = useRoute()
const router = useRouter()
const { busy, error, notice, run, tx } = useSave()
const request = ref<RequestRow | null>(null)
const events = ref<RequestEvent[]>([])
const files = ref<RequestFile[]>([])
const flow = ref<RequestFlow | null>(null)
const departments = ref<FactoryDepartment[]>([])
const workshops = ref<Workshop[]>([])
const names = ref<Record<string, string>>({})
const mine = ref(false)
const missing = ref(false)
const loads = ref(0)   // a flow's answer changes nothing in the request itself
const note = ref('')
const data = ref<Record<string, string>>({})
const way = ref<Route | null>(null)
const comment = ref('')

const ar = computed(() => locale.locale === 'ar')
const name = (x?: { name_ar: string; name_en: string } | null) => (x ? (ar.value ? x.name_ar : x.name_en || x.name_ar) : '—')
const step = computed(() => flow.value?.steps.find((s) => s.id === request.value?.step_id))
const steps = computed(() => (flow.value && request.value ? stepsOf(flow.value, request.value.route) : []))
const position = computed(() => (request.value?.status === 'done' ? steps.value.length : steps.value.findIndex((s) => s.id === request.value?.step_id)))
const asked = computed(() => flow.value?.fields.filter((f) => step.value && f.step === step.value.code) ?? [])
const answers = computed(() => flow.value?.fields.filter((f) => request.value?.data[f.key]).map((f) => ({ label: ar.value ? f.ar : f.en || f.ar, value: request.value!.data[f.key]! })) ?? [])
const unit = computed(() => flow.value?.units.find((u) => u.id === request.value?.unit_id))
const doneAt = (s: FlowStep) => [...events.value].reverse().find((e) => e.action === 'next' && e.step_name === s.name_ar)
const ACTION: Record<string, [string, string]> = { created: ['بعت الطلب', 'sent the request'], next: ['خلّص', 'finished'], back: ['رجّع من', 'sent back from'], reject: ['رفض في', 'rejected at'], cancel: ['لغى الطلب في', 'cancelled at'], comment: ['كتب', 'wrote'], file: ['ضاف ملف', 'added a file'] }
const fieldName = (key: string) => { const f = flow.value?.fields.find((x) => x.key === key); return f ? (ar.value ? f.ar : f.en || f.ar) : key }
const extra = (e: RequestEvent) => Object.entries(e.data).map(([k, v]) => (k === 'route' ? (v === 'inside' ? tx('هيتعمل جوه', 'made inside') : tx('هيتطلب من بره', 'ordered outside')) : `${fieldName(k)}: ${v}`)).join(' · ')

async function load() {
  const id = String(route.params.id)
  const [found, flows, waiting] = await Promise.all([fetchRequest(id), fetchFlows(), fetchWaitingForMe()])
  missing.value = !found
  loads.value++
  if (!found) return
  request.value = found.request
  events.value = found.events
  files.value = found.files
  flow.value = flows.find((f) => f.id === found.request.flow_id) ?? null
  mine.value = waiting.has(id)
  names.value = await peopleNames([found.request.created_by, ...found.events.map((e) => e.actor_id)])
  if (!departments.value.length) [departments.value, workshops.value] = await Promise.all([fetchDepartments(), fetchWorkshops()])
}
const live = createLiveRefresh(() => load().catch(() => undefined))
let channel: ReturnType<typeof liveChannel> | null = null
const stop = () => { if (channel && supabase) void supabase.removeChannel(channel); channel = null }
watch(() => route.params.id, (id) => { stop(); request.value = null; void run(load); channel = liveChannel(`web-request-${id}`).on('postgres_changes', { event: '*', schema: 'public', table: 'requests', filter: `id=eq.${id}` }, () => live.request()).subscribe() }, { immediate: true })
onUnmounted(() => { live.dispose(); stop() })

async function act(action: 'next' | 'back' | 'reject' | 'cancel' | 'comment') {
  if (action === 'next') {
    if (step.value?.asks_route && !way.value) { error.value = tx('اختار: جوه ولا بره؟', 'Choose inside or outside'); return }
    const gap = asked.value.find((f) => f.required && !data.value[f.key]?.trim())
    if (gap) { error.value = `${tx('كمّل', 'Fill in')}: ${ar.value ? gap.ar : gap.en || gap.ar}`; return }
  }
  if (action === 'cancel' && !window.confirm(tx('تلغي الطلب؟', 'Cancel the request?'))) return
  const ok = await run(() => supabase!.rpc('rpc_request_act', { p_id: request.value!.id, p_action: action, p_note: action === 'comment' ? comment.value : note.value, p_step_id: action === 'comment' ? null : request.value!.step_id, p_route: way.value, p_data: data.value }), tx('تم', 'Done'))
  if (ok) { note.value = ''; comment.value = ''; data.value = {}; way.value = null }
  await load().catch(() => undefined)
}
const addFile = (e: Event) => { const input = e.target as HTMLInputElement; const f = input.files?.[0]; input.value = ''; if (f) void run(async () => { await attachFile(request.value!.id, f); await load() }, tx('اتضاف', 'Added')) }
const show = (f: RequestFile) => run(async () => { window.open(await openFile(f.storage_path), '_blank', 'noopener') })
async function remove() {
  const why = window.prompt(tx('الطلب هيتمسح نهائي. اكتب السبب:', 'The request will be deleted for good. Reason:'))
  if (!why?.trim()) return
  const paths = files.value.map((f) => f.storage_path)
  if (await run(() => supabase!.rpc('rpc_admin_delete_request', { p_id: request.value!.id, p_reason: why }))) { if (paths.length) void supabase!.storage.from('request-files').remove(paths); await router.push('/requests') }
}
const print = () => window.print()
</script>

<template>
  <section class="mx-auto max-w-5xl space-y-4">
    <RouterLink to="/requests" class="inline-flex items-center gap-2 text-sm font-semibold text-brand-dark print:hidden"><component :is="ar ? ArrowRight : ArrowLeft" :size="16" />{{ tx('كل الطلبات', 'All requests') }}</RouterLink>
    <p v-if="missing" class="surface-card p-10 text-center text-slate-500">{{ tx('الطلب مش موجود أو مش مسموحلك تشوفه.', 'This request does not exist or you may not see it.') }}</p>
    <div v-else-if="!request" class="skeleton h-64 rounded-xl" role="status"></div>
    <template v-else>
      <header class="surface-card p-5">
        <div class="flex flex-wrap items-start justify-between gap-3">
          <div class="min-w-0"><p class="text-sm font-semibold text-slate-500">{{ name(flow) }} <b dir="ltr" class="font-mono text-brand">{{ request.code }}</b></p><h1 class="mt-1 text-2xl font-extrabold text-brand-navy">{{ request.title }}</h1><p class="mt-1 text-sm text-slate-600">{{ [request.machine_id, name(departments.find((d) => d.code === request!.department)), unit?.code, names[request.created_by], formatDateTime(request.created_at, locale.locale)].filter((x) => x && x !== '—').join(' · ') }}<b v-if="request.urgent" class="text-red-700"> · {{ tx('مستعجل', 'Urgent') }}</b></p></div>
          <div class="flex gap-2 print:hidden"><button type="button" class="btn-outline" @click="print"><Printer :size="15" />{{ tx('طباعة', 'Print') }}</button><button v-if="auth.isAdmin" type="button" class="btn-danger" @click="remove"><Trash2 :size="15" />{{ tx('مسح', 'Delete') }}</button></div>
        </div>
        <ol class="mt-6 grid gap-y-4 sm:flex sm:items-start" :aria-label="tx('خطوات الطلب', 'Steps')">
          <li v-for="(s, i) in steps" :key="s.id!" class="flex gap-3 sm:flex-1 sm:flex-col sm:items-center sm:gap-0 sm:text-center" :aria-current="i === position ? 'step' : undefined">
            <span class="flex items-center sm:w-full"><span class="hidden h-0.5 flex-1 sm:block" :class="i === 0 ? 'bg-transparent' : i <= position ? 'bg-emerald-500' : 'bg-slate-200'"></span><span class="grid h-8 w-8 shrink-0 place-items-center rounded-full border-2 text-xs font-extrabold" :class="i < position ? 'border-emerald-600 bg-emerald-600 text-white' : i === position ? 'border-brand bg-brand text-white' : 'border-slate-300 bg-white text-slate-500'"><Check v-if="i < position" :size="16" /><template v-else>{{ i + 1 }}</template></span><span class="hidden h-0.5 flex-1 sm:block" :class="i === steps.length - 1 ? 'bg-transparent' : i < position ? 'bg-emerald-500' : 'bg-slate-200'"></span></span>
            <span class="sm:mt-1.5 sm:px-1"><b class="block text-xs leading-5" :class="i <= position ? 'text-slate-900' : 'text-slate-500'">{{ name(s) }}</b><small v-if="i < position && doneAt(s)" class="block text-[11px] text-slate-500">{{ names[doneAt(s)!.actor_id] }} · {{ formatDateTime(doneAt(s)!.created_at, locale.locale) }}</small><small v-else-if="i === position && isLate(request, s)" class="block text-[11px] font-bold text-red-700">{{ tx('متأخرة', 'Late') }}</small></span>
          </li>
        </ol>
        <p v-if="request.status !== 'open'" class="mt-4 rounded-lg p-3 text-sm font-bold" :class="request.status === 'done' ? 'bg-emerald-50 text-emerald-800' : 'bg-red-50 text-red-800'">{{ { done: tx('الطلب خلص', 'Finished'), rejected: tx('الطلب اترفض', 'Rejected'), cancelled: tx('الطلب اتلغى', 'Cancelled') }[request.status] }} · {{ formatDateTime(request.closed_at, locale.locale) }}</p>
      </header>
      <Notices :error="error" :notice="notice" />

      <form v-if="mine && step" class="surface-card space-y-4 border-2 !border-brand p-5 print:hidden" data-testid="request-step" @submit.prevent="act('next')">
        <h2 class="font-extrabold text-brand-navy">{{ tx('الخطوة دي عليك', 'Your turn') }}: {{ name(step) }}</h2>
        <div v-if="step.asks_route" class="grid gap-3 sm:grid-cols-2" role="radiogroup" :aria-label="tx('جوه ولا بره', 'Inside or outside')">
          <button v-for="[v, icon, a, e, ha, he] in ([['inside', Factory, 'هيتعمل جوه في الورشة', 'Make it in the workshop', 'الورشة عندها الخامة والماكينة', 'The workshop has the material and the machine'], ['outside', ShoppingCart, 'هيتطلب من بره', 'Order it outside', 'مورد خارجي هيعمله أو نشتريه جاهز', 'A supplier makes or sells it']] as const)" :key="v" type="button" role="radio" :aria-checked="way === v" class="flex items-center gap-3 rounded-xl border-2 p-4 text-start" :class="way === v ? 'border-brand bg-brand-50' : 'border-slate-200 hover:border-brand'" @click="way = v"><component :is="icon" :size="26" class="shrink-0 text-brand" /><span><b class="block text-sm text-brand-navy">{{ tx(a, e) }}</b><small class="text-xs text-slate-600">{{ tx(ha, he) }}</small></span></button>
        </div>
        <div v-if="asked.length" class="grid gap-4 sm:grid-cols-2"><FieldInputs v-model="data" :fields="asked" /></div>
        <label class="block text-sm font-bold text-slate-700">{{ step.note_required ? tx('ملاحظة (مطلوبة)', 'Note (required)') : tx('ملاحظة (لازم لو هترفض أو ترجّع)', 'Note (needed to reject or send back)') }}<input v-model="note" maxlength="2000" class="form-control mt-1" /></label>
        <div class="flex flex-wrap gap-2"><button class="btn-primary !px-6 !py-2.5" :disabled="busy">{{ step.actor === 'department_engineer' ? tx('موافق', 'Approve') : tx('تم، كمّل', 'Done, continue') }}</button><button v-if="position > 0" type="button" class="btn-outline" :disabled="busy" @click="act('back')">{{ tx('رجّعه خطوة', 'Send back a step') }}</button><button type="button" class="btn-danger" :disabled="busy" @click="act('reject')">{{ tx('ارفض الطلب', 'Reject') }}</button></div>
      </form>
      <p v-else-if="request.status === 'open'" class="rounded-lg bg-amber-50 p-3 text-sm font-semibold text-amber-900 print:hidden">{{ tx('مستني', 'Waiting for') }}: {{ name(step) }}</p>

      <div class="grid items-start gap-4 lg:grid-cols-2">
        <section class="surface-card p-5"><h2 class="font-extrabold text-brand-navy">{{ tx('بيانات الطلب', 'Details') }}</h2>
          <dl class="mt-3 divide-y divide-slate-100 text-sm"><div v-if="request.route" class="flex justify-between gap-4 py-2"><dt class="text-slate-500">{{ tx('هيتعمل فين', 'Made where') }}</dt><dd class="font-bold text-slate-800">{{ request.route === 'inside' ? tx('جوه في الورشة', 'In the workshop') : tx('طلب خارجي', 'Outside') }}</dd></div><div v-for="a in answers" :key="a.label" class="flex justify-between gap-4 py-2"><dt class="text-slate-500">{{ a.label }}</dt><dd class="font-bold text-slate-800" dir="auto">{{ a.value }}</dd></div></dl>
          <p v-if="request.description" class="mt-3 whitespace-pre-line text-sm leading-6 text-slate-700">{{ request.description }}</p>
          <div class="mt-4 flex flex-wrap gap-2 print:hidden"><button v-for="(f, i) in files" :key="f.id" type="button" class="btn-outline max-w-56" @click="show(f)"><FileText :size="15" /><span class="truncate" dir="auto">{{ f.name || tx(`ملف ${i + 1}`, `File ${i + 1}`) }}</span></button><label class="btn-outline cursor-pointer">{{ tx('+ رسمة أو صورة', '+ Drawing or photo') }}<input type="file" accept="image/jpeg,image/png,image/webp,application/pdf" class="hidden" @change="addFile" /></label></div>
          <button v-if="request.status === 'open' && (request.created_by === auth.user?.id || auth.isAdmin)" type="button" class="mt-4 text-xs font-bold text-red-700 hover:underline print:hidden" @click="act('cancel')">{{ tx('إلغاء الطلب', 'Cancel the request') }}</button></section>
        <FlowTrail :id="request.id" subject="request" :version="loads" />
        <section class="surface-card p-5"><h2 class="font-extrabold text-brand-navy">{{ tx('اللي حصل', 'History') }}</h2>
          <ol class="mt-3 space-y-3 border-s-2 border-slate-200 ps-4"><li v-for="e in events" :key="e.id" class="text-sm"><b class="text-slate-900">{{ names[e.actor_id] ?? '—' }}</b> {{ tx(...(ACTION[e.action] ?? [e.action, e.action])) }} <b v-if="e.step_name" class="text-brand-navy">{{ name(flow?.steps.find((s) => s.name_ar === e.step_name) ?? { name_ar: e.step_name, name_en: e.step_name }) }}</b><small class="block text-xs text-slate-500">{{ formatDateTime(e.created_at, locale.locale) }}{{ extra(e) ? ` · ${extra(e)}` : '' }}</small><p v-if="e.note" class="mt-0.5 rounded-lg bg-slate-50 px-3 py-1.5 text-slate-700" dir="auto">{{ e.note }}</p></li></ol>
          <form class="mt-4 flex gap-2 print:hidden" @submit.prevent="act('comment')"><input v-model="comment" required maxlength="2000" class="form-control !min-h-10 !py-1.5 !text-sm" :placeholder="tx('اكتب رد أو سؤال', 'Write a reply or question')" /><button class="btn-blue shrink-0" :disabled="busy">{{ tx('ابعت', 'Send') }}</button></form></section>
      </div>
    </template>
  </section>
</template>
