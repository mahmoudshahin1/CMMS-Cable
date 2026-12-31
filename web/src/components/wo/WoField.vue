<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useLocaleStore } from '../../stores/locale'
import { friendlyError } from '../../lib/adminUi'
import { relativeTime, resumeWorkOrder } from '../../lib/workOrders'
import { HOLDS, KINDS, PARTIAL_TONE, fetchHelpers, holdLabel, holdOrder, kindLabel, loadText, partialLabel, setHelpers, setKind, setRunning, specialtyLabel, type TechnicianLoad } from '../../lib/field'

/** How the machine runs now, why the order waits, what kind of work it is and who else is on it. */
const props = defineProps<{
  order: { id: string; version: number; status: string; type: string; assigned_to_technician_id: string | null; work_kind?: string | null; hold_reason?: string | null; hold_since?: string | null; running_percent?: number | null; partial_since?: string | null; updated_at: string }
  /** Works on it, or leads it: may hold it and go on. */
  onTheJob: boolean
  canAssign: boolean
  helpersOn: boolean
  canRun: boolean
  canHold: boolean
  technicians: TechnicianLoad[]
  people: Record<string, string>
}>()
const emit = defineEmits<{ changed: [] }>()
const locale = useLocaleStore()
const lang = computed(() => locale.locale)
const tx = (ar: string, en: string) => (lang.value === 'ar' ? ar : en)
const busy = ref(false)
const error = ref('')
const open = computed(() => ['open', 'assigned', 'inProgress', 'pendingParts'].includes(props.order.status))
const runs = computed(() => open.value && ['breakdown', 'corrective'].includes(props.order.type))
const panel = ref<'' | 'hold' | 'run' | 'helpers'>('')
const percent = ref(50)
const note = ref('')
const reason = ref('')
const helpers = ref<string[]>([])
const picked = ref<string[]>([])

watch(() => [props.order.id, props.order.updated_at], async () => {
  try { helpers.value = await fetchHelpers(props.order.id) } catch { helpers.value = [] }
}, { immediate: true })
function show(which: typeof panel.value) {
  error.value = ''; note.value = ''
  panel.value = panel.value === which ? '' : which
  if (which === 'run') percent.value = props.order.running_percent ?? 50
  if (which === 'hold') reason.value = ''
  if (which === 'helpers') picked.value = [...helpers.value]
}
async function act(work: () => Promise<unknown>) {
  if (busy.value) return
  busy.value = true; error.value = ''
  try { await work(); panel.value = ''; emit('changed') } catch (cause) { error.value = friendlyError(cause, lang.value === 'ar') } finally { busy.value = false }
}
const nameOf = (id: string) => props.technicians.find((t) => t.id === id)?.full_name ?? props.people[id] ?? '…'
const others = computed(() => props.technicians.filter((t) => t.id !== props.order.assigned_to_technician_id))
const toggle = (id: string) => { picked.value = picked.value.includes(id) ? picked.value.filter((x) => x !== id) : [...picked.value, id] }
</script>

<template>
  <section v-if="open" class="panel p-5" data-testid="wo-field">
    <div class="flex flex-wrap items-center gap-2">
      <template v-if="runs">
        <span v-if="order.running_percent" class="rounded-full px-3 py-1 text-xs font-bold text-white" :style="{ background: PARTIAL_TONE }">{{ partialLabel(order.running_percent, lang) }}</span>
        <span v-else class="rounded-full bg-red-700 px-3 py-1 text-xs font-bold text-white">{{ tx('الماكينة واقفة', 'The machine is stopped') }}</span>
        <span v-if="order.running_percent && order.partial_since" class="text-xs text-slate-600">{{ relativeTime(order.partial_since, lang) }}</span>
      </template>
      <span v-if="order.status === 'pendingParts'" class="rounded-full bg-orange-100 px-3 py-1 text-xs font-bold text-orange-900">{{ holdLabel(order.hold_reason, lang) || tx('متعلّق', 'Waiting') }}<template v-if="order.hold_since"> · {{ relativeTime(order.hold_since, lang) }}</template></span>
      <span v-if="order.work_kind && order.work_kind !== 'repair'" class="rounded-full bg-slate-100 px-3 py-1 text-xs font-bold text-slate-700">{{ kindLabel(order.work_kind, lang) }}</span>
      <span v-for="id in helpers" :key="id" class="rounded-full bg-brand-50 px-3 py-1 text-xs font-bold text-brand-dark">+ {{ nameOf(id) }}</span>
    </div>
    <div v-if="canRun || canHold || canAssign" class="mt-3 flex flex-wrap gap-2">
      <button v-if="runs && canRun" type="button" class="btn-outline" :aria-expanded="panel === 'run'" @click="show('run')">{{ order.running_percent ? tx('غيّر نسبة التشغيل', 'Change the percentage') : tx('شغالة جزئي', 'Runs in part') }}</button>
      <button v-if="runs && canRun && order.running_percent" type="button" class="btn-danger" :disabled="busy" @click="act(() => setRunning(order.id, null))">{{ tx('وقفت تاني', 'Stopped again') }}</button>
      <button v-if="order.status === 'inProgress' && onTheJob && canHold" type="button" class="btn-outline" :aria-expanded="panel === 'hold'" @click="show('hold')">{{ tx('الشغل متعلّق على إيه؟', 'Waiting for something') }}</button>
      <button v-if="order.status === 'pendingParts' && onTheJob" type="button" class="btn-blue" :disabled="busy" @click="act(() => resumeWorkOrder(order))">{{ tx('كمّل الشغل', 'Go on with the work') }}</button>
      <button v-if="canAssign && helpersOn" type="button" class="btn-outline" :aria-expanded="panel === 'helpers'" @click="show('helpers')">{{ tx('فنيين معاه', 'More technicians') }}<b v-if="helpers.length">{{ helpers.length }}</b></button>
    </div>
    <div v-if="canAssign" class="mt-3 flex flex-wrap items-center gap-1.5" role="group" :aria-label="tx('نوع الشغل', 'Kind of work')">
      <span class="text-xs font-bold text-slate-600">{{ tx('نوع الشغل', 'Kind of work') }}</span>
      <button v-for="k in KINDS" :key="k.code" type="button" class="chip" :class="{ 'is-on': (order.work_kind ?? 'repair') === k.code }" :aria-pressed="(order.work_kind ?? 'repair') === k.code" :disabled="busy" @click="(order.work_kind ?? 'repair') !== k.code && act(() => setKind(order.id, k.code))">{{ k[lang] }}</button>
    </div>

    <form v-if="panel === 'run'" class="mt-3 space-y-3 rounded-xl bg-slate-50 p-4" @submit.prevent="act(() => setRunning(order.id, percent, note))">
      <p class="text-sm font-bold text-slate-800">{{ tx('شغالة بكام في المية؟', 'At what percentage does it run?') }}</p>
      <div class="flex flex-wrap items-center gap-2">
        <button v-for="p in [25, 50, 75, 90]" :key="p" type="button" class="chip" :class="{ 'is-on': percent === p }" :aria-pressed="percent === p" @click="percent = p">{{ p }}%</button>
        <input v-model.number="percent" type="number" min="1" max="99" required class="form-control !min-h-9 !w-20 !py-1.5 !text-sm" :aria-label="tx('النسبة', 'Percentage')" />
      </div>
      <input v-model="note" class="form-control !text-sm" maxlength="300" :placeholder="tx('ملاحظة: مثلًا من غير الخط التاني (اختياري)', 'A note (optional)')" :aria-label="tx('ملاحظة', 'Note')" />
      <p class="text-xs text-slate-600">{{ tx('البلاغ بيفضل مفتوح لحد ما الإصلاح يكمل، ووقت التوقف بيقف من دلوقتي.', 'The order stays open until the repair is complete. The stop ends now.') }}</p>
      <button type="submit" class="btn-blue" :disabled="busy">{{ tx('احفظ', 'Save') }}</button>
    </form>
    <form v-else-if="panel === 'hold'" class="mt-3 space-y-3 rounded-xl bg-slate-50 p-4" @submit.prevent="act(() => holdOrder(order, reason, note))">
      <p class="text-sm font-bold text-slate-800">{{ tx('الشغل متعلّق على إيه؟', 'What is it waiting for?') }}</p>
      <div class="flex flex-wrap gap-2"><button v-for="h in HOLDS" :key="h.code" type="button" class="chip" :class="{ 'is-on': reason === h.code }" :aria-pressed="reason === h.code" @click="reason = h.code">{{ h[lang] }}</button></div>
      <input v-model="note" class="form-control !text-sm" maxlength="500" :placeholder="tx('تفاصيل: القطعة، المورد، الورشة... (اختياري)', 'Details (optional)')" :aria-label="tx('تفاصيل', 'Details')" />
      <p v-if="HOLDS.find((h) => h.code === reason)?.outside" class="text-xs font-semibold text-slate-700">{{ tx('الوقت ده مش محسوب على الصيانة.', 'This time does not count against maintenance.') }}</p>
      <button type="submit" class="btn-blue" :disabled="busy || !reason">{{ tx('علّق الشغل', 'Put on hold') }}</button>
    </form>
    <form v-else-if="panel === 'helpers'" class="mt-3 space-y-3 rounded-xl bg-slate-50 p-4" @submit.prevent="act(() => setHelpers(order.id, picked))">
      <p class="text-sm font-bold text-slate-800">{{ tx('مين معاه على نفس البلاغ؟', 'Who else is on this order?') }}</p>
      <div class="grid max-h-64 gap-1 overflow-y-auto sm:grid-cols-2">
        <label v-for="p in others" :key="p.id" class="flex cursor-pointer items-center gap-2 rounded-lg bg-white px-3 py-2 text-sm"><input type="checkbox" class="h-4 w-4" :checked="picked.includes(p.id)" @change="toggle(p.id)" /><span class="min-w-0"><b class="block truncate">{{ p.full_name }}</b><small :class="p.working_on ? 'text-orange-800' : 'text-slate-600'">{{ [specialtyLabel(p.specialty, lang), loadText(p, lang)].filter(Boolean).join(' · ') }}</small></span></label>
      </div>
      <button type="submit" class="btn-blue" :disabled="busy">{{ tx('احفظ', 'Save') }}</button>
    </form>
    <p v-if="error" class="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
  </section>
</template>
