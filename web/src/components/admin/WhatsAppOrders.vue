<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { RefreshCw, Send } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import { formatDateTime } from '../../lib/workOrders'
import { kindLabel, type NotificationRow } from '../../lib/notifications'
import { parseNumbers } from '../../lib/phones'
import { useLocaleStore } from '../../stores/locale'
import Notices from './Notices.vue'

// Fault messages to the maintenance leads, through the account set up above.
type Line = { id: number; created_at: string; to_number: string; kind: string; machine: string; status: number | null; error: string }
type State = { ready: boolean; enabled: boolean; template: string; numbers: string[]; without_phone: string[]; log: Line[] }
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const state = ref<State | null>(null)
const enabled = ref(false)
const template = ref('cmms_new_breakdown')
const numbers = ref('')
const testNumber = ref('')

// After a test or a refresh only the log changes: what was typed and not saved stays.
async function load(fill = false) {
  const { data, error: e } = await supabase!.rpc('rpc_admin_whatsapp_orders')
  if (e) throw e
  // The first answer fills the form, even when the page's own first try failed.
  const first = !state.value
  state.value = data as State
  if (!fill && !first) return
  enabled.value = state.value.enabled
  template.value = state.value.template
  numbers.value = state.value.numbers.join('\n')
}
onMounted(() => run(() => load(true)))
const refresh = () => run(() => load())
const accepted = (line: Line) => line.status !== null && line.status >= 200 && line.status < 300
const save = () => run(async () => {
  const { error: e } = await supabase!.rpc('rpc_admin_save_whatsapp_orders', { p: { enabled: enabled.value, template: template.value.trim(), numbers: parseNumbers(numbers.value) } })
  if (e) throw e
  await load(true)
}, tx('اتحفظ', 'Saved'))
const test = () => run(async () => {
  const { error: e } = await supabase!.rpc('rpc_admin_test_whatsapp_order', { p_to: testNumber.value })
  if (e) throw e
  await new Promise((r) => setTimeout(r, 4000))
  await load()
}, tx('اتبعتت التجربة، شوف النتيجة في السجل', 'Test sent, see the log'))
const what = (kind: string) => (kind === 'test' ? tx('تجربة', 'Test') : kindLabel(kind as NotificationRow['kind'], locale.locale === 'ar'))
</script>

<template>
  <div class="space-y-5">
    <form class="surface-card space-y-4 p-5" data-testid="whatsapp-orders" @submit.prevent="save">
      <h2 class="font-extrabold text-brand-navy">{{ tx('رسايل الأعطال', 'Fault messages') }}</h2>
      <p class="text-sm leading-7 text-slate-700">{{ tx('البلاغ الجديد والمحوّل والعطل اللي رجع بيتبعتوا لنفس اللي بيوصلهم الجرس، لو ليهم رقم موبايل في حسابهم. محتاج قالب Utility معتمد من Meta باسم cmms_new_breakdown ونصه:', 'New, handed-over and returned faults go to the same people as the bell, if their account has a mobile number. It needs a Utility template approved by Meta, named cmms_new_breakdown:') }}</p>
      <p class="rounded-lg bg-slate-50 p-3 text-sm leading-7" dir="rtl">بلاغ عطل على ماكينة {{ '\{\{1\}\}' }} قسم {{ '\{\{2\}\}' }}، النوع {{ '\{\{3\}\}' }}، من {{ '\{\{4\}\}' }} الساعة {{ '\{\{5\}\}' }}. افتح سيستم الصيانة للتفاصيل.</p>
      <label class="flex items-center gap-2 text-sm font-bold text-slate-700"><input v-model="enabled" type="checkbox" data-testid="whatsapp-orders-enabled" />{{ tx('ابعت رسايل الأعطال على الواتساب', 'Send fault messages on WhatsApp') }}</label>
      <label class="block text-sm font-bold text-slate-700">{{ tx('اسم القالب', 'Template name') }}<input v-model="template" required maxlength="100" class="form-control mt-1" dir="ltr" /></label>
      <label class="block text-sm font-bold text-slate-700">{{ tx('أرقام زيادة يوصلها كل بلاغ (رقم في كل سطر)', 'Extra numbers that get every fault (one per line)') }}<textarea v-model="numbers" rows="3" class="form-control mt-1" dir="ltr" placeholder="01xxxxxxxxx" /></label>
      <button class="btn-blue !px-6 !py-2.5" :disabled="busy || !state">{{ tx('حفظ', 'Save') }}</button>
      <button v-if="!state && !busy" type="button" class="btn-outline ms-2" @click="refresh"><RefreshCw :size="14" />{{ tx('حمّل الإعدادات تاني', 'Load the settings again') }}</button>
      <div class="flex flex-wrap items-end gap-2 border-t border-slate-100 pt-4">
        <label class="text-sm font-bold text-slate-700">{{ tx('جرّب على رقم', 'Try on a number') }}<input v-model="testNumber" type="tel" maxlength="20" class="form-control mt-1" dir="ltr" placeholder="01xxxxxxxxx" /></label>
        <button type="button" class="btn-outline" :disabled="busy || !testNumber.trim()" @click="test"><Send :size="15" />{{ tx('ابعت تجربة', 'Send a test') }}</button>
      </div>
    </form>
    <p v-if="state && state.enabled && !state.ready" class="surface-card p-4 text-sm font-bold text-red-700" data-testid="whatsapp-not-ready">{{ tx('الإرسال مفعّل بس حساب Meta ناقص (Phone number ID أو Access token) فمفيش رسايل هتطلع.', 'Sending is on but the Meta account is not complete (phone number ID or access token), so nothing is sent.') }}</p>
    <Notices :error="error" :notice="notice" />
    <section v-if="state?.without_phone.length" class="surface-card p-4 text-sm">
      <b>{{ tx('مشرفين صيانة من غير رقم موبايل (ضيفه من صفحة المستخدمين)', 'Maintenance supervisors with no number (add it under Users)') }}</b>
      <p class="mt-1 leading-7 text-slate-600">{{ state.without_phone.join('، ') }}</p>
    </section>
    <section v-if="state" class="surface-card p-4 text-sm">
      <div class="flex items-center justify-between gap-2"><b>{{ tx('آخر الرسايل', 'Latest messages') }}</b><button type="button" class="btn-outline" :disabled="busy" @click="refresh"><RefreshCw :size="14" />{{ tx('تحديث', 'Refresh') }}</button></div>
      <p v-if="!state.log.length" class="mt-2 text-slate-500">{{ tx('لسه مفيش رسايل', 'No messages yet') }}</p>
      <ul class="mt-2 divide-y divide-slate-100">
        <li v-for="line in state.log" :key="line.id" class="py-2">
          <span class="font-bold" :class="line.status === null ? 'text-slate-500' : accepted(line) ? 'text-emerald-700' : 'text-red-700'">{{ line.status === null ? tx('مستنية', 'Waiting') : accepted(line) ? tx('Meta استلمتها', 'Accepted by Meta') : tx('فشلت', 'Failed') }}</span>
          · <bdi dir="ltr">{{ line.to_number }}</bdi> · {{ what(line.kind) }} · <bdi>{{ line.machine }}</bdi> · <span class="text-slate-500">{{ formatDateTime(line.created_at, locale.locale) }}</span>
          <p v-if="line.error" class="mt-1 break-words text-xs text-red-700" dir="ltr">{{ line.error }}</p>
        </li>
      </ul>
    </section>
  </div>
</template>
