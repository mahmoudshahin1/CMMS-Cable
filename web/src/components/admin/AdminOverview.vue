<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { RouterLink } from 'vue-router'
import { ChevronLeft, ChevronRight, CircleAlert } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { fetchLoginLocks } from '../../api/adminUsers'
import { countOpenTickets } from '../../api/support'
import { ADMIN_GROUPS } from '../../lib/adminSections'
import { useLocaleStore } from '../../stores/locale'

// What still needs the admin, then every section with what it is for.
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const todo = ref<{ to: string; text: string }[]>([])

onMounted(async () => {
  const db = supabase!
  const [departments, engineers, trial, making, members, mail, plan, tickets, firstPassword, locks] = await Promise.all([
    db.from('factory_departments').select('code, name_ar, name_en'), db.from('department_engineers').select('department'),
    db.from('request_flows').select('name_ar, name_en').eq('status', 'trial'), db.from('workshops').select('id').eq('kind', 'making'), db.from('workshop_members').select('workshop_id'),
    db.rpc('rpc_admin_mail_server'), db.from('app_settings').select('value').eq('key', 'daily_report').maybeSingle(), countOpenTickets().catch(() => 0),
    db.from('user_profiles').select('id', { count: 'exact', head: true }).eq('is_active', true).eq('must_change_password', true),
    fetchLoginLocks().catch(() => ({})),
  ])
  const list: typeof todo.value = []
  const covered = new Set((engineers.data ?? []).map((e) => e.department))
  const without = (departments.data ?? []).filter((d) => !covered.has(d.code)).length
  if (tickets) list.push({ to: '/admin/inbox', text: tx(`${tickets} رسالة مستنية رد`, `${tickets} messages waiting for an answer`) })
  const blocked = Object.keys(locks).length
  if (blocked) list.unshift({ to: '/admin/users', text: tx(`${blocked} حساب مقفول بعد محاولات دخول غلط`, `${blocked} accounts locked after wrong passwords`) })
  if (firstPassword.count) list.push({ to: '/admin/users', text: tx(`${firstPassword.count} حساب لسه على كلمة السر الأولى`, `${firstPassword.count} accounts still use their first password`) })
  if (without) list.push({ to: '/admin/teams', text: tx(`${without} قسم من غير مهندس متحدد`, `${without} departments have no engineer`) })
  if ((making.data ?? []).every((w) => !(members.data ?? []).some((m) => m.workshop_id === w.id))) list.push({ to: '/admin/teams', text: tx('ورشة التصنيع مفيهاش حد', 'The making workshop has nobody in it') })
  for (const f of trial.data ?? []) list.push({ to: '/admin/flows', text: tx(`"${f.name_ar}" ظاهر ليك بس. افتحه لما تجهز`, `"${f.name_en || f.name_ar}" is visible to you only`) })
  if (!mail.data?.host) list.push({ to: '/admin/mail', text: tx('الإيميل اليومي محتاج بيانات سيرفر الإيميل', 'The daily e-mail needs the mail server details') })
  else if (plan.data && !JSON.parse(plan.data.value).enabled) list.push({ to: '/admin/mail', text: tx('الإيميل اليومي مقفول', 'The daily e-mail is off') })
  todo.value = list
})
</script>

<template>
  <div class="space-y-6">
    <header class="page-head !mb-0"><div><h1>{{ tx('صفحة الأدمن', 'Admin') }}</h1><p class="sub">{{ tx('كل حاجة في السيستم بتتظبط من هنا.', 'Everything in the system is set up here.') }}</p></div></header>
    <section v-if="todo.length" class="surface-card overflow-hidden"><h2 class="px-4 py-3 text-sm font-extrabold text-brand-navy">{{ tx('محتاج منك', 'Needs you') }}</h2>
      <ul class="divide-y divide-slate-100 border-t border-slate-100"><li v-for="t in todo" :key="t.text"><RouterLink :to="t.to" class="flex items-center gap-3 px-4 py-2.5 text-sm font-semibold text-slate-800 hover:bg-slate-50"><CircleAlert :size="17" class="shrink-0 text-amber-600" /><span class="flex-1">{{ t.text }}</span><component :is="locale.locale === 'ar' ? ChevronLeft : ChevronRight" :size="16" class="text-slate-400" /></RouterLink></li></ul></section>
    <section v-for="g in ADMIN_GROUPS" :key="g.en"><h2 class="mb-2 font-extrabold text-brand-navy">{{ tx(g.ar, g.en) }}</h2>
      <div class="grid gap-3 sm:grid-cols-2 2xl:grid-cols-3"><RouterLink v-for="s in g.sections" :key="s.key" :to="`/admin/${s.key}`" class="surface-card flex items-start gap-3 p-4 hover:!border-brand" :data-testid="`admin-${s.key}`"><span class="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-brand-50 text-brand"><component :is="s.icon" :size="20" /></span><span class="min-w-0"><b class="block text-sm text-slate-900">{{ tx(s.ar, s.en) }}</b><small class="mt-0.5 block text-xs leading-5 text-slate-600">{{ tx(s.hintAr, s.hintEn) }}</small></span></RouterLink></div></section>
  </div>
</template>
