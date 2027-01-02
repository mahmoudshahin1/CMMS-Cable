<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { RouterLink, useRoute } from 'vue-router'
import { supabase } from '../api/supabase'
import InternalStopForm from '../components/reports/InternalStopForm.vue'
import { friendlyError } from '../lib/adminUi'
import { fetchInternalStops, type InternalStop } from '../lib/machineReports'
import { minutesText, shiftAndDay } from '../lib/shifts'
import { kindLabel } from '../lib/stopReport'
import { useAuthStore } from '../stores/auth'
import { useConfigStore } from '../stores/config'
import { useLocaleStore } from '../stores/locale'

type M = { id: string; code: string; name: string; department: string }
const auth = useAuthStore()
const locale = useLocaleStore()
const config = useConfigStore()
const route = useRoute()
const tx = (a: string, e: string) => (locale.locale === 'ar' ? a : e)

const machines = ref<M[]>([])
const machineId = ref('')
const stops = ref<InternalStop[]>([])
const error = ref('')
const notice = ref('')
const machineName = computed(() => new Map(machines.value.map((m) => [m.id, m.code])))
const length = (s: InternalStop) => minutesText((Date.parse(s.ended_at) - Date.parse(s.started_at)) / 60_000, locale.locale)
const when = (s: InternalStop) => (s.shift && s.shift_day
  ? shiftAndDay(s.shift, s.shift_day, locale.locale)
  : new Date(s.started_at).toLocaleString(locale.locale === 'ar' ? 'ar-EG-u-nu-latn' : 'en-GB', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Africa/Cairo' }))

const loadStops = async () => { stops.value = await fetchInternalStops(new Date(Date.now() - 14 * 86400_000).toISOString()) }
async function load() {
  error.value = ''
  try {
    if (!supabase) throw new Error('Supabase is not configured')
    const { data, error: e } = await supabase.from('machines').select('id, code, name, department').order('code')
    if (e) throw e
    const all = (data ?? []) as M[]
    const own = auth.allDepartments
    machines.value = auth.isAdmin || !own.length ? all : all.filter((m) => own.includes(m.department))
    const asked = machines.value.find((m) => m.id === route.query.machine)
    machineId.value = asked?.id ?? (machines.value.length === 1 ? machines.value[0]!.id : '')
    await loadStops()
  } catch (e) { error.value = friendlyError(e, locale.locale === 'ar') }
}
async function saved(id: string) {
  notice.value = `${machineName.value.get(id) ?? id}: ${tx('التوقف اتسجل على الماكينة.', 'the stop is saved on the machine.')}`
  await loadStops().catch(() => undefined)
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

    <label class="surface-card grid gap-2 p-4 text-xs font-bold text-slate-600 sm:p-5">{{ tx('الماكينة', 'Machine') }}
      <select v-model="machineId" class="form-control" data-testid="internal-machine" @change="notice = ''"><option value="" disabled>{{ tx('اختار الماكينة', 'Choose a machine') }}</option><option v-for="m in machines" :key="m.id" :value="m.id">{{ m.code }} — {{ m.name }}</option></select>
    </label>
    <InternalStopForm :machine-id="machineId" @saved="saved" @busy="$event && (notice = '')" />
    <p v-if="notice" class="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-800" role="status">{{ notice }}</p>

    <article class="surface-card overflow-hidden">
      <h2 class="px-4 py-3.5 font-extrabold text-brand-navy sm:px-5">{{ tx('آخر أسبوعين', 'Last two weeks') }}</h2>
      <p v-if="!stops.length" class="border-t border-slate-100 px-5 py-8 text-center text-sm text-slate-500">{{ tx('مفيش توقفات متسجلة.', 'No stops recorded.') }}</p>
      <ul v-else class="divide-y divide-slate-100 border-t border-slate-100">
        <li v-for="s in stops" :key="s.id">
          <RouterLink :to="{ path: `/machines/${encodeURIComponent(s.machine_id)}`, query: { stops: 'internal' } }" class="stop">
            <span class="min-w-0"><b class="text-sm text-brand-navy" dir="ltr">{{ machineName.get(s.machine_id) ?? s.machine_id }}</b><span class="text-sm text-slate-700" dir="auto"> {{ s.reason }}</span><small class="block text-xs text-slate-500"><template v-if="s.category !== 'internal'">{{ kindLabel(s.category, locale.locale) }} · </template>{{ when(s) }}</small></span>
            <b class="shrink-0 text-sm text-brand-navy">{{ length(s) }}</b>
          </RouterLink>
        </li>
      </ul>
    </article>
  </section>
</template>

<style scoped>
.stop { display: flex; align-items: center; justify-content: space-between; gap: .75rem; padding: .7rem 1.25rem; transition: background-color .15s ease; }
.stop:hover, .stop:focus-visible { background: #f5f8fd; }
</style>
