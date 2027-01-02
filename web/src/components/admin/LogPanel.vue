<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import { formatDateTime } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'
import Notices from './Notices.vue'

// Everything an admin changed: who, when, what it was and what it became.
type Entry = { id: number; actor_id: string | null; action: string; target_user_id: string | null; details: Record<string, unknown>; created_at: string }
const locale = useLocaleStore()
const { error, busy, run, tx } = useSave()
const entries = ref<Entry[]>([])
const names = ref<Record<string, string>>({})
const more = ref(true)
const PAGE = 50
const WHAT: Record<string, [string, string]> = {
  'user.create': ['ضاف مستخدم', 'added a user'], 'user.update': ['عدّل مستخدم', 'edited a user'], 'user.activate': ['شغّل حساب', 'switched on a user'], 'user.deactivate': ['وقف حساب', 'switched off a user'], 'user.reset_password': ['غيّر كلمة سر', 'reset a password'],
  'user.login_locked': ['قفل بعد محاولات دخول غلط حساب', 'locked, after wrong passwords, the account of'], 'user.login_unlocked': ['فتح حساب', 'opened the account of'],
  grant_delegation: ['كلّف بقسم مؤقتاً', 'granted temporary cover'], revoke_delegation: ['لغى تكليف', 'revoked cover'], 'order.edit': ['صحّح بلاغ', 'corrected an order'], 'order.delete': ['مسح بلاغ', 'deleted an order'], 'request.delete': ['مسح طلب', 'deleted a request'],
  'flow.create': ['عمل فلو', 'made the flow'], 'flow.save': ['عدّل رسمة فلو', 'changed the drawing of'], 'flow.trial': ['بدأ تجربة فلو', 'started the trial of'], 'flow.trial_stop': ['وقّف تجربة فلو', 'ended the trial of'], 'flow.trial_setup': ['جهّز ماكينة التجربة في', 'set up the trial machine in'],
  'flow.confirm': ['اعتمد فلو', 'confirmed the flow'], 'flow.restore': ['رجع لنسخة قديمة من فلو', 'went back to an earlier version of'], 'flow.on': ['شغّل فلو', 'switched on the flow'], 'flow.off': ['وقّف فلو', 'switched off the flow'], 'flow.delete': ['مسح فلو', 'deleted the flow'], 'mail_server.update': ['عدّل سيرفر الإيميل', 'edited the mail server'],
}
const TABLES: Record<string, [string, string]> = {
  app_settings: ['إعداد', 'setting'], factory_roles: ['دور', 'role'], role_permissions: ['صلاحية', 'permission'], factory_departments: ['قسم', 'department'], factories: ['مصنع', 'factory'], machines: ['ماكينة', 'machine'], failure_codes: ['كود عطل', 'failure code'],
  order_approval_steps: ['خطوة موافقة', 'approval step'], machine_internal_stops: ['توقف داخلي', 'internal stop'], user_machine_assignments: ['ماكينات مشرف', 'supervisor machines'], workshops: ['ورشة', 'workshop'], workshop_departments: ['ورشة قسم', 'department workshop'], workshop_members: ['فني ورشة', 'workshop member'],
  department_engineers: ['مهندس قسم', 'department engineer'], request_flows: ['نوع طلب', 'kind of request'], request_flow_steps: ['خطوة طلب', 'request step'], request_units: ['قائمة طلب', 'request item'], employees: ['موظف', 'employee'], report_recipients: ['مستلم التقرير', 'report recipient'],
}
const VERB: Record<string, [string, string]> = { insert: ['ضاف', 'added'], update: ['عدّل', 'edited'], delete: ['مسح', 'deleted'] }
function title(e: Entry): string {
  const known = WHAT[e.action]
  if (known) return tx(...known)
  const [table = '', verb = ''] = e.action.split('.')
  return `${tx(...(VERB[verb] ?? [verb, verb]))} ${tx(...(TABLES[table] ?? [table, table]))}`
}
const text = (v: unknown) => (v == null ? '—' : typeof v === 'object' ? JSON.stringify(v, null, 1) : String(v))
async function load() {
  const last = entries.value.at(-1)?.id
  let q = supabase!.from('admin_audit_log').select('*').order('id', { ascending: false }).limit(PAGE)
  if (last) q = q.lt('id', last)
  const { data, error: e } = await q
  if (e) throw e
  const list = data as Entry[]
  more.value = list.length === PAGE
  const ids = [...new Set(list.flatMap((x) => [x.actor_id, x.target_user_id]).filter((x): x is string => Boolean(x) && !names.value[x!]))]
  if (ids.length) { const { data: p } = await supabase!.from('user_profiles').select('id, full_name').in('id', ids); for (const x of p ?? []) names.value[x.id] = x.full_name }
  entries.value.push(...list)
}
onMounted(() => run(load))
</script>

<template>
  <div class="space-y-4">
    <Notices :error="error" />
    <ul class="surface-card divide-y divide-slate-100">
      <li v-if="!entries.length && !busy" class="p-8 text-center text-sm text-slate-500">{{ tx('مفيش تغييرات متسجلة.', 'No changes recorded.') }}</li>
      <li v-for="e in entries" :key="e.id" class="px-4 py-3">
        <details><summary class="cursor-pointer text-sm"><b class="text-slate-800">{{ e.actor_id ? names[e.actor_id] ?? '—' : tx('السيستم', 'The system') }}</b> {{ title(e) }} <b v-if="e.target_user_id" class="text-brand-navy">{{ names[e.target_user_id] ?? '' }}</b><b v-else class="text-brand-navy" dir="auto">{{ e.details.what ?? e.details.order ?? '' }}</b><small class="ms-2 text-xs text-slate-500">{{ formatDateTime(e.created_at, locale.locale) }}</small></summary>
          <p v-if="e.details.reason" class="mt-2 text-xs text-slate-600">{{ tx('السبب', 'Reason') }}: {{ e.details.reason }}</p>
          <div class="mt-2 grid gap-2 sm:grid-cols-2"><div v-for="[k, l] in [['before', tx('كان', 'Before')], ['after', tx('بقى', 'After')]]" :key="k" class="min-w-0 rounded-lg bg-slate-50 p-3"><b class="text-xs text-slate-500">{{ l }}</b><pre class="mt-1 max-h-60 overflow-auto whitespace-pre-wrap break-words text-[11px] leading-5 text-slate-700" dir="ltr">{{ text(e.details[k!]) }}</pre></div></div></details>
      </li>
    </ul>
    <button v-if="more && entries.length" type="button" class="btn-outline" :disabled="busy" @click="run(load)">{{ tx('الأقدم', 'Older') }}</button>
  </div>
</template>
