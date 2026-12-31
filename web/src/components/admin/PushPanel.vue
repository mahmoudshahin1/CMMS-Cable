<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { Send, Trash2 } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import { formatDateTime } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'
import Notices from './Notices.vue'

// Notifications on a phone that is closed, sent through Google's Firebase.
type State = { enabled: boolean; has_key: boolean; project_id: string; phones: number; waiting: number; last_at: string | null; last_error: string }
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const state = ref<State | null>(null)
const enabled = ref(false)
const account = ref('')
const canSave = computed(() => Boolean(state.value?.has_key || account.value.trim()))

async function load() {
  const { data, error: e } = await supabase!.rpc('rpc_admin_push')
  if (e) throw e
  state.value = data as State
  enabled.value = state.value.enabled
}
onMounted(() => run(load))

async function send(p: Record<string, unknown>) {
  const { error: e } = await supabase!.rpc('rpc_admin_save_push', { p: { ...p, api_key: import.meta.env.VITE_SUPABASE_ANON_KEY } })
  if (e) throw e
  account.value = ''
  await load()
}
const save = () => run(() => send({ enabled: enabled.value, ...(account.value.trim() ? { service_account: account.value.trim() } : {}) }), tx('اتحفظ', 'Saved'))
const forget = () => run(() => send({ enabled: false, service_account: '' }), tx('المفتاح اتمسح', 'The key was removed'))
async function pickFile(event: Event) {
  const input = event.target as HTMLInputElement
  const file = input.files?.[0]
  if (file) account.value = await file.text()
  input.value = ''
}
const test = () => run(async () => {
  const { error: e } = await supabase!.rpc('rpc_admin_test_push')
  if (e) throw e
  for (let i = 0; i < 10; i++) {
    await new Promise((r) => setTimeout(r, 1500))
    await load()
    if (state.value?.last_at) break
  }
  if (!state.value?.last_at) throw new Error(tx('السيرفر مردش. اتأكد إن دالة push متسطبة', 'The server did not answer. Check that the push function is installed'))
  if (state.value.last_error) throw new Error(state.value.last_error)
}, tx('المفتاح شغال', 'The key works'))
const STEPS: [string, string][] = [
  ['افتح console.firebase.google.com على مشروع التطبيق.', 'Open console.firebase.google.com on the app’s project.'],
  ['من Project settings ثم Service accounts دوس Generate new private key. هينزل ملف.', 'Under Project settings, Service accounts, press Generate new private key. A file is downloaded.'],
  ['اختار الملف هنا، وفعّل الإرسال، واحفظ. بعدين امسح الملف من جهازك.', 'Choose the file here, switch sending on and save. Then delete the file from your computer.'],
  ['اتأكد مع الـ IT إن سيرفر الصيانة يوصل لـ oauth2.googleapis.com و fcm.googleapis.com.', 'Ask IT to let the maintenance server reach oauth2.googleapis.com and fcm.googleapis.com.'],
]
</script>

<template>
  <div class="max-w-3xl space-y-5">
    <section class="surface-card p-5">
      <h2 class="font-extrabold text-brand-navy">{{ tx('إشعار الموبايل والتطبيق مقفول', 'Notifications when the app is closed') }}</h2>
      <p class="mt-2 text-sm leading-7 text-slate-700">{{ tx('الجرس جوه التطبيق شغال من غير أي إعداد. الخطوات دي عشان الإشعار يوصل للموبايل وهو مقفول. بيروح بس للي داخلين في الوردية الحالية.', 'The bell inside the app works with no setup. These steps make notifications arrive while the app is closed. Only those signed in for the current shift get them.') }}</p>
      <ol class="mt-3 list-decimal space-y-1.5 ps-5 text-sm leading-6 text-slate-700"><li v-for="[a, e] in STEPS" :key="e">{{ tx(a, e) }}</li></ol>
      <p v-if="state?.project_id" class="mt-3 text-xs font-bold text-slate-500">Project: <span dir="ltr">{{ state.project_id }}</span></p>
    </section>
    <form class="surface-card space-y-4 p-5" @submit.prevent="save">
      <label class="block text-sm font-bold text-slate-700">{{ tx('ملف المفتاح (Service account JSON)', 'Key file (service account JSON)') }}
        <input type="file" accept="application/json,.json" class="form-control mt-1" data-testid="push-file" @change="pickFile" />
      </label>
      <p v-if="account" class="text-xs font-bold text-emerald-700">{{ tx('الملف اتقرا. دوس حفظ.', 'File read. Press Save.') }}</p>
      <p v-else-if="state?.has_key" class="text-xs font-bold text-slate-500">{{ tx('في مفتاح محفوظ. اختار ملف جديد عشان تغيّره.', 'A key is saved. Choose a new file to change it.') }}</p>
      <label class="flex items-center gap-2 text-sm font-bold text-slate-700"><input v-model="enabled" type="checkbox" data-testid="push-enabled" />{{ tx('ابعت إشعارات للموبايلات', 'Send notifications to phones') }}</label>
      <div class="flex flex-wrap gap-2">
        <button class="btn-blue !px-6 !py-2.5" :disabled="busy || !canSave">{{ tx('حفظ', 'Save') }}</button>
        <button type="button" class="btn-outline" :disabled="busy || !state?.has_key" @click="test"><Send :size="15" />{{ tx('جرّب المفتاح', 'Test the key') }}</button>
        <button v-if="state?.has_key" type="button" class="btn-outline" :disabled="busy" @click="forget"><Trash2 :size="15" />{{ tx('امسح المفتاح', 'Remove the key') }}</button>
      </div>
    </form>
    <Notices :error="error" :notice="notice" />
    <section v-if="state" class="surface-card p-4 text-sm">
      <p>{{ tx('موبايلات داخلة في الوردية الحالية', 'Phones signed in this shift') }}: <b>{{ state.phones }}</b></p>
      <p class="mt-1">{{ tx('إشعارات مستنية الإرسال', 'Waiting to be sent') }}: <b>{{ state.waiting }}</b></p>
      <p v-if="state.last_at" class="mt-1">{{ tx('آخر إرسال', 'Last sent') }}: {{ formatDateTime(state.last_at, locale.locale) }}</p>
      <pre v-if="state.last_error" class="mt-2 max-h-40 overflow-auto whitespace-pre-wrap rounded-lg bg-slate-50 p-3 text-xs text-red-700" dir="ltr">{{ state.last_error }}</pre>
    </section>
  </div>
</template>
