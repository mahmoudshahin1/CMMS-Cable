<script setup lang="ts">
import { onMounted, reactive } from 'vue'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import { IDLE_DEFAULT_MINUTES } from '../../lib/idle'
import { SHIFT_DEFAULTS, type FeatureState } from '../../stores/config'
import Notices from './Notices.vue'
import Toggle from './Toggle.vue'

const { busy, error, notice, run, tx } = useSave()
const form = reactive({ email: '', idle: String(IDLE_DEFAULT_MINUTES), shifts: { ...SHIFT_DEFAULTS }, internal: 'trial' as FeatureState, lock: { enabled: true, tries: 5, minutes: 15 } })
const SHIFTS = [['shift1', 'الوردية الأولى', 'First shift'], ['shift2', 'الوردية التانية', 'Second shift'], ['shift3', 'الوردية التالتة', 'Third shift']] as const

onMounted(() => run(async () => {
  const { data, error: e } = await supabase!.from('app_settings').select('key, value').in('key', ['admin_contact_email', 'idle_timeout_minutes', 'shifts', 'features', 'login_lock'])
  if (e) throw e
  const s = Object.fromEntries((data ?? []).map((r) => [r.key, r.value as string]))
  form.email = s.admin_contact_email ?? ''
  form.idle = s.idle_timeout_minutes ?? form.idle
  if (s.shifts) Object.assign(form.shifts, JSON.parse(s.shifts))
  if (s.login_lock) Object.assign(form.lock, JSON.parse(s.login_lock))
  if (s.features) form.internal = JSON.parse(s.features).internal_stops ?? 'trial'
}))
const save = () => run(() => supabase!.from('app_settings').upsert([
  { key: 'admin_contact_email', value: form.email.trim() }, { key: 'idle_timeout_minutes', value: String(form.idle).trim() },
  { key: 'shifts', value: JSON.stringify(form.shifts) }, { key: 'features', value: JSON.stringify({ internal_stops: form.internal }) }, { key: 'login_lock', value: JSON.stringify(form.lock) },
]), tx('اتحفظ', 'Saved'))
</script>

<template>
  <form class="max-w-3xl space-y-5" @submit.prevent="save">
    <section class="surface-card grid gap-4 p-5 sm:grid-cols-2">
      <label class="text-sm font-bold text-slate-700">{{ tx('إيميل الأدمن اللي الناس بتكلمه', 'Admin contact e-mail') }}<input v-model="form.email" type="email" required maxlength="200" class="form-control mt-1" dir="ltr" /></label>
      <label class="text-sm font-bold text-slate-700">{{ tx('خروج تلقائي بعد (دقيقة) من غير استخدام', 'Sign out after minutes without use') }}<input v-model="form.idle" type="number" min="0" max="1440" required class="form-control mt-1" dir="ltr" /><small class="mt-1 block font-normal text-slate-500">{{ tx('صفر = من غير خروج تلقائي', '0 = never') }}</small></label>
    </section>
    <section class="surface-card p-5 pt-2">
      <Toggle v-model="form.lock.enabled" :label="tx('قفل الحساب بعد محاولات دخول غلط', 'Lock an account after wrong passwords')" :hint="tx('بيحمي من اللي بيخمّن كلمات السر. الحساب بيفتح لوحده، أو تفتحه من صفحة المستخدمين.', 'Stops password guessing. It opens by itself, or you open it from the users page.')" />
      <div v-if="form.lock.enabled" class="mt-1 grid gap-4 sm:grid-cols-2">
        <label class="text-sm font-bold text-slate-700">{{ tx('عدد المحاولات الغلط', 'Wrong tries') }}<input v-model.number="form.lock.tries" type="number" min="3" max="20" step="1" required class="form-control mt-1" dir="ltr" /></label>
        <label class="text-sm font-bold text-slate-700">{{ tx('يفضل مقفول كام دقيقة', 'Minutes locked') }}<input v-model.number="form.lock.minutes" type="number" min="1" max="1440" step="1" required class="form-control mt-1" dir="ltr" /></label>
      </div>
    </section>
    <section class="surface-card p-5">
      <h2 class="font-extrabold text-brand-navy">{{ tx('بداية كل وردية', 'Shift start times') }}</h2>
      <p class="mt-1 text-xs text-slate-500">{{ tx('بتتسجل بيها وردية كل حركة على البلاغ.', 'Used to record the shift of every action on an order.') }}</p>
      <div class="mt-3 grid gap-4 sm:grid-cols-3"><label v-for="[k, ar, en] in SHIFTS" :key="k" class="text-sm font-bold text-slate-700">{{ tx(ar, en) }}<input v-model="form.shifts[k]" type="time" required class="form-control mt-1" dir="ltr" /></label></div>
    </section>
    <section class="surface-card p-5">
      <h2 class="font-extrabold text-brand-navy">{{ tx('التوقفات الداخلية', 'Internal stops') }}</h2>
      <div class="mt-3 flex flex-wrap gap-2">
        <button v-for="[v, ar, en] in ([['off', 'مقفولة', 'Off'], ['trial', 'تجريبي', 'Trial'], ['on', 'شغالة', 'On']] as const)" :key="v" type="button" class="chip" :class="{ 'is-on': form.internal === v }" :aria-pressed="form.internal === v" @click="form.internal = v">{{ tx(ar, en) }}</button>
      </div>
    </section>
    <Notices :error="error" :notice="notice" />
    <button class="btn-blue !px-6 !py-2.5" :disabled="busy">{{ busy ? tx('بيحفظ…', 'Saving…') : tx('حفظ', 'Save') }}</button>
  </form>
</template>
