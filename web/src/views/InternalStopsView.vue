<script setup lang="ts">
import { friendlyError } from '../lib/adminUi'
import { computed, onMounted, ref } from 'vue'
import { RouterLink } from 'vue-router'
import { supabase } from '../api/supabase'
import { useAuthStore } from '../stores/auth'
import { useConfigStore } from '../stores/config'
import { useLocaleStore } from '../stores/locale'
import { fetchInternalStops, INTERNAL_STOP_CATEGORIES, logInternalStop, type InternalStop, type InternalStopCategory } from '../lib/machineReports'

type M = { id: string; code: string; name: string; department: string }
const auth = useAuthStore()
const locale = useLocaleStore()
const config = useConfigStore()
const ar = computed(() => locale.locale === 'ar')
const tx = (a: string, e: string) => (ar.value ? a : e)

const machines = ref<M[]>([])
const stops = ref<InternalStop[]>([])
const error = ref('')
const notice = ref('')
const saving = ref(false)

const toLocalInput = (d: Date) => new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16)
const now = new Date()
const form = ref({ machineId: '', from: toLocalInput(new Date(now.getTime() - 3600_000)), to: toLocalInput(now), category: 'internal' as InternalStopCategory, reason: '' })

const catLabel = (c: string) => ({
  internal: tx('توقف داخلي (تغيير مقاس / ضبط…)', 'Internal (size change / adjustment…)'),
  mechanical: tx('ميكانيكا', 'Mechanical'),
  electrical: tx('كهرباء', 'Electrical'),
  mechanical_electrical: tx('ميكانيكا وكهرباء', 'Mechanical + electrical'),
}[c] ?? c)
const shortLabel = (c: InternalStopCategory) => (c === 'internal' ? tx('داخلي', 'Internal') : catLabel(c))
const quickMinutes = [15, 30, 60, 120]
function setMinutes(m: number) {
  const end = new Date()
  form.value.to = toLocalInput(end)
  form.value.from = toLocalInput(new Date(end.getTime() - m * 60_000))
}
const machineName = (id: string) => machines.value.find((m) => m.id === id)?.code ?? id
const minutes = computed(() => Math.round((new Date(form.value.to).getTime() - new Date(form.value.from).getTime()) / 60000))
const fmtDur = (a: string, b: string) => { const m = Math.round((new Date(b).getTime() - new Date(a).getTime()) / 60000); return m >= 60 ? `${Math.floor(m / 60)}${tx('س', 'h')} ${m % 60}${tx('د', 'm')}` : `${m}${tx('د', 'm')}` }

async function load() {
  error.value = ''
  try {
    if (!supabase) throw new Error('Supabase is not configured')
    const { data, error: e } = await supabase.from('machines').select('id, code, name, department').order('code')
    if (e) throw e
    const all = (data ?? []) as M[]
    const own = auth.allDepartments
    machines.value = auth.isAdmin || !own.length ? all : all.filter((m) => own.includes(m.department))
    if (machines.value.length === 1) form.value.machineId = machines.value[0]!.id
    stops.value = await fetchInternalStops(new Date(Date.now() - 14 * 86400_000).toISOString())
  } catch (e) { error.value = friendlyError(e, locale.locale === 'ar') }
}

async function save() {
  error.value = ''; notice.value = ''
  if (!form.value.machineId) { error.value = tx('اختار الماكينة', 'Choose a machine'); return }
  if (minutes.value <= 0) { error.value = tx('وقت النهاية لازم يكون بعد البداية', 'End must be after start'); return }
  saving.value = true
  try {
    await logInternalStop({ machineId: form.value.machineId, startedAt: new Date(form.value.from), endedAt: new Date(form.value.to), category: form.value.category, reason: form.value.reason })
    notice.value = tx('تم التسجيل', 'Saved')
    form.value.reason = ''
    stops.value = await fetchInternalStops(new Date(Date.now() - 14 * 86400_000).toISOString())
  } catch (e) { error.value = friendlyError(e, locale.locale === 'ar') } finally { saving.value = false }
}
onMounted(load)
</script>

<template>
  <section class="mx-auto max-w-4xl space-y-4">
    <header class="page-head !mb-0">
      <div>
        <h1 class="flex flex-wrap items-center gap-2">{{ tx('التوقفات الداخلية', 'Internal stops') }}<span v-if="config.internalStops === 'trial'" class="rounded-full bg-amber-100 px-2.5 py-0.5 text-xs font-bold text-amber-800">{{ tx('تجريبي', 'Trial') }}</span></h1>
        <p class="sub">{{ tx('بتتسجل على الماكينة وبتظهر في التقرير بس، ومبتروحش للصيانة.', 'Kept on the machine and shown in the report only; never sent to maintenance.') }}</p>
      </div>
    </header>
    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <p v-if="notice" class="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-800" role="status">{{ notice }}</p>

    <form class="surface-card grid gap-4 p-4 sm:p-5" @submit.prevent="save">
      <label class="field">{{ tx('الماكينة', 'Machine') }}
        <select v-model="form.machineId" class="form-control" data-testid="internal-machine"><option value="" disabled>{{ tx('اختار الماكينة', 'Choose a machine') }}</option><option v-for="m in machines" :key="m.id" :value="m.id">{{ m.code }} — {{ m.name }}</option></select>
      </label>
      <div class="field">{{ tx('نوع التوقف', 'Type') }}
        <div class="flex flex-wrap gap-2"><button v-for="c in INTERNAL_STOP_CATEGORIES.filter((k) => k !== 'mechanical_electrical')" :key="c" type="button" class="chip" :class="{ 'is-on': form.category === c }" :aria-pressed="form.category === c" :data-testid="`internal-type-${c}`" @click="form.category = c">{{ shortLabel(c) }}</button></div>
      </div>
      <div class="field">{{ tx('وقفت قد إيه؟', 'How long?') }}
        <div class="flex flex-wrap items-center gap-2">
          <button v-for="m in quickMinutes" :key="m" type="button" class="chip" :class="{ 'is-on': minutes === m }" @click="setMinutes(m)">{{ m >= 60 ? `${m / 60} ${tx('س', 'h')}` : `${m} ${tx('د', 'min')}` }}</button>
          <b v-if="minutes > 0" class="ms-auto text-sm text-brand-navy">{{ fmtDur(form.from, form.to) }}</b>
        </div>
        <div class="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <label class="field">{{ tx('من', 'From') }}<input v-model="form.from" type="datetime-local" class="form-control" required /></label>
          <label class="field">{{ tx('إلى', 'To') }}<input v-model="form.to" type="datetime-local" class="form-control" required /></label>
        </div>
      </div>
      <label class="field">{{ tx('إيه اللي حصل؟ (اختياري)', 'What happened? (optional)') }}<input v-model="form.reason" class="form-control" maxlength="500" :placeholder="tx('قطع سلك، تغيير مقاس، ضبط حلزونة…', 'Wire break, size change, helix adjustment…')" /></label>
      <div v-if="config.stopReasons.length" class="flex flex-wrap gap-2"><button v-for="r in config.stopReasons" :key="r" type="button" class="chip" :class="{ 'is-on': form.reason === r }" @click="form.reason = form.reason === r ? '' : r">{{ r }}</button></div>
      <button class="btn-blue justify-center !py-3 !text-sm" :disabled="saving" data-testid="internal-save">{{ saving ? tx('جارٍ الحفظ…', 'Saving…') : tx('تسجيل التوقف', 'Log stop') }}</button>
    </form>

    <article class="surface-card overflow-hidden">
      <h2 class="px-4 py-3.5 font-extrabold text-brand-navy sm:px-5">{{ tx('آخر أسبوعين', 'Last two weeks') }}</h2>
      <p v-if="!stops.length" class="border-t border-slate-100 px-5 py-8 text-center text-sm text-slate-500">{{ tx('مفيش توقفات متسجلة.', 'No stops recorded.') }}</p>
      <ul v-else class="divide-y divide-slate-100 border-t border-slate-100">
        <li v-for="s in stops" :key="s.id">
          <RouterLink :to="`/machines/${encodeURIComponent(s.machine_id)}`" class="stop">
            <span class="min-w-0"><b class="text-sm text-brand-navy" dir="ltr">{{ machineName(s.machine_id) }}</b><span class="text-sm text-slate-700" dir="auto"> {{ s.reason }}</span><small class="block text-xs text-slate-500">{{ shortLabel(s.category) }} · {{ new Date(s.started_at).toLocaleString(locale.locale === 'ar' ? 'ar-EG-u-nu-latn' : 'en-GB', { dateStyle: 'medium', timeStyle: 'short' }) }}</small></span>
            <b class="shrink-0 text-sm text-brand-navy">{{ fmtDur(s.started_at, s.ended_at) }}</b>
          </RouterLink>
        </li>
      </ul>
    </article>
  </section>
</template>

<style scoped>
.field { display: grid; min-width: 0; gap: .4rem; font-size: .8rem; font-weight: 700; color: #475569; }
.stop { display: flex; align-items: center; justify-content: space-between; gap: .75rem; padding: .7rem 1.25rem; transition: background-color .15s ease; }
.stop:hover, .stop:focus-visible { background: #f5f8fd; }
</style>
