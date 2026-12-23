<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { ChevronLeft, ChevronRight, Trash2 } from 'lucide-vue-next'
import { liveChannel, supabase } from '../api/supabase'
import { useAuthStore } from '../stores/auth'
import { useConfigStore } from '../stores/config'
import { useFactoryStore } from '../stores/factory'
import { useLocaleStore } from '../stores/locale'
import { friendlyError } from '../lib/adminUi'
import { createLiveRefresh } from '../lib/liveRefresh'
import { relativeTime } from '../lib/workOrders'
import { PARTIAL_TONE, addNote, deleteNote, fetchNotes, fetchShift, holdLabel, saveCrew, shiftAfter, shiftBefore, specialtyLabel, type ShiftNote, type ShiftSummary } from '../lib/field'

/** One shift on one page: how many technicians there were, what they finished, what waits and why, and what still runs in part. */
const auth = useAuthStore()
const config = useConfigStore()
const factory = useFactoryStore()
const locale = useLocaleStore()
const lang = computed(() => locale.locale)
const tx = (ar: string, en: string) => (lang.value === 'ar' ? ar : en)
const data = ref<ShiftSummary | null>(null)
const notes = ref<ShiftNote[]>([])
const names = ref<Record<string, string>>({})
const at = ref<{ day: string; shift: string } | null>(null)
const error = ref('')
const loading = ref(true)
const factoryCode = computed(() => (factory.selected === 'all' ? null : factory.selected))
/** A crew and a note belong to one factory. */
const oneFactory = computed(() => factoryCode.value ?? (factory.factories.length === 1 ? factory.factories[0].code : null))
const SHIFT_NAMES: Record<string, [string, string]> = { shift1: ['الوردية الأولى', 'First shift'], shift2: ['الوردية التانية', 'Second shift'], shift3: ['الوردية التالتة', 'Third shift'] }
const hour = (iso: string) => new Date(iso).toLocaleTimeString(lang.value === 'ar' ? 'ar-EG' : 'en-GB', { hour: 'numeric', minute: '2-digit', timeZone: 'Africa/Cairo' })
const title = computed(() => (data.value ? `${SHIFT_NAMES[data.value.shift]?.[lang.value === 'ar' ? 0 : 1]} · ${new Date(`${data.value.day}T12:00:00`).toLocaleDateString(lang.value === 'ar' ? 'ar-EG' : 'en-GB', { weekday: 'long', day: 'numeric', month: 'long' })}` : ''))
const duration = (minutes: number) => { const h = Math.floor(minutes / 60); const m = Math.round(minutes % 60); return lang.value === 'ar' ? (h ? `${h} س${m ? ` ${m} د` : ''}` : `${m} د`) : h ? `${h} h${m ? ` ${m} m` : ''}` : `${m} m` }

let request = 0
async function load() {
  const mine = ++request
  try {
    const next = await fetchShift(at.value?.day ?? null, at.value?.shift ?? null, factoryCode.value)
    const list = await fetchNotes(next.day, next.shift, factoryCode.value)
    if (mine !== request) return
    data.value = next; notes.value = list; error.value = ''
    crew.value = next.crew ?? null
    const missing = [...new Set(list.map((n) => n.author))].filter((id) => !names.value[id])
    if (missing.length) {
      const { data: rows } = await supabase!.rpc('rpc_people_names', { p_ids: missing })
      for (const r of (rows ?? []) as { id: string; full_name: string }[]) names.value[r.id] = r.full_name
    }
  } catch (cause) { if (mine === request) error.value = friendlyError(cause, lang.value === 'ar') } finally { if (mine === request) loading.value = false }
}
const live = createLiveRefresh(load)
let channel: RealtimeChannel | null = null
onMounted(() => {
  void load()
  channel = liveChannel('web-shift')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'work_orders' }, () => live.request())
    .on('postgres_changes', { event: '*', schema: 'public', table: 'shift_notes' }, () => live.request())
    .subscribe()
})
onUnmounted(() => { live.dispose(); if (channel && supabase) void supabase.removeChannel(channel) })
watch(factoryCode, () => void load())
function move(to: { day: string; shift: string }) { at.value = to; void load() }
const goBack = () => data.value && move(shiftBefore(data.value.day, data.value.shift))
const goOn = () => data.value && !data.value.now && move(shiftAfter(data.value.day, data.value.shift))

// ---------- crew ----------
const crew = ref<number | null>(null)
const saving = ref(false)
const technicians = computed(() => data.value?.crew ?? data.value?.worked ?? 0)
const perPerson = computed(() => (data.value && technicians.value ? (data.value.finished / technicians.value).toFixed(1) : '—'))
async function act(work: () => Promise<unknown>) {
  if (saving.value) return
  saving.value = true; error.value = ''
  try { await work(); await load() } catch (cause) { error.value = friendlyError(cause, lang.value === 'ar') } finally { saving.value = false }
}
const saveCount = () => data.value && oneFactory.value && crew.value !== null && act(() => saveCrew(data.value!.day, data.value!.shift, oneFactory.value!, crew.value!, auth.user!.id))

// ---------- notes ----------
const text = ref('')
const about = ref('')
const orders = computed(() => [...(data.value?.waiting ?? []), ...(data.value?.partial ?? [])].filter((o, i, all) => all.findIndex((x) => x.id === o.id) === i))
const canWrite = computed(() => Boolean(data.value?.now && (oneFactory.value || about.value)))
const write = () => text.value.trim() && canWrite.value && act(async () => { await addNote(text.value, oneFactory.value ?? 'power', about.value || null, data.value!.day, data.value!.shift); text.value = ''; about.value = '' })
const tiles = computed(() => {
  const d = data.value
  if (!d) return []
  return [
    { n: d.opened, label: tx('بلاغ جه', 'reported'), tone: '#C62828' },
    { n: d.finished, label: tx('بلاغ اتصلح', 'repaired'), tone: '#157A57' },
    { n: perPerson.value, label: tx('بلاغ لكل فني', 'per technician'), tone: '#0C4595' },
    { n: d.stopped_now, label: tx('ماكينة واقفة دلوقتي', 'machines stopped now'), tone: '#C62828' },
    { n: d.partial.length, label: tx('شغالة جزئي وبلاغها مفتوح', 'run in part, still open'), tone: PARTIAL_TONE },
    { n: d.waiting.length, label: tx('بلاغ متعلّق', 'waiting'), tone: '#B45309' },
  ]
})
</script>

<template>
  <div :dir="locale.direction" class="space-y-5">
    <header class="page-head !mb-0">
      <div><h1>{{ tx('الوردية', 'The shift') }}</h1><p class="sub">{{ title }}<template v-if="data"> · {{ hour(data.from) }} – {{ hour(data.to) }}</template></p></div>
      <div v-if="data" class="flex flex-wrap items-center gap-2">
        <button type="button" class="btn-outline" @click="goBack"><component :is="locale.direction === 'rtl' ? ChevronRight : ChevronLeft" :size="16" />{{ tx('اللي قبلها', 'Before') }}</button>
        <button type="button" class="btn-outline" :disabled="data.now" @click="goOn">{{ tx('اللي بعدها', 'After') }}<component :is="locale.direction === 'rtl' ? ChevronLeft : ChevronRight" :size="16" /></button>
        <button v-if="!data.now" type="button" class="btn-blue" @click="at = null; load()">{{ tx('الوردية الحالية', 'Now') }}</button>
      </div>
    </header>
    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <div v-if="loading && !data" class="skeleton h-40 rounded-2xl" role="status"></div>
    <template v-if="data">
      <section class="panel grid gap-5 p-5 lg:grid-cols-[auto_1fr]">
        <form class="lg:border-e lg:border-slate-200 lg:pe-6" @submit.prevent="saveCount">
          <p class="text-sm font-bold text-slate-700">{{ tx('عدد الفنيين الفعلي', 'Technicians in the shift') }}</p>
          <div v-if="config.can('order_assign') && oneFactory" class="mt-2 flex items-center gap-2">
            <input v-model.number="crew" type="number" min="0" max="200" class="form-control !w-24 !text-2xl !font-extrabold" :placeholder="String(data.worked)" :aria-label="tx('عدد الفنيين', 'Technicians')" data-testid="crew" />
            <button type="submit" class="btn-blue" :disabled="saving || crew === null || crew === data.crew">{{ tx('احفظ', 'Save') }}</button>
          </div>
          <p v-else class="mt-1 text-3xl font-extrabold tabular-nums text-brand-navy">{{ technicians }}</p>
          <p class="mt-2 max-w-56 text-xs leading-5 text-slate-600">{{ tx(`اشتغلوا على السيستم: ${data.worked}`, `Seen in the system: ${data.worked}`) }}<template v-if="config.can('order_assign') && !oneFactory"><br />{{ tx('اختار مصنع من فوق عشان تكتب العدد.', 'Choose a factory above to write the number.') }}</template></p>
        </form>
        <div class="grid grid-cols-2 gap-x-6 gap-y-5 sm:grid-cols-3">
          <div v-for="tile in tiles" :key="tile.label"><p class="text-3xl font-extrabold leading-none tabular-nums" :style="{ color: tile.n ? tile.tone : '#64748b' }">{{ tile.n }}</p><p class="mt-1 text-xs font-semibold text-slate-600">{{ tile.label }}</p></div>
        </div>
        <p v-if="data.outside_minutes || data.inside_minutes" class="text-sm leading-6 text-slate-700 lg:col-span-2">{{ tx('وقت التعليق في الوردية:', 'Waiting time in this shift:') }} <b>{{ duration(data.outside_minutes) }}</b> {{ tx('مش على الصيانة (قطع وشراء وتصنيع وخامات)', 'outside maintenance (parts, purchase, making, material)') }}<template v-if="data.inside_minutes"> · <b>{{ duration(data.inside_minutes) }}</b> {{ tx('قرار أو فني مشغول', 'a decision or a busy technician') }}</template></p>
      </section>

      <div class="grid gap-5 xl:grid-cols-2">
        <section class="panel p-5">
          <h2 class="text-lg font-extrabold text-brand-navy">{{ tx('رجعت تشتغل جزئي', 'Back in part') }}</h2>
          <p class="text-xs text-slate-600">{{ tx('الماكينة شغالة بس المشكلة لسه مخلصتش.', 'The machine runs, but the repair is not complete.') }}</p>
          <p v-if="!data.partial.length" class="mt-3 text-sm text-slate-500">{{ tx('مفيش.', 'None.') }}</p>
          <RouterLink v-for="o in data.partial" :key="o.id" :to="`/work-orders/${o.id}`" class="mt-2 flex items-center gap-3 rounded-xl bg-slate-50 p-3 hover:bg-brand-50">
            <span class="grid h-11 w-11 shrink-0 place-items-center rounded-full text-xs font-extrabold text-white" :style="{ background: PARTIAL_TONE }">{{ o.percent }}%</span>
            <span class="min-w-0"><b class="block truncate text-sm">{{ o.machine }} · {{ o.title }}</b><small class="text-slate-600">{{ o.code }} · {{ relativeTime(o.since, lang) }}</small></span>
          </RouterLink>
        </section>
        <section class="panel p-5">
          <h2 class="text-lg font-extrabold text-brand-navy">{{ tx('متعلّق على إيه', 'What waits, and why') }}</h2>
          <p v-if="!data.waiting.length" class="mt-3 text-sm text-slate-500">{{ tx('مفيش بلاغات متعلّقة.', 'Nothing is waiting.') }}</p>
          <RouterLink v-for="o in data.waiting" :key="o.id" :to="`/work-orders/${o.id}`" class="mt-2 block rounded-xl bg-slate-50 p-3 hover:bg-brand-50">
            <b class="block truncate text-sm">{{ o.machine }} · {{ o.title }}</b>
            <span class="mt-1 flex flex-wrap items-center gap-2 text-xs"><span class="rounded-full bg-orange-100 px-2.5 py-0.5 font-bold text-orange-900">{{ holdLabel(o.reason, lang) }}</span><span class="text-slate-600">{{ relativeTime(o.since, lang) }}</span><span v-if="o.outside" class="font-semibold text-slate-700">{{ tx('مش على الصيانة', 'not maintenance') }}</span></span>
            <span v-if="o.note && o.note !== holdLabel(o.reason, 'ar')" class="mt-1 block text-xs text-slate-700" dir="auto">{{ o.note }}</span>
          </RouterLink>
        </section>
        <section class="panel p-5">
          <h2 class="text-lg font-extrabold text-brand-navy">{{ tx('الفنيين', 'Technicians') }}</h2>
          <p v-if="!data.people.length" class="mt-3 text-sm text-slate-500">{{ tx('محدش عليه بلاغات.', 'Nobody has orders.') }}</p>
          <table v-else class="mt-3 w-full text-sm">
            <thead class="text-xs text-slate-600"><tr><th class="pb-2 text-start font-bold">{{ tx('الفني', 'Name') }}</th><th class="pb-2 text-start font-bold">{{ tx('شغال على', 'Working on') }}</th><th class="pb-2 text-center font-bold">{{ tx('عليه', 'Has') }}</th><th class="pb-2 text-center font-bold">{{ tx('خلّص', 'Finished') }}</th></tr></thead>
            <tbody><tr v-for="p in data.people" :key="p.id" class="border-t border-slate-100"><td class="py-2"><b>{{ p.name }}</b><small class="block text-slate-600">{{ specialtyLabel(p.specialty, lang) }}</small></td><td class="py-2 text-xs font-semibold" :class="p.working_on ? 'text-orange-800' : 'text-slate-500'">{{ p.working_on || '—' }}</td><td class="py-2 text-center tabular-nums">{{ p.orders }}</td><td class="py-2 text-center font-bold tabular-nums">{{ p.finished }}</td></tr></tbody>
          </table>
        </section>
        <section class="panel p-5">
          <h2 class="text-lg font-extrabold text-brand-navy">{{ tx('ملاحظات الوردية', 'Shift notes') }}</h2>
          <form v-if="data.now" class="mt-3 space-y-2" @submit.prevent="write">
            <textarea v-model="text" rows="2" maxlength="500" class="form-control !text-sm" :placeholder="tx('اتفاق أو أولوية: مثلًا الفني يخلص DR01 الأول وبعدها EX04', 'An agreement or a priority')" :aria-label="tx('ملاحظة', 'Note')"></textarea>
            <div class="flex flex-wrap items-center gap-2">
              <select v-model="about" class="form-control !min-h-9 !w-auto !py-1.5 !text-xs" :aria-label="tx('عن بلاغ', 'About an order')"><option value="">{{ tx('عامة', 'General') }}</option><option v-for="o in orders" :key="o.id" :value="o.id">{{ o.code }}</option></select>
              <button type="submit" class="btn-blue" :disabled="saving || !text.trim() || !canWrite">{{ tx('سجّل', 'Write') }}</button>
              <span v-if="!canWrite" class="text-xs text-slate-600">{{ tx('اختار مصنع من فوق الأول.', 'Choose a factory above first.') }}</span>
            </div>
          </form>
          <p v-if="!notes.length" class="mt-3 text-sm text-slate-500">{{ tx('مفيش ملاحظات.', 'No notes.') }}</p>
          <ul class="mt-3 space-y-2">
            <li v-for="n in notes" :key="n.id" class="flex items-start gap-2 rounded-xl bg-slate-50 p-3 text-sm">
              <div class="min-w-0 flex-1"><p dir="auto" class="whitespace-pre-wrap leading-6">{{ n.body }}</p><small class="text-slate-600">{{ names[n.author] ?? '' }} · {{ hour(n.created_at) }}<template v-if="n.order"> · <RouterLink :to="`/work-orders/${n.work_order_id}`" class="font-bold text-brand">{{ n.order.code }}</RouterLink></template></small></div>
              <button v-if="n.author === auth.user?.id || auth.isAdmin" type="button" class="grid h-8 w-8 shrink-0 place-items-center rounded-lg text-slate-500 hover:bg-red-50 hover:text-red-700" :aria-label="tx('امسح الملاحظة', 'Delete the note')" @click="act(() => deleteNote(n.id))"><Trash2 :size="15" /></button>
            </li>
          </ul>
        </section>
      </div>
    </template>
  </div>
</template>
