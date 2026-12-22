<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { Camera, ChevronLeft, ChevronRight, Hourglass, Plus, X } from 'lucide-vue-next'
import { liveChannel, supabase } from '../api/supabase'
import { fetchDepartments, type FactoryDepartment } from '../api/adminUsers'
import { attachFile, fetchFlows, fetchRequests, fetchSendable, fetchWaitingForMe, isLate, peopleNames, type RequestFlow, type RequestRow } from '../api/requests'
import Notices from '../components/admin/Notices.vue'
import FieldInputs from '../components/requests/FieldInputs.vue'
import { useSave } from '../lib/adminUi'
import { flowIcon } from '../lib/flowIcons'
import { createLiveRefresh } from '../lib/liveRefresh'
import { safeRandomUUID } from '../lib/uuid'
import { relativeTime } from '../lib/workOrders'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'

// Requests that are not breakdowns: workshop jobs, forklifts, anything the admin adds.
const auth = useAuthStore()
const locale = useLocaleStore()
const route = useRoute()
const router = useRouter()
const { busy, error, notice, run, tx } = useSave()
const flows = ref<RequestFlow[]>([])
const requests = ref<RequestRow[]>([])
const waiting = ref(new Set<string>())
const sendable = ref(new Set<string>())
const names = ref<Record<string, string>>({})
const departments = ref<FactoryDepartment[]>([])
const machines = ref<{ id: string; code: string; name: string; department: string }[]>([])
const loaded = ref(false)
const show = ref<'mine' | 'open' | 'done'>('open')
const kind = ref('')
const creating = ref<RequestFlow | null>(null)
const blank = () => ({ id: safeRandomUUID(), title: '', description: '', department: '', machine: '', unit: '', urgent: false, data: {} as Record<string, string> })
const form = ref(blank())
const files = ref<File[]>([])

const ar = computed(() => locale.locale === 'ar')
const name = (x?: { name_ar: string; name_en: string } | null) => (x ? (ar.value ? x.name_ar : x.name_en || x.name_ar) : '—')
const flowOf = (r: RequestRow) => flows.value.find((f) => f.id === r.flow_id)
const stepOf = (r: RequestRow) => flowOf(r)?.steps.find((s) => s.id === r.step_id)
const deptName = (code: string | null) => { const d = departments.value.find((x) => x.code === code); return d ? name(d) : '' }
const visibleFlows = computed(() => flows.value.filter((f) => f.status === 'active' || (f.status === 'trial' && auth.isAdmin)))
const soon = computed(() => flows.value.filter((f) => f.status === 'soon'))
const of = computed(() => requests.value.filter((r) => !kind.value || r.flow_id === kind.value))
const lists = computed(() => ({ mine: of.value.filter((r) => waiting.value.has(r.id)), open: of.value.filter((r) => r.status === 'open'), done: of.value.filter((r) => r.status !== 'open') }))
const ENDS = { done: ['خلص', 'Done', 'bg-emerald-100 text-emerald-800'], rejected: ['اترفض', 'Rejected', 'bg-red-100 text-red-800'], cancelled: ['اتلغى', 'Cancelled', 'bg-slate-200 text-slate-700'] } as const
const formMachines = computed(() => machines.value.filter((m) => !form.value.department || m.department === form.value.department))

async function load() {
  const [f, r, w, s] = await Promise.all([fetchFlows(), fetchRequests(), fetchWaitingForMe(), fetchSendable()])
  flows.value = f
  requests.value = r
  waiting.value = w
  sendable.value = s
  names.value = await peopleNames(r.map((x) => x.created_by))
  loaded.value = true
}
const live = createLiveRefresh(() => load().catch(() => undefined))
let channel: ReturnType<typeof liveChannel> | null = null
onMounted(async () => {
  await run(load)
  if (lists.value.mine.length) show.value = 'mine'
  channel = liveChannel('web-requests').on('postgres_changes', { event: '*', schema: 'public', table: 'requests' }, () => live.request()).subscribe()
  departments.value = await fetchDepartments().catch(() => [])
  const { data } = await supabase!.from('machines').select('id, code, name, department').order('code')
  machines.value = data ?? []
  const wanted = flows.value.find((f) => f.code === String(route.query.new ?? '').toUpperCase())
  if (wanted && sendable.value.has(wanted.id!)) start(wanted)
})
onUnmounted(() => { live.dispose(); if (channel && supabase) void supabase.removeChannel(channel) })

function start(f: RequestFlow) { form.value = { ...blank(), department: auth.department ?? '' }; files.value = []; creating.value = f; error.value = '' }
watch(() => form.value.machine, (id) => { const m = machines.value.find((x) => x.id === id); if (m) form.value.department = m.department })
function pickFiles(e: Event) { const input = e.target as HTMLInputElement; files.value = [...files.value, ...(input.files ?? [])].slice(0, 5); input.value = '' }
async function send() {
  const flow = creating.value!
  const missing = flow.fields.find((f) => !f.step && f.required && !form.value.data[f.key]?.trim())
  if (missing) { error.value = `${tx('كمّل', 'Fill in')}: ${ar.value ? missing.ar : missing.en || missing.ar}`; return }
  let code = ''
  const ok = await run(async () => {
    const v = form.value
    const { data, error: e } = await supabase!.rpc('rpc_request_create', { p_id: v.id, p_flow_id: flow.id, p_title: v.title, p_description: v.description, p_department: v.department || null, p_machine_id: v.machine || null, p_unit_id: v.unit || null, p_urgent: v.urgent, p_data: v.data })
    if (e) throw e
    code = data as string
    for (const f of files.value) await attachFile(v.id, f)
  })
  if (ok) { creating.value = null; await router.push(`/requests/${form.value.id}`); notice.value = code }
}
</script>

<template>
  <section class="space-y-5">
    <header class="page-head !mb-0"><div><h1>{{ tx('الطلبات', 'Requests') }}</h1><p class="sub">{{ tx('طلبات الورش وأي حاجة تانية غير أعطال الماكينات.', 'Workshop jobs and anything else that is not a machine breakdown.') }}</p></div></header>
    <Notices :error="creating ? '' : error" :notice="notice" />

    <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
      <button v-for="f in visibleFlows" :key="f.id!" type="button" class="surface-card flex items-center gap-3 p-4 text-start enabled:hover:border-brand disabled:cursor-default" :disabled="!sendable.has(f.id!)" @click="start(f)">
        <span class="grid h-11 w-11 shrink-0 place-items-center rounded-xl bg-brand-50 text-brand"><component :is="flowIcon(f.icon)" :size="22" /></span>
        <span class="min-w-0 flex-1"><b class="block text-sm text-brand-navy">{{ name(f) }}</b><small class="text-xs text-slate-500">{{ sendable.has(f.id!) ? tx('اضغط عشان تبعت طلب', 'Press to send a request') : tx('بتتابعه بس', 'You follow it only') }}<b v-if="f.status === 'trial'" class="text-amber-800"> · {{ tx('للأدمن بس', 'admin only') }}</b></small></span><Plus v-if="sendable.has(f.id!)" :size="20" class="text-accent-dark" />
      </button>
      <div v-for="f in soon" :key="f.id!" class="flex items-center gap-3 rounded-xl border border-dashed border-slate-300 p-4"><span class="grid h-11 w-11 shrink-0 place-items-center rounded-xl bg-slate-100 text-slate-500"><component :is="flowIcon(f.icon)" :size="22" /></span><span><b class="block text-sm text-slate-600">{{ name(f) }}</b><small class="inline-flex items-center gap-1 text-xs text-slate-500"><Hourglass :size="12" />{{ tx('قريباً', 'Coming soon') }}</small></span></div>
    </div>

    <div class="flex flex-wrap items-center gap-2">
      <button v-for="[v, a, e] in ([['mine', 'مستنية مني', 'Waiting for me'], ['open', 'شغالة', 'Open'], ['done', 'خلصت', 'Finished']] as const)" :key="v" type="button" class="chip !px-4 !py-2 !text-sm" :class="{ 'is-on': show === v }" :aria-pressed="show === v" @click="show = v">{{ tx(a, e) }} <b>{{ lists[v].length }}</b></button>
      <select v-if="visibleFlows.length > 1" v-model="kind" class="form-control !min-h-10 !w-auto !py-1.5 !text-sm" :aria-label="tx('النوع', 'Kind')"><option value="">{{ tx('كل الأنواع', 'Every kind') }}</option><option v-for="f in visibleFlows" :key="f.id!" :value="f.id">{{ name(f) }}</option></select>
    </div>
    <div v-if="!loaded" class="space-y-2" role="status"><div v-for="i in 4" :key="i" class="skeleton h-16 rounded-xl"></div></div>
    <p v-else-if="!lists[show].length" class="surface-card p-10 text-center text-sm text-slate-500">{{ show === 'mine' ? tx('مفيش حاجة مستنياك.', 'Nothing is waiting for you.') : tx('مفيش طلبات هنا.', 'No requests here.') }}</p>
    <ul v-else class="surface-card divide-y divide-slate-100">
      <li v-for="r in lists[show]" :key="r.id"><RouterLink :to="`/requests/${r.id}`" class="flex items-center gap-3 px-4 py-3 hover:bg-slate-50">
        <span class="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-brand-50 text-brand"><component :is="flowIcon(flowOf(r)?.icon ?? '')" :size="19" /></span>
        <span class="min-w-0 flex-1"><b class="block truncate text-sm text-slate-900">{{ r.title }}</b><small class="block truncate text-xs text-slate-500"><span dir="ltr" class="font-mono font-bold text-brand">{{ r.code }}</span> · {{ [r.machine_id, deptName(r.department), names[r.created_by]].filter(Boolean).join(' · ') }}</small></span>
        <span class="flex shrink-0 flex-col items-end gap-1 text-end"><span class="max-w-44 truncate rounded-full px-2.5 py-1 text-xs font-bold" :class="r.status === 'open' ? (isLate(r, stepOf(r)) ? 'bg-red-100 text-red-800' : 'bg-amber-100 text-amber-900') : ENDS[r.status][2]">{{ r.status === 'open' ? name(stepOf(r)) : tx(ENDS[r.status][0], ENDS[r.status][1]) }}</span><small class="text-xs text-slate-500"><b v-if="r.urgent" class="text-red-700">{{ tx('مستعجل', 'Urgent') }} · </b>{{ relativeTime(r.status === 'open' ? r.step_since : r.closed_at ?? r.updated_at, locale.locale) }}</small></span>
        <component :is="ar ? ChevronLeft : ChevronRight" :size="17" class="shrink-0 text-slate-400" />
      </RouterLink></li>
    </ul>

    <div v-if="creating" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-3" @click.self="creating = null">
      <form role="dialog" aria-modal="true" :aria-label="name(creating)" class="max-h-[94vh] w-full max-w-2xl space-y-4 overflow-y-auto rounded-2xl bg-white p-5 sm:p-6" @submit.prevent="send">
        <div class="flex items-center justify-between gap-3"><h2 class="flex items-center gap-2 text-lg font-extrabold text-brand-navy"><component :is="flowIcon(creating.icon)" :size="21" class="text-brand" />{{ name(creating) }}</h2><button type="button" class="grid h-9 w-9 place-items-center rounded-lg text-slate-500 hover:bg-slate-100" :aria-label="tx('إغلاق', 'Close')" @click="creating = null"><X :size="18" /></button></div>
        <div class="grid gap-4 sm:grid-cols-2">
          <label class="text-sm font-bold text-slate-700 sm:col-span-2">{{ creating.code === 'WR' ? tx('اسم القطعة', 'Part') : tx('المطلوب', 'What is needed') }}<b class="text-red-600"> *</b><input v-model="form.title" required minlength="2" maxlength="160" class="form-control mt-1" /></label>
          <template v-if="creating.target === 'machine'">
            <label class="text-sm font-bold text-slate-700">{{ tx('القسم', 'Department') }}<b class="text-red-600"> *</b><select v-model="form.department" required class="form-control mt-1" @change="form.machine = ''"><option value="" disabled>{{ tx('اختار القسم', 'Choose') }}</option><option v-for="d in departments" :key="d.code" :value="d.code">{{ name(d) }}</option></select></label>
            <label class="text-sm font-bold text-slate-700">{{ tx('الماكينة', 'Machine') }}<select v-model="form.machine" class="form-control mt-1"><option value="">{{ tx('مش لماكينة معينة', 'No particular machine') }}</option><option v-for="m in formMachines" :key="m.id" :value="m.id">{{ m.code }} — {{ m.name }}</option></select></label>
          </template>
          <label v-if="creating.target === 'unit' && creating.units.some((u) => u.is_active)" class="text-sm font-bold text-slate-700 sm:col-span-2">{{ name(creating) }}<select v-model="form.unit" class="form-control mt-1"><option value="">{{ tx('مش في القائمة', 'Not listed') }}</option><option v-for="u in creating.units.filter((x) => x.is_active)" :key="u.id" :value="u.id">{{ [u.code, u.name, u.location].filter(Boolean).join(' — ') }}</option></select></label>
          <FieldInputs v-model="form.data" :fields="creating.fields.filter((f) => !f.step)" />
          <label class="text-sm font-bold text-slate-700 sm:col-span-2">{{ tx('تفاصيل', 'Details') }}<textarea v-model="form.description" rows="3" maxlength="2000" class="form-control mt-1 !min-h-0" /></label>
        </div>
        <div class="flex flex-wrap items-center gap-2"><label class="btn-outline cursor-pointer"><Camera :size="16" />{{ tx('رسمة أو صورة', 'Drawing or photo') }}<input type="file" accept="image/jpeg,image/png,image/webp,application/pdf" multiple class="hidden" @change="pickFiles" /></label><span v-for="(f, i) in files" :key="i" class="inline-flex max-w-52 items-center gap-1 rounded-full bg-slate-100 py-1 pe-1.5 ps-3 text-xs"><span class="truncate" dir="auto">{{ f.name }}</span><button type="button" :aria-label="tx('شيل', 'Remove')" @click="files.splice(i, 1)"><X :size="13" /></button></span></div>
        <label class="inline-flex items-center gap-2 text-sm font-bold text-slate-700"><input v-model="form.urgent" type="checkbox" class="h-5 w-5" />{{ tx('مستعجل', 'Urgent') }}</label>
        <Notices :error="error" />
        <button class="btn-primary w-full justify-center !py-3 !text-sm" :disabled="busy">{{ busy ? tx('بيتبعت…', 'Sending…') : tx('ابعت الطلب', 'Send request') }}</button>
      </form>
    </div>
  </section>
</template>
