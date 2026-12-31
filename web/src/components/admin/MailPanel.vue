<script setup lang="ts">
import { computed, onMounted, onUnmounted, reactive, ref } from 'vue'
import { CircleAlert, CircleCheck, Clock, Eye, Plus, Send, Trash2 } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { fetchDepartments, type FactoryDepartment } from '../../api/adminUsers'
import { useSave } from '../../lib/adminUi'
import { reportHtml, reportSubject, type ReportData } from '../../lib/reportMail'
import { formatDateTime } from '../../lib/workOrders'
import { useAuthStore } from '../../stores/auth'
import { useLocaleStore } from '../../stores/locale'
import ChipPick from './ChipPick.vue'
import Notices from './Notices.vue'
import Toggle from './Toggle.vue'

// The morning e-mail: when it goes, who gets it and for which machines, the mail server, and what was sent.
type Person = { id: string; full_name: string; email: string | null; role: string }
type Recipient = { user_id: string; email: string; departments: string[]; machine_ids: string[]; is_active: boolean }
type Mail = { id: string; kind: string; to_email: string; status: string; error: string; updated_at: string; user_id: string | null }
const auth = useAuthStore()
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const plan = reactive({ enabled: false, time: '09:00', days: [] as number[], auto_engineers: false })
const noEmail = ref<string[]>([])
const server = reactive({ host: '', port: 587, security: 'starttls', username: '', from_email: '', from_name: '', ca_cert: '', has_password: false, scheduled: true })
const password = ref('')
const recipients = ref<Recipient[]>([])
const contacts = ref<Record<string, string>>({})
const people = ref<Person[]>([])
const departments = ref<FactoryDepartment[]>([])
const machines = ref<{ id: string; code: string }[]>([])
const mails = ref<Mail[]>([])
const preview = ref('')
const previewTitle = ref('')
const testTo = ref(auth.user?.email && !/\.(local|localtest)$/.test(auth.user.email) ? auth.user.email : '')
const testFor = ref('')
const DAYS = [[6, 'السبت', 'Sat'], [0, 'الأحد', 'Sun'], [1, 'الاتنين', 'Mon'], [2, 'التلات', 'Tue'], [3, 'الأربع', 'Wed'], [4, 'الخميس', 'Thu'], [5, 'الجمعة', 'Fri']] as const
const deptOptions = computed(() => departments.value.map((d) => ({ value: d.code, label: locale.locale === 'ar' ? d.name_ar : d.name_en })))
const person = (id: string | null) => people.value.find((p) => p.id === id)
const real = (email: string) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) && !/\.(local|localtest|test|invalid)$/i.test(email)
// The same order the server uses: the address written here, the account's e-mail, the sign-in one.
const fallbackOf = (id: string) => contacts.value[id] || person(id)?.email || ''
const addressOf = (r: Recipient) => r.email || fallbackOf(r.user_id)
const engineersFirst = computed(() => [...people.value].sort((a, b) => Number(/ENGINEER/.test(b.role)) - Number(/ENGINEER/.test(a.role))))

async function loadMails() {
  const { data } = await supabase!.from('report_mails').select('id, kind, to_email, status, error, updated_at, user_id').order('created_at', { ascending: false }).limit(20)
  mails.value = (data ?? []) as Mail[]
}
async function loadNoEmail() {
  const { data, error: e } = await supabase!.rpc('rpc_admin_engineers_without_email')
  if (e) throw e
  noEmail.value = (data ?? []) as string[]
}
async function loadContacts() {
  const { data, error: e } = await supabase!.from('user_contacts').select('user_id, contact_email').limit(1000)
  if (e) throw e
  contacts.value = Object.fromEntries((data ?? []).map((c) => [c.user_id, (c.contact_email ?? '').trim()]))
}
async function loadRecipients() {
  const { data, error: e } = await supabase!.from('report_recipients').select('user_id, email, departments, machine_ids, is_active').order('created_at')
  if (e) throw e
  recipients.value = data as Recipient[]
}
async function load() {
  const db = supabase!
  const [s, m, p, mc, d] = await Promise.all([
    db.from('app_settings').select('value').eq('key', 'daily_report').maybeSingle(), db.rpc('rpc_admin_mail_server'),
    db.from('user_profiles').select('id, full_name, email, role').eq('is_active', true).order('full_name').limit(1000), db.from('machines').select('id, code').order('code'), fetchDepartments(), loadRecipients(), loadMails(), loadNoEmail(), loadContacts(),
  ])
  for (const x of [s, m, p, mc]) if (x.error) throw x.error
  if (s.data) Object.assign(plan, JSON.parse(s.data.value))
  Object.assign(server, m.data)
  people.value = p.data as Person[]
  machines.value = mc.data ?? []
  departments.value = d
}
let timer: ReturnType<typeof setInterval> | undefined
onMounted(() => { void run(load); timer = setInterval(() => { if (mails.value.some((m) => ['waiting', 'sending'].includes(m.status))) void loadMails() }, 3000) })
onUnmounted(() => clearInterval(timer))

const flipDay = (d: number) => { plan.days = plan.days.includes(d) ? plan.days.filter((x) => x !== d) : [...plan.days, d] }
const savePlan = () => run(() => supabase!.from('app_settings').upsert({ key: 'daily_report', value: JSON.stringify({ enabled: plan.enabled, time: plan.time, days: plan.days, auto_engineers: plan.auto_engineers }) }), tx('اتحفظ ميعاد الإرسال', 'Schedule saved'))
const saveServer = () => run(async () => {
  const { error: e } = await supabase!.rpc('rpc_admin_save_mail_server', { p: {
    host: server.host, port: Number(server.port), security: server.security, username: server.username, from_email: server.from_email, from_name: server.from_name, ca_cert: server.ca_cert,
    site_url: `${window.location.origin}${import.meta.env.BASE_URL}reports/machines`, api_key: import.meta.env.VITE_SUPABASE_ANON_KEY, ...(password.value ? { password: password.value } : {}),
  } })
  if (e) throw e
  password.value = ''
  const { data } = await supabase!.rpc('rpc_admin_mail_server')
  Object.assign(server, data)
}, tx('اتحفظ سيرفر الإيميل', 'Mail server saved'))
function add(event: Event) {
  const el = event.target as HTMLSelectElement
  const id = el.value
  el.value = ''
  if (id) void run(async () => { const { error: e } = await supabase!.from('report_recipients').insert({ user_id: id }); if (e) throw e; await loadRecipients(); await loadNoEmail() }, tx('اتضاف', 'Added'))
}
const saveRecipient = (r: Recipient) => run(async () => {
  const { error: e } = await supabase!.from('report_recipients').update({ email: r.email.trim(), departments: r.departments, machine_ids: r.machine_ids, is_active: r.is_active }).eq('user_id', r.user_id)
  if (e) throw e
  await loadNoEmail()
}, tx('اتحفظ', 'Saved'))
const removeRecipient = (r: Recipient) => run(async () => { const { error: e } = await supabase!.from('report_recipients').delete().eq('user_id', r.user_id); if (e) throw e; await loadRecipients(); await loadNoEmail() }, plan.auto_engineers
  ? tx('اتشال من القائمة. لو مهندس وليه إيميل هيفضل يوصله؛ عشان توقفه ضيفه واقفل «بيوصله».', 'Removed from the list. An engineer with an e-mail still gets it; to stop that, add them and switch “Sends” off.')
  : tx('اتشال', 'Removed'))
// Only the switch is sent, so a half-typed address cannot stop it; a failed save puts it back.
const setActive = (r: Recipient, event: Event) => {
  const on = (event.target as HTMLInputElement).checked
  void run(async () => {
    const { error: e } = await supabase!.from('report_recipients').update({ is_active: on }).eq('user_id', r.user_id)
    r.is_active = e ? !on : on
    ;(event.target as HTMLInputElement).checked = r.is_active
    if (e) throw e
    await loadNoEmail()
  }, tx('اتحفظ', 'Saved'))
}
const show = (id: string) => run(async () => {
  const { data, error: e } = await supabase!.rpc('rpc_admin_report_preview', { p_user_id: id })
  if (e) throw e
  previewTitle.value = reportSubject(data as ReportData)
  preview.value = reportHtml(data as ReportData, `${window.location.origin}${import.meta.env.BASE_URL}reports/machines`)
})
const sendTest = () => run(async () => {
  const { error: e } = await supabase!.rpc('rpc_admin_send_report', { p_user_id: testFor.value || recipients.value[0]?.user_id || auth.user!.id, p_to: testTo.value.trim() })
  if (e) throw e
  await loadMails()
}, tx('بيتبعت، تابعه تحت في السجل', 'On its way; see the log below'))
</script>

<template>
  <div class="space-y-5">
    <Notices :error="error" :notice="notice" />
    <div class="grid items-start gap-5 xl:grid-cols-2">
      <form class="surface-card space-y-4 p-5" @submit.prevent="savePlan">
        <h2 class="font-extrabold text-brand-navy">{{ tx('ميعاد الإرسال', 'When it is sent') }}</h2>
        <Toggle v-model="plan.enabled" :label="tx('ابعت التقرير كل يوم', 'Send the report every day')" :hint="tx('تقرير امبارح بتاع ماكينات كل مهندس، والبلاغات المفتوحة دلوقتي', 'Yesterday’s report of each engineer’s machines, and what is open now')" class="!py-0" />
        <Toggle v-model="plan.auto_engineers" data-testid="auto-engineers" :label="tx('ابعت لكل المهندسين تلقائي', 'Send to every engineer by itself')" :hint="tx('كل مهندس نشط ليه إيميل في حسابه يوصله تقرير أقسامه. وهي مقفولة، التقرير بيروح بس للي في القائمة تحت.', 'Each active engineer with an e-mail on their account gets their departments. While off, only those on the list below get it.')" class="!py-0" />
        <label class="block text-sm font-bold text-slate-700">{{ tx('الساعة', 'Time') }}<input v-model="plan.time" type="time" required class="form-control mt-1 !w-40" dir="ltr" /></label>
        <div class="flex flex-wrap gap-1.5"><button v-for="[d, ar, en] in DAYS" :key="d" type="button" class="chip" :class="{ 'is-on': plan.days.includes(d) }" :aria-pressed="plan.days.includes(d)" @click="flipDay(d)">{{ tx(ar, en) }}</button></div>
        <p v-if="!server.scheduled" class="rounded-lg bg-amber-50 p-3 text-xs font-semibold leading-5 text-amber-900">{{ tx('الساعة الداخلية لقاعدة البيانات مش شغالة على السيرفر ده، فالإرسال التلقائي مش هيشتغل. كلم اللي ركّب السيرفر.', 'The database scheduler is not running on this server, so nothing is sent by itself.') }}</p>
        <button class="btn-blue" :disabled="busy">{{ tx('حفظ الميعاد', 'Save schedule') }}</button>
      </form>

      <form class="surface-card space-y-3 p-5" @submit.prevent="saveServer">
        <h2 class="font-extrabold text-brand-navy">{{ tx('سيرفر إيميل الشركة', 'Company mail server') }}</h2>
        <p class="text-xs leading-5 text-slate-500">{{ tx('البيانات دي من قسم الـ IT. كلمة السر بتتحفظ مشفّرة ومبتظهرش تاني لحد.', 'Get these from IT. The password is stored encrypted and never shown again.') }}</p>
        <div class="grid gap-3 sm:grid-cols-[1fr_6rem_9rem]">
          <label class="text-xs font-bold text-slate-600">{{ tx('العنوان', 'Server') }}<input v-model="server.host" required maxlength="200" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm" dir="ltr" placeholder="smtp.office365.com" /></label><label class="text-xs font-bold text-slate-600">{{ tx('البورت', 'Port') }}<input v-model="server.port" type="number" min="1" max="65535" required class="form-control mt-1 !min-h-10 !py-1.5 !text-sm" dir="ltr" /></label>
          <label class="text-xs font-bold text-slate-600">{{ tx('التشفير', 'Security') }}<select v-model="server.security" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm" dir="ltr"><option value="starttls">STARTTLS</option><option value="tls">TLS</option><option value="none">{{ tx('من غير', 'None') }}</option></select></label>
        </div>
        <div class="grid gap-3 sm:grid-cols-2">
          <label class="text-xs font-bold text-slate-600">{{ tx('اسم المستخدم', 'User name') }}<input v-model="server.username" maxlength="200" autocomplete="off" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm" dir="ltr" /></label><label class="text-xs font-bold text-slate-600">{{ tx('كلمة السر', 'Password') }}<input v-model="password" type="password" maxlength="200" autocomplete="new-password" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm" dir="ltr" :placeholder="server.has_password ? tx('محفوظة، اكتب عشان تغيرها', 'Stored; type to change') : ''" /></label>
          <label class="text-xs font-bold text-slate-600">{{ tx('بيتبعت من', 'Sent from') }}<input v-model="server.from_email" type="email" required maxlength="200" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm" dir="ltr" placeholder="cmms@energyacables.com" /></label><label class="text-xs font-bold text-slate-600">{{ tx('باسم', 'Sender name') }}<input v-model="server.from_name" maxlength="80" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm" /></label>
        </div>
        <details><summary class="cursor-pointer text-xs font-bold text-brand">{{ tx('السيرفر له شهادة خاصة بالشركة؟', 'Does the server use a company certificate?') }}</summary><textarea v-model="server.ca_cert" rows="4" maxlength="20000" class="form-control mt-2 !min-h-0 font-mono !text-xs" dir="ltr" placeholder="-----BEGIN CERTIFICATE-----" :aria-label="tx('الشهادة', 'Certificate')" /></details>
        <button class="btn-blue" :disabled="busy">{{ tx('حفظ السيرفر', 'Save server') }}</button>
      </form>
    </div>

    <section v-if="noEmail.length" class="surface-card p-4 text-sm" data-testid="engineers-without-email">
      <b>{{ tx('مهندسين ناقصهم إيميل (ضيفه من صفحة المستخدمين)', 'Engineers with no e-mail (add it under Users)') }} ({{ noEmail.length }})</b>
      <p class="mt-1 leading-7 text-slate-600">{{ noEmail.join('، ') }}</p>
    </section>

    <section class="surface-card p-5">
      <div class="flex flex-wrap items-center justify-between gap-3">
        <div><h2 class="font-extrabold text-brand-navy">{{ tx('مين بيوصله التقرير', 'Who gets it') }}</h2><p class="mt-1 text-xs text-slate-500">{{ tx('لو مخترتش أقسام أو ماكينات، بيوصله تقرير الأقسام والماكينات اللي ماسكها.', 'With nothing chosen, each gets the departments and machines they already look after.') }}</p></div>
        <select class="form-control !min-h-10 !w-auto max-w-full !py-1.5 !text-sm" :disabled="busy" :aria-label="tx('ضيف شخص', 'Add a person')" @change="add"><option value="">{{ tx('+ ضيف مهندس', '+ Add a person') }}</option><option v-for="p in engineersFirst.filter((x) => !recipients.some((r) => r.user_id === x.id))" :key="p.id" :value="p.id">{{ p.full_name }}</option></select>
      </div>
      <p v-if="plan.auto_engineers" class="mt-3 text-xs font-semibold leading-5 text-slate-600">{{ tx('الإرسال التلقائي شغال: كل مهندس ليه إيميل بيوصله حتى لو مش هنا. عشان توقف واحد ضيفه واقفل «بيوصله».', 'Sending to every engineer is on: each with an e-mail gets it even if not listed. To stop one, add them and switch “Sends” off.') }}</p>
      <p v-if="!recipients.length" class="mt-4 rounded-lg bg-slate-50 p-6 text-center text-sm text-slate-500"><Plus :size="16" class="inline" /> {{ plan.auto_engineers ? tx('القائمة فاضية. ضيف بس اللي عايز تغيّر له حاجة.', 'The list is empty. Add only those you want to change.') : tx('لسه محددتش حد. اختار المهندسين من القائمة فوق.', 'Nobody yet. Choose people from the list above.') }}</p>
      <ul class="mt-3 divide-y divide-slate-100">
        <li v-for="r in recipients" :key="r.user_id" class="space-y-3 py-4">
          <div class="flex flex-wrap items-center gap-3">
            <b class="min-w-40 text-sm text-slate-800">{{ person(r.user_id)?.full_name ?? '—' }}</b>
            <input v-model="r.email" type="email" maxlength="200" class="form-control !min-h-10 min-w-0 flex-1 !py-1.5 !text-sm" dir="ltr" :placeholder="fallbackOf(r.user_id)" :aria-label="tx('الإيميل', 'E-mail')" @change="saveRecipient(r)" />
            <label class="flex items-center gap-1.5 text-xs font-bold text-slate-700"><input type="checkbox" :checked="r.is_active" :disabled="busy" data-testid="recipient-active" @change="setActive(r, $event)" />{{ tx('بيوصله', 'Sends') }}</label>
            <button type="button" class="btn-outline" :disabled="busy" @click="show(r.user_id)"><Eye :size="15" />{{ tx('شوف التقرير', 'Preview') }}</button>
            <button type="button" class="grid h-9 w-9 place-items-center rounded-lg text-red-600 hover:bg-red-50" :aria-label="tx('شيل', 'Remove')" @click="removeRecipient(r)"><Trash2 :size="16" /></button>
          </div>
          <p v-if="!real(addressOf(r))" class="flex items-center gap-1.5 text-xs font-semibold text-amber-800"><CircleAlert :size="14" />{{ tx('إيميل الدخول ده مش إيميل حقيقي. اكتب إيميل الشركة بتاعه.', 'The sign-in address is not a real mailbox. Write their company e-mail.') }}</p>
          <details><summary class="cursor-pointer text-xs font-bold text-brand">{{ r.departments.length + r.machine_ids.length ? tx(`متحدد: ${r.departments.length} قسم و${r.machine_ids.length} ماكينة`, `Chosen: ${r.departments.length} departments, ${r.machine_ids.length} machines`) : tx('كل ماكيناته (اضغط عشان تحدد)', 'All their machines (press to choose)') }}</summary>
            <ChipPick v-model="r.departments" :options="deptOptions" class="mt-2" @update:model-value="saveRecipient(r)" /><ChipPick v-model="r.machine_ids" :options="machines.map((m) => ({ value: m.id, label: m.code }))" class="mt-2 max-h-44 overflow-auto" @update:model-value="saveRecipient(r)" /></details>
        </li>
      </ul>
    </section>

    <section class="surface-card p-5">
      <h2 class="font-extrabold text-brand-navy">{{ tx('جرّب دلوقتي', 'Try it now') }}</h2>
      <form class="mt-3 flex flex-wrap items-end gap-2" @submit.prevent="sendTest">
        <label class="text-xs font-bold text-slate-600">{{ tx('تقرير مين', 'Whose report') }}<select v-model="testFor" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm"><option value="">{{ tx('أول واحد في القائمة', 'First in the list') }}</option><option v-for="r in recipients" :key="r.user_id" :value="r.user_id">{{ person(r.user_id)?.full_name }}</option></select></label>
        <label class="min-w-56 flex-1 text-xs font-bold text-slate-600">{{ tx('ابعته لإيميل', 'Send to') }}<input v-model="testTo" type="email" required maxlength="200" class="form-control mt-1 !min-h-10 !py-1.5 !text-sm" dir="ltr" /></label>
        <button class="btn-blue !min-h-10" :disabled="busy || !server.host"><Send :size="15" />{{ tx('ابعت تجربة', 'Send a test') }}</button>
      </form>
      <h3 class="mt-5 text-sm font-extrabold text-brand-navy">{{ tx('آخر الرسايل', 'Latest messages') }}</h3>
      <p v-if="!mails.length" class="mt-2 text-sm text-slate-500">{{ tx('مفيش رسايل اتبعتت لسه.', 'Nothing sent yet.') }}</p>
      <ul class="mt-1 divide-y divide-slate-100 text-sm"><li v-for="m in mails" :key="m.id" class="flex flex-wrap items-center gap-x-3 gap-y-1 py-2"><CircleCheck v-if="m.status === 'sent'" :size="17" class="text-emerald-600" /><CircleAlert v-else-if="m.status === 'failed'" :size="17" class="text-red-600" /><Clock v-else :size="17" class="text-amber-600" /><span dir="ltr">{{ m.to_email }}</span><small class="text-slate-500">{{ m.status === 'sent' ? tx('وصلت للسيرفر', 'Accepted by the server') : m.status === 'failed' ? tx('مبعتتش', 'Not sent') : tx('بتتبعت', 'Sending') }} · {{ formatDateTime(m.updated_at, locale.locale) }}{{ m.kind === 'test' ? ` · ${tx('تجربة', 'test')}` : '' }}</small><small v-if="m.error" class="w-full text-red-700" dir="auto">{{ m.error }}</small></li></ul>
    </section>

    <div v-if="preview" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" @click.self="preview = ''">
      <section role="dialog" aria-modal="true" :aria-label="previewTitle" class="flex h-[90vh] w-full max-w-3xl flex-col overflow-hidden rounded-2xl bg-white"><div class="flex items-center justify-between gap-3 border-b border-slate-200 px-5 py-3"><b class="text-sm text-brand-navy">{{ previewTitle }}</b><button type="button" class="btn-outline" @click="preview = ''">{{ tx('إغلاق', 'Close') }}</button></div><iframe :srcdoc="preview" sandbox="" :title="previewTitle" class="w-full flex-1"></iframe></section>
    </div>
  </div>
</template>
