<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { ExternalLink, Send } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import { formatDateTime } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'
import Notices from './Notices.vue'
import WhatsAppOrders from './WhatsAppOrders.vue'

// WhatsApp messages sent by the system itself, through Meta's official service.
type State = { phone_id: string; template: string; language: string; to_number: string; has_token: boolean; last_at: string | null; last_status: number | null; last_error: string | null }
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const form = reactive({ phone_id: '', template: 'cmms_new_message', language: 'ar', to_number: '' })
const state = ref<State | null>(null)
const token = ref('')
const ready = computed(() => Boolean(state.value?.has_token && state.value.phone_id && state.value.to_number))

async function load() {
  const { data, error: e } = await supabase!.rpc('rpc_admin_whatsapp')
  if (e) throw e
  state.value = data as State
  Object.assign(form, { phone_id: state.value.phone_id, template: state.value.template, language: state.value.language, to_number: state.value.to_number })
}
onMounted(() => run(load))
const save = () => run(async () => {
  const { error: e } = await supabase!.rpc('rpc_admin_save_whatsapp', { p: { ...form, ...(token.value ? { token: token.value } : {}) } })
  if (e) throw e
  token.value = ''
  await load()
}, tx('اتحفظ', 'Saved'))
const test = () => run(async () => {
  const { error: e } = await supabase!.rpc('rpc_admin_test_whatsapp')
  if (e) throw e
  // Meta answers within a few seconds; the database keeps the answer.
  for (let i = 0; i < 10; i++) { await new Promise((r) => setTimeout(r, 1500)); await load(); if (state.value?.last_status || state.value?.last_error) break }
}, tx('اتبعتت التجربة، شوف النتيجة تحت', 'Test sent, see the answer below'))
const STEPS: [string, string][] = [
  ['اعمل حساب Meta Business للشركة، وضيف منه WhatsApp.', 'Create a Meta Business account for the company and add WhatsApp to it.'],
  ['سجّل رقم موبايل مش مستخدم على واتساب العادي. ده الرقم اللي الرسايل هتطلع منه.', 'Register a phone number that is not used on normal WhatsApp. Messages come from it.'],
  ['اعمل قالب رسالة نوعه Utility باسم cmms_new_message ولغته عربي، ونصه: "رسالة جديدة على سيستم الصيانة من {{1}}: {{2}}". واستنى الموافقة عليه.', 'Create a Utility template named cmms_new_message in Arabic: "رسالة جديدة على سيستم الصيانة من {{1}}: {{2}}" and wait for approval.'],
  ['هات الـ Phone number ID والـ Access token (من System user) واكتبهم هنا بنفسك.', 'Copy the Phone number ID and the access token (of a system user) and type them here yourself.'],
  ['اتأكد مع الـ IT إن سيرفر الصيانة مسموحله يوصل لـ graph.facebook.com.', 'Ask IT to let the maintenance server reach graph.facebook.com.'],
]
</script>

<template>
  <div class="max-w-3xl space-y-5">
    <section class="surface-card p-5"><h2 class="font-extrabold text-brand-navy">{{ tx('في طريقتين', 'Two ways') }}</h2>
      <p class="mt-2 text-sm leading-7 text-slate-700"><b>{{ tx('1) زرار واتساب (مجاني وجاهز):', '1) A WhatsApp button (free, ready):') }}</b> {{ tx('اكتب رقمك في "إعدادات عامة"، يظهر زرار في شاشة الدخول يفتح محادثة معاك والرسالة مكتوبة.', 'Type your number under General settings; the sign-in page gets a button that opens a chat with the message written.') }}<br /><b>{{ tx('2) رسالة تتبعت لوحدها من السيستم:', '2) A message the system sends itself:') }}</b> {{ tx('دي من خدمة Meta الرسمية، ومحتاجة الخطوات اللي تحت. Meta بتاخد مبلغ صغير على كل رسالة.', 'Through Meta’s official service, with the steps below. Meta charges a little for each message.') }}</p>
      <ol class="mt-3 list-decimal space-y-1.5 ps-5 text-sm leading-6 text-slate-700"><li v-for="[a, e] in STEPS" :key="e">{{ tx(a, e) }}</li></ol>
      <a href="https://developers.facebook.com/docs/whatsapp/cloud-api/get-started" target="_blank" rel="noopener" class="mt-3 inline-flex items-center gap-1.5 text-xs font-bold text-brand hover:underline"><ExternalLink :size="14" />{{ tx('شرح Meta الرسمي', 'Meta’s own guide') }}</a></section>
    <form class="surface-card grid gap-4 p-5 sm:grid-cols-2" @submit.prevent="save">
      <label class="text-sm font-bold text-slate-700">Phone number ID<input v-model="form.phone_id" inputmode="numeric" maxlength="30" class="form-control mt-1" dir="ltr" /></label>
      <label class="text-sm font-bold text-slate-700">Access token<input v-model="token" type="password" autocomplete="off" maxlength="600" class="form-control mt-1" dir="ltr" :placeholder="state?.has_token ? tx('محفوظ. اكتب واحد جديد عشان تغيّره', 'Saved. Type a new one to change it') : ''" /></label>
      <label class="text-sm font-bold text-slate-700">{{ tx('الرسايل توصل على رقم', 'Send to number') }}<input v-model="form.to_number" type="tel" maxlength="20" placeholder="01xxxxxxxxx" class="form-control mt-1" dir="ltr" /></label>
      <div class="grid grid-cols-[1fr_6rem] gap-3"><label class="text-sm font-bold text-slate-700">{{ tx('اسم القالب', 'Template') }}<input v-model="form.template" required maxlength="100" class="form-control mt-1" dir="ltr" /></label><label class="text-sm font-bold text-slate-700">{{ tx('اللغة', 'Language') }}<input v-model="form.language" required maxlength="5" class="form-control mt-1" dir="ltr" /></label></div>
      <div class="flex flex-wrap gap-2 sm:col-span-2"><button class="btn-blue !px-6 !py-2.5" :disabled="busy">{{ tx('حفظ', 'Save') }}</button><button type="button" class="btn-outline" :disabled="busy || !ready" @click="test"><Send :size="15" />{{ tx('ابعت تجربة', 'Send a test') }}</button></div>
    </form>
    <Notices :error="error" :notice="notice" />
    <section v-if="state?.last_at" class="surface-card p-4 text-sm"><b>{{ tx('آخر رسالة', 'Last message') }}</b> {{ formatDateTime(state.last_at, locale.locale) }}: <span class="font-bold" :class="state.last_error ? 'text-red-700' : state.last_status ? 'text-emerald-700' : 'text-slate-500'">{{ state.last_error ? tx('Meta رفضتها', 'Meta refused it') : state.last_status ? tx('Meta استلمتها', 'Accepted by Meta') : tx('مستنية الرد', 'waiting for the answer') }}</span><pre v-if="state.last_error" class="mt-2 max-h-40 overflow-auto whitespace-pre-wrap rounded-lg bg-slate-50 p-3 text-xs" dir="ltr">{{ state.last_error }}</pre></section>
    <WhatsAppOrders />
  </div>
</template>
