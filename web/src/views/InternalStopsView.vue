<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { supabase } from '../api/supabase'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'
import { fetchInternalStops, INTERNAL_STOP_CATEGORIES, logInternalStop, type InternalStop, type InternalStopCategory } from '../lib/machineReports'

type M = { id: string; code: string; name: string; department: string }
const auth = useAuthStore()
const locale = useLocaleStore()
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
const machineName = (id: string) => machines.value.find((m) => m.id === id)?.code ?? id
const minutes = computed(() => Math.round((new Date(form.value.to).getTime() - new Date(form.value.from).getTime()) / 60000))
const fmtDur = (a: string, b: string) => { const m = Math.round((new Date(b).getTime() - new Date(a).getTime()) / 60000); return m >= 60 ? `${Math.floor(m / 60)}${tx('س', 'h')} ${m % 60}${tx('د', 'm')}` : `${m}${tx('د', 'm')}` }

async function load() {
  error.value = ''
  try {
    if (!supabase) throw new Error('Supabase is not configured')
    const { data, error: e } = await supabase.from('machines').select('id, code, name, department').order('code')
    if (e) throw new Error(e.message)
    const all = (data ?? []) as M[]
    const own = auth.allDepartments
    machines.value = auth.isAdmin || !own.length ? all : all.filter((m) => own.includes(m.department))
    if (!form.value.machineId && machines.value.length) form.value.machineId = machines.value[0].id
    stops.value = await fetchInternalStops(new Date(Date.now() - 14 * 86400_000).toISOString())
  } catch (e) { error.value = e instanceof Error ? e.message : String(e) }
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
  } catch (e) { error.value = e instanceof Error ? e.message : String(e) } finally { saving.value = false }
}
onMounted(load)
</script>

<template>
  <section class="space-y-5">
    <header>
      <h1 class="text-2xl font-extrabold text-brand-navy">{{ tx('التوقفات الداخلية', 'Internal stops') }}</h1>
      <p class="mt-1 text-sm text-slate-500">{{ tx('بتتسجل على الماكينة بس ومبتروحش للصيانة. المهندس بتاع القسم بيشوفها في التقرير.', 'Logged on the machine only — not sent to maintenance. The department engineer sees them in the report.') }}</p>
    </header>
    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <p v-if="notice" class="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-800" role="status">{{ notice }}</p>

    <form class="surface-card grid gap-3 p-5 md:grid-cols-2" @submit.prevent="save">
      <label class="text-sm font-medium">{{ tx('الماكينة', 'Machine') }}
        <select v-model="form.machineId" class="form-control mt-1" required><option v-for="m in machines" :key="m.id" :value="m.id">{{ m.code }} — {{ m.name }}</option></select></label>
      <label class="text-sm font-medium">{{ tx('نوع التوقف', 'Type') }}
        <select v-model="form.category" class="form-control mt-1"><option v-for="c in INTERNAL_STOP_CATEGORIES" :key="c" :value="c">{{ catLabel(c) }}</option></select></label>
      <label class="text-sm font-medium">{{ tx('من الساعة', 'From') }}<input v-model="form.from" type="datetime-local" class="form-control mt-1" required /></label>
      <label class="text-sm font-medium">{{ tx('إلى الساعة', 'To') }}<input v-model="form.to" type="datetime-local" class="form-control mt-1" required /></label>
      <label class="text-sm font-medium md:col-span-2">{{ tx('إيه اللي حصل؟ (اختياري)', 'What happened? (optional)') }}<input v-model="form.reason" class="form-control mt-1" maxlength="500" :placeholder="tx('قطع سلك، تغيير مقاس، ضبط حلزونة…', 'Wire break, size change, helix adjustment…')" /></label>
      <div class="flex items-center justify-between md:col-span-2"><span class="text-sm text-slate-500">{{ minutes > 0 ? `${minutes} ${tx('دقيقة', 'min')}` : '' }}</span><button class="btn-primary" :disabled="saving">{{ saving ? tx('جارٍ الحفظ…', 'Saving…') : tx('تسجيل التوقف', 'Log stop') }}</button></div>
    </form>

    <div class="surface-card overflow-x-auto">
      <table class="w-full min-w-[640px] text-sm">
        <thead class="bg-slate-50 text-xs text-slate-500"><tr><th class="px-4 py-3 text-start">{{ tx('الماكينة', 'Machine') }}</th><th class="px-3 py-3 text-start">{{ tx('من', 'From') }}</th><th class="px-3 py-3 text-start">{{ tx('المدة', 'Duration') }}</th><th class="px-3 py-3 text-start">{{ tx('النوع', 'Type') }}</th><th class="px-4 py-3 text-start">{{ tx('السبب', 'Reason') }}</th></tr></thead>
        <tbody class="divide-y divide-slate-100">
          <tr v-if="!stops.length"><td colspan="5" class="px-4 py-8 text-center text-slate-400">{{ tx('مفيش توقفات متسجلة آخر أسبوعين.', 'No stops in the last two weeks.') }}</td></tr>
          <tr v-for="s in stops" :key="s.id"><td class="px-4 py-2.5 font-bold">{{ machineName(s.machine_id) }}</td><td class="px-3 py-2.5 text-xs">{{ new Date(s.started_at).toLocaleString(locale.locale) }}</td><td class="px-3 py-2.5">{{ fmtDur(s.started_at, s.ended_at) }}</td><td class="px-3 py-2.5 text-xs">{{ catLabel(s.category) }}</td><td class="px-4 py-2.5 text-slate-600">{{ s.reason || '—' }}</td></tr>
        </tbody>
      </table>
    </div>
  </section>
</template>
