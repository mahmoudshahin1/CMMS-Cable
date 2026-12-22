<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'
import { addUnit, createRequest, fetchRequests, fetchUnits, setStatus, setUnitActive, type FacilityKind, type FacilityRequest, type FacilityStatus, type FacilityUnit } from '../lib/facility'

const auth = useAuthStore()
const locale = useLocaleStore()
const tx = (a: string, e: string) => (locale.locale === 'ar' ? a : e)

const units = ref<FacilityUnit[]>([])
const requests = ref<FacilityRequest[]>([])
const error = ref('')
const notice = ref('')
const busy = ref(false)
const kind = ref<FacilityKind>('forklift')
const form = ref({ unitId: '', location: '', description: '', urgent: false })
const unitForm = ref({ code: '', name: '', location: '' })

const MAINT = ['ADMIN', 'PLANT_MANAGER', 'MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER', 'MAINTENANCE_TECH', 'TECHNICIAN', 'SUPERVISOR']
const canHandle = computed(() => MAINT.includes(auth.role.toUpperCase()))
const kindUnits = computed(() => units.value.filter((u) => u.kind === kind.value && u.is_active))
const kindLabel = (k: string) => (k === 'forklift' ? tx('فورك ليفت', 'Forklift') : tx('تكييف', 'Air conditioning'))
const statusLabel = (s: string) => ({ open: tx('جديد', 'New'), in_progress: tx('جاري', 'In progress'), done: tx('تم', 'Done') }[s] ?? s)
const unitName = (id: string | null) => { const u = units.value.find((x) => x.id === id); return u ? `${u.code}${u.name ? ' — ' + u.name : ''}` : '' }
const tone = (s: string) => (s === 'done' ? 'bg-emerald-50 text-emerald-800' : s === 'in_progress' ? 'bg-amber-50 text-amber-800' : 'bg-red-50 text-red-700')

async function load() {
  try { [units.value, requests.value] = await Promise.all([fetchUnits(), fetchRequests()]) } catch (e) { error.value = e instanceof Error ? e.message : String(e) }
}
async function submit() {
  error.value = ''; notice.value = ''
  if (!form.value.description.trim() && !form.value.unitId) { error.value = tx('اختار الوحدة أو اكتب المشكلة', 'Choose a unit or describe the problem'); return }
  busy.value = true
  try {
    await createRequest({ kind: kind.value, unitId: form.value.unitId || null, location: form.value.location, description: form.value.description, urgent: form.value.urgent })
    form.value = { unitId: '', location: '', description: '', urgent: false }
    notice.value = tx('تم إرسال الطلب', 'Request sent'); await load()
  } catch (e) { error.value = e instanceof Error ? e.message : String(e) } finally { busy.value = false }
}
async function change(r: FacilityRequest, s: FacilityStatus) {
  try { await setStatus(r.id, s); await load() } catch (e) { error.value = e instanceof Error ? e.message : String(e) }
}
async function newUnit() {
  try { await addUnit({ kind: kind.value, ...unitForm.value, code: unitForm.value.code.trim() }); unitForm.value = { code: '', name: '', location: '' }; await load() } catch (e) { error.value = e instanceof Error ? e.message : String(e) }
}
onMounted(load)
</script>

<template>
  <section class="space-y-5">
    <header>
      <h1 class="text-2xl font-extrabold text-brand-navy">{{ tx('طلبات الفورك ليفت والتكييف', 'Forklift & AC requests') }}</h1>
      <p class="mt-1 text-sm text-slate-500">{{ tx('بلّغ عن عطل أو اطلب صيانة لفورك ليفت أو تكييف في المصنع.', 'Report a problem or ask for service on a forklift or an AC unit.') }}</p>
    </header>
    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm text-red-700" role="alert">{{ error }}</p>
    <p v-if="notice" class="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-800" role="status">{{ notice }}</p>

    <div class="flex gap-2">
      <button v-for="k in (['forklift', 'ac'] as FacilityKind[])" :key="k" type="button" class="rounded-full border px-4 py-2 text-sm font-bold"
        :class="kind === k ? 'border-brand bg-brand text-white' : 'border-slate-300 bg-white text-slate-700'" @click="kind = k">{{ kindLabel(k) }}</button>
    </div>

    <form class="surface-card grid gap-3 p-5 md:grid-cols-2" @submit.prevent="submit">
      <label class="text-sm font-medium">{{ kind === 'forklift' ? tx('الفورك ليفت', 'Forklift') : tx('وحدة التكييف', 'AC unit') }}
        <select v-model="form.unitId" class="form-control mt-1"><option value="">{{ tx('— غير محدد —', '— not listed —') }}</option><option v-for="u in kindUnits" :key="u.id" :value="u.id">{{ u.code }} {{ u.name ? '— ' + u.name : '' }} {{ u.location ? '(' + u.location + ')' : '' }}</option></select></label>
      <label class="text-sm font-medium">{{ tx('المكان (لو مش في القائمة)', 'Location (if not listed)') }}<input v-model="form.location" class="form-control mt-1" maxlength="200" /></label>
      <label class="text-sm font-medium md:col-span-2">{{ tx('المشكلة', 'Problem') }}<textarea v-model="form.description" class="form-control mt-1" rows="3" maxlength="1000"></textarea></label>
      <label class="flex items-center gap-2 text-sm"><input v-model="form.urgent" type="checkbox" /> {{ tx('مستعجل', 'Urgent') }}</label>
      <div class="text-end"><button class="btn-primary" :disabled="busy">{{ tx('إرسال الطلب', 'Send request') }}</button></div>
    </form>

    <div class="surface-card overflow-x-auto">
      <table class="w-full min-w-[720px] text-sm">
        <thead class="bg-slate-50 text-xs text-slate-500"><tr><th class="px-4 py-3 text-start">{{ tx('النوع', 'Type') }}</th><th class="px-3 py-3 text-start">{{ tx('الوحدة / المكان', 'Unit / place') }}</th><th class="px-3 py-3 text-start">{{ tx('المشكلة', 'Problem') }}</th><th class="px-3 py-3 text-start">{{ tx('التاريخ', 'Date') }}</th><th class="px-4 py-3 text-start">{{ tx('الحالة', 'Status') }}</th></tr></thead>
        <tbody class="divide-y divide-slate-100">
          <tr v-if="!requests.length"><td colspan="5" class="px-4 py-8 text-center text-slate-400">{{ tx('مفيش طلبات.', 'No requests.') }}</td></tr>
          <tr v-for="r in requests" :key="r.id">
            <td class="px-4 py-2.5 font-bold">{{ kindLabel(r.kind) }} <span v-if="r.urgent" class="ms-1 rounded-full bg-red-100 px-2 py-0.5 text-[10px] text-red-700">{{ tx('مستعجل', 'Urgent') }}</span></td>
            <td class="px-3 py-2.5">{{ unitName(r.unit_id) || r.location_text || '—' }}</td>
            <td class="px-3 py-2.5 text-slate-600">{{ r.description || '—' }}</td>
            <td class="px-3 py-2.5 text-xs">{{ new Date(r.created_at).toLocaleString(locale.locale) }}</td>
            <td class="px-4 py-2.5">
              <span class="rounded-full px-2.5 py-1 text-xs font-semibold" :class="tone(r.status)">{{ statusLabel(r.status) }}</span>
              <span v-if="canHandle" class="ms-2 inline-flex gap-1">
                <button v-if="r.status === 'open'" class="text-xs font-bold text-brand hover:underline" @click="change(r, 'in_progress')">{{ tx('ابدأ', 'Start') }}</button>
                <button v-if="r.status !== 'done'" class="text-xs font-bold text-emerald-700 hover:underline" @click="change(r, 'done')">{{ tx('تم', 'Done') }}</button>
                <button v-if="r.status === 'done'" class="text-xs font-bold text-slate-500 hover:underline" @click="change(r, 'open')">{{ tx('إعادة فتح', 'Reopen') }}</button>
              </span>
            </td>
          </tr>
        </tbody>
      </table>
    </div>

    <div v-if="auth.isAdmin" class="surface-card space-y-3 p-5">
      <h2 class="font-extrabold text-brand-navy">{{ tx('قائمة الوحدات', 'Units list') }} — {{ kindLabel(kind) }}</h2>
      <form class="grid gap-2 md:grid-cols-4" @submit.prevent="newUnit">
        <input v-model="unitForm.code" class="form-control" required :placeholder="tx('الكود (FL-03)', 'Code (FL-03)')" dir="ltr" />
        <input v-model="unitForm.name" class="form-control" :placeholder="tx('الاسم', 'Name')" />
        <input v-model="unitForm.location" class="form-control" :placeholder="tx('المكان', 'Location')" />
        <button class="btn-primary">{{ tx('إضافة', 'Add') }}</button>
      </form>
      <ul class="divide-y divide-slate-100 text-sm">
        <li v-for="u in units.filter((x) => x.kind === kind)" :key="u.id" class="flex items-center justify-between py-2">
          <span :class="u.is_active ? '' : 'text-slate-400 line-through'"><b>{{ u.code }}</b> {{ u.name }} <small class="text-slate-400">{{ u.location }}</small></span>
          <button class="text-xs font-bold text-brand hover:underline" @click="setUnitActive(u.id, !u.is_active).then(load)">{{ u.is_active ? tx('إيقاف', 'Disable') : tx('تفعيل', 'Enable') }}</button>
        </li>
      </ul>
    </div>
  </section>
</template>
