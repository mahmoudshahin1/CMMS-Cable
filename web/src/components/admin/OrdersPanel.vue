<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { RouterLink } from 'vue-router'
import { Pencil, Search, Trash2 } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import type { InternalStop } from '../../lib/machineReports'
import { minutesText, shiftAndDay } from '../../lib/shifts'
import { fetchFailureCodes, fetchTechnicians, formatDateTime, priorityInfo, statusClass, statusLabel, workOrderPriorities, workOrderStatuses, type FailureCodeOption, type Technician } from '../../lib/workOrders'
import { useConfigStore } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'
import Notices from './Notices.vue'

// Correct or remove any order or internal stop. Every change needs a reason and is kept in the log.
type Order = { id: string; code: string; title: string; description: string | null; type: string; status: string; priority: string; breakdown_type: string | null; assigned_to_technician_id: string | null; due_at: string | null; created_at: string; completed_at: string | null; root_cause: string | null; actions_taken: string | null; failure_code: string | null }
type Stop = Omit<InternalStop, 'category'> & { category: string }
const locale = useLocaleStore()
const config = useConfigStore()
const { busy, error, notice, run, tx } = useSave()
const tab = ref<'orders' | 'stops'>('orders')
const orders = ref<Order[]>([])
const stops = ref<Stop[]>([])
const technicians = ref<Technician[]>([])
const codes = ref<FailureCodeOption[]>([])
const search = ref('')
const status = ref('')
const edit = ref<Order | null>(null)
const editStop = ref<Stop | null>(null)
const reason = ref('')
let original: Order | null = null
const LIMIT = 100
const FIELDS = 'id, code, title, description, type, status, priority, breakdown_type, assigned_to_technician_id, due_at, created_at, completed_at, root_cause, actions_taken, failure_code'
const TYPES = [['mechanical', 'ميكانيكا', 'Mechanical'], ['electrical', 'كهرباء', 'Electrical']] as const
const CATEGORIES = [['internal', 'داخلي', 'Internal'], ...TYPES] as const
const done = computed(() => edit.value && ['completed', 'verified', 'verifiedClosed'].includes(edit.value.status))
const local = (iso: string | null) => { if (!iso) return ''; const d = new Date(iso); return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16) }
const iso = (value: string) => (value ? new Date(value).toISOString() : null)
const setTime = (key: 'due_at' | 'created_at' | 'completed_at', value: string) => { (edit.value as unknown as Record<string, unknown>)[key] = iso(value) }

async function load() {
  if (tab.value === 'stops') {
    const { data, error: e } = await supabase!.from('machine_internal_stops').select('id, machine_id, started_at, ended_at, category, reason, shift, shift_day').order('started_at', { ascending: false }).limit(LIMIT)
    if (e) throw e
    stops.value = data as Stop[]
    return
  }
  let q = supabase!.from('work_orders').select(FIELDS).order('created_at', { ascending: false }).limit(LIMIT)
  if (status.value) q = q.eq('status', status.value)
  const text = search.value.trim().replace(/[%,()"\\]/g, ' ').trim()
  if (text) q = q.or(`code.ilike.%${text}%,title.ilike.%${text}%`)
  const { data, error: e } = await q
  if (e) throw e
  orders.value = data as Order[]
}
let timer: ReturnType<typeof setTimeout> | undefined
watch([search, status, tab], () => { clearTimeout(timer); timer = setTimeout(() => void run(load), 250) })
onMounted(async () => {
  await run(load)
  technicians.value = await fetchTechnicians(config.workerRoles).catch(() => [])
  codes.value = await fetchFailureCodes().catch(() => [])
})
function open(o: Order) { original = o; edit.value = { ...o }; reason.value = ''; error.value = '' }
const same = (a: unknown, b: unknown) => (a ?? '') === (b ?? '') || (typeof a === 'string' && typeof b === 'string' && /^\d{4}-/.test(a) && new Date(a).getTime() === new Date(b).getTime())
async function save() {
  const patch = Object.fromEntries(Object.entries(edit.value!).filter(([k, v]) => k !== 'id' && k !== 'code' && k !== 'type' && !same(v, (original as unknown as Record<string, unknown>)[k])).map(([k, v]) => [k, v === '' ? null : v]))
  if (!Object.keys(patch).length) { edit.value = null; return }
  if (await run(() => supabase!.rpc('rpc_admin_update_order', { p_wo_id: edit.value!.id, p_patch: patch, p_reason: reason.value }), tx('اتصلح البلاغ', 'Order corrected'))) { const text = notice.value; edit.value = null; await run(load); notice.value = text }
}
async function remove(o: Order) {
  const why = window.prompt(tx(`هتمسح ${o.code} نهائي ومش هيرجع. اكتب السبب:`, `${o.code} will be deleted for good. Reason:`))
  if (!why?.trim()) return
  const { data: files } = await supabase!.from('work_order_attachments').select('storage_path').eq('work_order_id', o.id)
  if (await run(() => supabase!.rpc('rpc_admin_delete_order', { p_wo_id: o.id, p_reason: why }), `${o.code}: ${tx('اتمسح', 'deleted')}`)) {
    if (files?.length) void supabase!.storage.from('work-order-attachments').remove(files.map((f) => f.storage_path as string))
    orders.value = orders.value.filter((x) => x.id !== o.id)
  }
}
const stopMinutes = ref(0)
function openStop(s: Stop) { editStop.value = { ...s }; stopMinutes.value = Math.round((Date.parse(s.ended_at) - Date.parse(s.started_at)) / 60_000); error.value = '' }
const stopWhen = (s: Stop) => (s.shift && s.shift_day
  ? `${shiftAndDay(s.shift, s.shift_day, locale.locale)} · ${minutesText((Date.parse(s.ended_at) - Date.parse(s.started_at)) / 60_000, locale.locale)}`
  : `${formatDateTime(s.started_at, locale.locale)} ← ${formatDateTime(s.ended_at, locale.locale)}`)
async function saveStop() {
  const { id, started_at, ended_at, category, reason: text, shift } = editStop.value!
  // Known by shift and length only: the length is corrected, and the shift stays.
  const times = shift ? { ended_at: new Date(Date.parse(started_at) + stopMinutes.value * 60_000).toISOString() } : { started_at, ended_at }
  if (await run(() => supabase!.from('machine_internal_stops').update({ ...times, category, reason: text }).eq('id', id), tx('اتحفظ', 'Saved'))) { editStop.value = null; await run(load) }
}
async function removeStop(s: Stop) {
  if (window.confirm(tx(`تمسح توقف ${s.machine_id} نهائي؟`, `Delete this stop of ${s.machine_id} for good?`)) && await run(() => supabase!.from('machine_internal_stops').delete().eq('id', s.id), tx('اتمسح', 'Deleted'))) stops.value = stops.value.filter((x) => x.id !== s.id)
}
const catName = (c: string) => { const x = CATEGORIES.find((k) => k[0] === c); return x ? tx(x[1], x[2]) : c }
</script>

<template>
  <div class="space-y-4">
    <div class="flex flex-wrap items-center gap-2">
      <button type="button" class="chip" :class="{ 'is-on': tab === 'orders' }" @click="tab = 'orders'">{{ tx('أوامر الصيانة', 'Orders') }}</button><button type="button" class="chip" :class="{ 'is-on': tab === 'stops' }" @click="tab = 'stops'">{{ tx('التوقفات الداخلية', 'Internal stops') }}</button>
      <template v-if="tab === 'orders'">
        <label class="relative w-full sm:w-72"><Search :size="15" class="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-slate-400" /><input v-model="search" type="search" class="form-control !min-h-10 !py-1.5 !ps-9 !text-sm" :placeholder="tx('كود البلاغ أو العطل', 'Code or title')" :aria-label="tx('بحث', 'Search')" /></label>
        <select v-model="status" class="form-control !min-h-10 !w-auto !py-1.5 !text-sm" :aria-label="tx('الحالة', 'Status')"><option value="">{{ tx('كل الحالات', 'Every status') }}</option><option v-for="s in workOrderStatuses" :key="s.value" :value="s.value">{{ statusLabel(s.value, locale.locale) }}</option></select>
      </template>
    </div>
    <Notices :error="edit || editStop ? '' : error" :notice="notice" />

    <div class="surface-card overflow-hidden">
      <ul v-if="tab === 'orders'" class="divide-y divide-slate-100">
        <li v-if="!orders.length" class="p-8 text-center text-sm text-slate-500">{{ tx('مفيش بلاغات.', 'No orders.') }}</li>
        <li v-for="o in orders" :key="o.id" class="flex items-center gap-3 px-4 py-2.5">
          <RouterLink :to="`/work-orders/${o.id}`" class="min-w-0 flex-1"><b class="font-mono text-xs text-brand" dir="ltr">{{ o.code }}</b><span class="ms-2 text-sm font-semibold text-slate-800">{{ o.title }}</span><small class="block text-xs text-slate-500">{{ formatDateTime(o.created_at, locale.locale) }} · {{ priorityInfo(o.priority, locale.locale).label }}</small></RouterLink>
          <span class="hidden shrink-0 rounded-full px-2.5 py-1 text-xs font-semibold sm:inline" :class="statusClass(o.status)">{{ statusLabel(o.status, locale.locale) }}</span>
          <button type="button" class="grid h-9 w-9 place-items-center rounded-lg text-slate-600 hover:bg-brand-50" :aria-label="`${tx('عدّل', 'Edit')} ${o.code}`" @click="open(o)"><Pencil :size="16" /></button><button type="button" class="grid h-9 w-9 place-items-center rounded-lg text-red-600 hover:bg-red-50" :disabled="busy" :aria-label="`${tx('امسح', 'Delete')} ${o.code}`" @click="remove(o)"><Trash2 :size="16" /></button>
        </li>
      </ul>
      <ul v-else class="divide-y divide-slate-100">
        <li v-if="!stops.length" class="p-8 text-center text-sm text-slate-500">{{ tx('مفيش توقفات.', 'No stops.') }}</li>
        <li v-for="s in stops" :key="s.id" class="flex items-center gap-3 px-4 py-2.5">
          <span class="min-w-0 flex-1"><b class="font-mono text-xs text-brand" dir="ltr">{{ s.machine_id }}</b><span class="ms-2 text-sm font-semibold text-slate-800">{{ s.reason || catName(s.category) }}</span><small class="block text-xs text-slate-500">{{ stopWhen(s) }}</small></span>
          <button type="button" class="grid h-9 w-9 place-items-center rounded-lg text-slate-600 hover:bg-brand-50" :aria-label="`${tx('عدّل', 'Edit')} ${s.machine_id}`" @click="openStop(s)"><Pencil :size="16" /></button><button type="button" class="grid h-9 w-9 place-items-center rounded-lg text-red-600 hover:bg-red-50" :aria-label="`${tx('امسح', 'Delete')} ${s.machine_id}`" @click="removeStop(s)"><Trash2 :size="16" /></button>
        </li>
      </ul>
    </div>
    <p v-if="orders.length === LIMIT && tab === 'orders'" class="text-xs text-slate-500">{{ tx(`آخر ${LIMIT} بلاغ. ابحث بالكود عشان تلاقي الأقدم.`, `The latest ${LIMIT}. Search by code for older ones.`) }}</p>

    <div v-if="edit" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="edit = null">
      <form role="dialog" aria-modal="true" :aria-label="`${tx('تصحيح', 'Correct')} ${edit.code}`" class="max-h-[92vh] w-full max-w-2xl space-y-4 overflow-y-auto rounded-2xl bg-white p-6" @submit.prevent="save">
        <h2 class="text-lg font-extrabold text-brand-navy">{{ tx('تصحيح', 'Correct') }} <span dir="ltr">{{ edit.code }}</span></h2>
        <div class="grid gap-3 sm:grid-cols-2">
          <label class="text-sm font-bold text-slate-700 sm:col-span-2">{{ tx('العطل', 'Title') }}<input v-model="edit.title" required maxlength="200" class="form-control mt-1" /></label>
          <label class="text-sm font-bold text-slate-700">{{ tx('الحالة', 'Status') }}<select v-model="edit.status" class="form-control mt-1"><option v-for="s in workOrderStatuses" :key="s.value" :value="s.value">{{ statusLabel(s.value, locale.locale) }}</option></select></label>
          <label class="text-sm font-bold text-slate-700">{{ tx('الأولوية', 'Priority') }}<select v-model="edit.priority" class="form-control mt-1"><option v-for="p in workOrderPriorities" :key="p.value" :value="p.value">{{ priorityInfo(p.value, locale.locale).label }}</option></select></label>
          <label v-if="edit.type === 'breakdown'" class="text-sm font-bold text-slate-700">{{ tx('النوع', 'Type') }}<select v-model="edit.breakdown_type" class="form-control mt-1"><option v-for="[v, ar, en] in TYPES" :key="v" :value="v">{{ tx(ar, en) }}</option></select></label>
          <label v-if="edit.status !== 'open'" class="text-sm font-bold text-slate-700">{{ tx('الفني', 'Technician') }}<select v-model="edit.assigned_to_technician_id" class="form-control mt-1"><option :value="null">—</option><option v-for="p in technicians" :key="p.id" :value="p.id">{{ p.full_name }}</option></select></label>
          <label class="text-sm font-bold text-slate-700">{{ tx('وقت البلاغ', 'Reported at') }}<input :value="local(edit.created_at)" type="datetime-local" required class="form-control mt-1" dir="ltr" @change="setTime('created_at', ($event.target as HTMLInputElement).value)" /></label>
          <label v-if="done" class="text-sm font-bold text-slate-700">{{ tx('اتصلح إمتى', 'Repaired at') }}<input :value="local(edit.completed_at)" type="datetime-local" class="form-control mt-1" dir="ltr" @change="setTime('completed_at', ($event.target as HTMLInputElement).value)" /></label>
          <label v-else class="text-sm font-bold text-slate-700">{{ tx('آخر ميعاد', 'Due') }}<input :value="local(edit.due_at)" type="datetime-local" class="form-control mt-1" dir="ltr" @change="setTime('due_at', ($event.target as HTMLInputElement).value)" /></label>
          <template v-if="done">
            <label class="text-sm font-bold text-slate-700">{{ tx('كود العطل', 'Failure code') }}<select v-model="edit.failure_code" class="form-control mt-1"><option :value="null">—</option><option v-for="c in codes" :key="c.code" :value="c.code">{{ locale.locale === 'ar' ? c.name_ar : c.name_en }}</option></select></label>
            <label class="text-sm font-bold text-slate-700">{{ tx('السبب', 'Cause') }}<input v-model="edit.root_cause" maxlength="2000" class="form-control mt-1" /></label>
            <label class="text-sm font-bold text-slate-700 sm:col-span-2">{{ tx('اللي اتعمل', 'Work done') }}<textarea v-model="edit.actions_taken" rows="2" maxlength="2000" class="form-control mt-1 !min-h-0" /></label>
          </template>
          <label class="text-sm font-bold text-slate-700 sm:col-span-2">{{ tx('سبب التصحيح (بيتسجل)', 'Reason for the correction (kept)') }}<input v-model="reason" required maxlength="500" class="form-control mt-1" /></label>
        </div>
        <Notices :error="error" />
        <div class="flex justify-end gap-2"><button type="button" class="btn-outline" @click="edit = null">{{ tx('إلغاء', 'Cancel') }}</button><button class="btn-blue" :disabled="busy">{{ tx('حفظ التصحيح', 'Save') }}</button></div>
      </form>
    </div>
    <div v-if="editStop" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="editStop = null">
      <form role="dialog" aria-modal="true" :aria-label="tx('تعديل التوقف', 'Edit the stop')" class="w-full max-w-md space-y-3 rounded-2xl bg-white p-6" @submit.prevent="saveStop">
        <h2 class="text-lg font-extrabold text-brand-navy">{{ tx('توقف', 'Stop of') }} <span dir="ltr">{{ editStop.machine_id }}</span></h2>
        <label v-if="editStop.shift && editStop.shift_day" class="block text-sm font-bold text-slate-700">{{ shiftAndDay(editStop.shift, editStop.shift_day, locale.locale) }}: {{ tx('المدة بالدقايق', 'length in minutes') }}<input v-model.number="stopMinutes" type="number" min="1" max="1440" required class="form-control mt-1" /></label>
        <template v-else><label class="block text-sm font-bold text-slate-700">{{ tx('من', 'From') }}<input :value="local(editStop.started_at)" type="datetime-local" required class="form-control mt-1" dir="ltr" @change="editStop.started_at = iso(($event.target as HTMLInputElement).value)!" /></label><label class="block text-sm font-bold text-slate-700">{{ tx('إلى', 'To') }}<input :value="local(editStop.ended_at)" type="datetime-local" required class="form-control mt-1" dir="ltr" @change="editStop.ended_at = iso(($event.target as HTMLInputElement).value)!" /></label></template>
        <label class="block text-sm font-bold text-slate-700">{{ tx('النوع', 'Type') }}<select v-model="editStop.category" class="form-control mt-1"><option v-for="[v, ar, en] in CATEGORIES" :key="v" :value="v">{{ tx(ar, en) }}</option></select></label><label class="block text-sm font-bold text-slate-700">{{ tx('السبب', 'Reason') }}<input v-model="editStop.reason" maxlength="500" class="form-control mt-1" /></label>
        <Notices :error="error" /><div class="flex justify-end gap-2"><button type="button" class="btn-outline" @click="editStop = null">{{ tx('إلغاء', 'Cancel') }}</button><button class="btn-blue" :disabled="busy">{{ tx('حفظ', 'Save') }}</button></div>
      </form>
    </div>
  </div>
</template>
