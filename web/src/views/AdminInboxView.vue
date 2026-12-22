<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { RouterLink } from 'vue-router'
import { Check, KeyRound, LockKeyholeOpen, MessageCircle, Phone, Send } from 'lucide-vue-next'
import { fetchLoginLocks, fetchRoles, unlockLogin, type FactoryRole } from '../api/adminUsers'
import { liveChannel, supabase } from '../api/supabase'
import { listInbox, updateTicket, type InboxTicket, type TicketStatus } from '../api/support'
import Notices from '../components/admin/Notices.vue'
import { useSave } from '../lib/adminUi'
import { createLiveRefresh } from '../lib/liveRefresh'
import { departmentLabel, relativeTime } from '../lib/workOrders'
import { useLocaleStore } from '../stores/locale'

// Everything people wrote to the admin: from inside the system, and from the
// sign-in page by somebody who could not get in. Press one to read and settle it.
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const all = ref<InboxTicket[]>([])
const locks = ref<Record<string, string>>({})
const roles = ref<FactoryRole[]>([])
const loading = ref(true)
const show = ref<'new' | 'all' | 'complaint'>('new')
const search = ref('')
const open = ref('')
const reply = ref('')

const isNew = (t: InboxTicket) => t.status === 'open' || t.status === 'in_review'
const counts = computed(() => ({ new: all.value.filter(isNew).length, all: all.value.length, complaint: all.value.filter((t) => t.kind === 'complaint').length }))
const list = computed(() => {
  const q = search.value.trim().toLowerCase()
  return all.value.filter((t) => (show.value === 'all' || (show.value === 'new' ? isNew(t) || t.id === open.value : t.kind === 'complaint'))
    && (!q || [t.subject, t.body, t.full_name, t.guest_login, t.guest_phone].some((x) => x?.toLowerCase().includes(q))))
})
const roleName = (code: string | null) => { const r = roles.value.find((x) => x.code === code?.toUpperCase()); return r ? (locale.locale === 'ar' ? r.name_ar : r.name_en) : '' }
const from = (t: InboxTicket) => [t.created_by ? roleName(t.role) : tx('من شاشة الدخول', 'from the sign-in page'), t.department && departmentLabel(t.department, locale.locale), t.guest_login].filter(Boolean).join(' · ')
const STATUS: Record<TicketStatus, [string, string, string]> = {
  open: ['جديدة', 'New', 'bg-sky-100 text-sky-800'], in_review: ['شغال عليها', 'In progress', 'bg-amber-100 text-amber-800'], resolved: ['خلصت', 'Done', 'bg-emerald-100 text-emerald-800'], closed: ['مقفولة', 'Closed', 'bg-slate-200 text-slate-700'],
}
// 010... as people write it is 2010... for WhatsApp.
const international = (phone: string) => phone.replace(/\D/g, '').replace(/^0(?=1\d{9}$)/, '20')

async function load() {
  const [tickets, locked] = await Promise.all([listInbox(), fetchLoginLocks().catch(() => ({}))])
  all.value = tickets
  locks.value = locked
}
const live = createLiveRefresh(() => load().catch(() => undefined))
let channel: ReturnType<NonNullable<typeof supabase>['channel']> | null = null
onMounted(async () => {
  await run(async () => { const [, r] = await Promise.all([load(), fetchRoles()]); roles.value = r })
  loading.value = false
  channel = liveChannel('web-admin-inbox').on('postgres_changes', { event: '*', schema: 'public', table: 'support_tickets' }, () => live.request()).subscribe()
})
onUnmounted(() => { live.dispose(); if (supabase && channel) void supabase.removeChannel(channel) })

function toggle(t: InboxTicket) { open.value = open.value === t.id ? '' : t.id; reply.value = t.admin_reply ?? '' }
const settle = (t: InboxTicket, status: TicketStatus, text: string) => run(async () => { await updateTicket(t.id, status, reply.value); await load() }, text)
const unlock = (t: InboxTicket) => run(async () => { await unlockLogin(t.account_id!); await updateTicket(t.id, 'resolved', reply.value); await load() }, tx(`حساب ${t.account_name} اتفتح`, `The account of ${t.account_name} is open`))
</script>

<template>
  <section class="space-y-4">
    <header class="page-head !mb-0"><div><h1>{{ tx('رسايل المستخدمين', 'User messages') }}</h1><p class="sub">{{ tx('اللي جوه السيستم، واللي مش قادر يدخل وبعت من شاشة الدخول.', 'From inside the system, and from people who could not sign in.') }}</p></div></header>
    <Notices :error="error" :notice="notice" />
    <div class="flex flex-wrap items-center gap-2">
      <button v-for="[k, a, e] in ([['new', 'محتاجة رد', 'To answer'], ['all', 'الكل', 'All'], ['complaint', 'الشكاوى', 'Complaints']] as const)" :key="k" type="button" class="chip" :class="{ 'is-on': show === k }" @click="show = k">{{ tx(a, e) }} <b>{{ counts[k] }}</b></button>
      <input v-model="search" type="search" class="form-control ms-auto !min-h-10 !w-full !py-2 sm:!w-72" :placeholder="tx('اسم، كود، أو كلمة من الرسالة', 'Name, code or a word')" :aria-label="tx('بحث', 'Search')" />
    </div>
    <div v-if="loading" class="space-y-3" role="status"><div v-for="i in 4" :key="i" class="skeleton h-16 rounded-xl"></div></div>
    <p v-else-if="!list.length" class="surface-card p-10 text-center text-sm text-slate-500">{{ show === 'new' ? tx('مفيش رسايل محتاجة رد.', 'Nothing to answer.') : tx('مفيش رسايل.', 'No messages.') }}</p>
    <ul v-else class="surface-card divide-y divide-slate-100"><li v-for="t in list" :key="t.id">
      <button type="button" class="flex w-full flex-wrap items-center gap-x-3 gap-y-1 p-4 text-start hover:bg-slate-50" :aria-expanded="open === t.id" @click="toggle(t)">
        <span class="rounded-full px-2.5 py-0.5 text-xs font-bold" :class="STATUS[t.status][2]">{{ tx(STATUS[t.status][0], STATUS[t.status][1]) }}</span><b class="text-sm text-slate-900">{{ t.subject }}</b><span v-if="t.kind === 'complaint'" class="rounded-full bg-red-50 px-2 py-0.5 text-xs font-bold text-red-700">{{ tx('شكوى', 'Complaint') }}</span><small class="ms-auto text-xs text-slate-500">{{ relativeTime(t.created_at, locale.locale) }}</small>
        <span class="w-full text-xs text-slate-600"><b class="text-slate-800">{{ t.full_name || '—' }}</b> · {{ from(t) }}</span><span v-if="open !== t.id" class="line-clamp-1 w-full text-xs text-slate-500">{{ t.body }}</span>
      </button>
      <div v-if="open === t.id" class="space-y-3 px-4 pb-4">
        <p dir="auto" class="whitespace-pre-wrap rounded-xl bg-slate-50 p-4 text-sm leading-7 text-slate-800">{{ t.body }}</p>
        <div v-if="!t.created_by" class="flex flex-wrap items-center gap-2 text-sm">
          <span class="w-full text-xs font-semibold text-slate-600">{{ t.account_id ? tx(`الحساب ده بتاع ${t.account_name}. اتأكد إنه هو قبل ما تفتحه.`, `This account belongs to ${t.account_name}. Make sure it is really them.`) : tx('الكود ده مش لأي حساب.', 'The code matches no account.') }}</span>
          <a v-if="t.guest_phone" :href="`https://wa.me/${international(t.guest_phone)}`" target="_blank" rel="noopener" class="btn-outline"><MessageCircle :size="15" />{{ tx('رد واتساب', 'WhatsApp') }}</a><a v-if="t.guest_phone" :href="`tel:${t.guest_phone}`" class="btn-outline" dir="ltr"><Phone :size="15" />{{ t.guest_phone }}</a>
          <button v-if="t.account_id && locks[t.account_id]" type="button" class="btn-blue" :disabled="busy" @click="unlock(t)"><LockKeyholeOpen :size="15" />{{ tx('افتح الحساب', 'Open the account') }}</button>
          <RouterLink v-if="t.account_id" :to="{ path: '/admin/users', query: { q: t.guest_login ?? '' } }" class="btn-outline"><KeyRound :size="15" />{{ tx('كلمة سر جديدة', 'New password') }}</RouterLink>
          <button v-if="isNew(t)" type="button" class="btn-outline" :disabled="busy" @click="settle(t, 'resolved', tx('خلصت', 'Done'))"><Check :size="15" />{{ tx('خلصت', 'Done') }}</button>
        </div>
        <form v-else class="space-y-2" @submit.prevent="settle(t, 'resolved', tx('الرد اتبعت', 'Reply sent'))"><textarea v-model="reply" rows="3" maxlength="4000" required class="form-control" :placeholder="tx('اكتب الرد، هيظهرله في صفحة الدعم', 'The reply shows on their support page')" :aria-label="tx('الرد', 'Reply')"></textarea>
          <div class="flex flex-wrap gap-2"><button class="btn-blue" :disabled="busy"><Send :size="15" />{{ tx('رد واقفلها', 'Reply and finish') }}</button><button type="button" class="btn-outline" :disabled="busy" @click="settle(t, 'in_review', tx('اتحفظ', 'Saved'))">{{ tx('لسه شغال عليها', 'Still working on it') }}</button><button v-if="isNew(t)" type="button" class="btn-outline" :disabled="busy" @click="settle(t, 'closed', tx('اتقفلت', 'Closed'))">{{ tx('اقفل من غير رد', 'Close') }}</button></div></form>
      </div>
    </li></ul>
  </section>
</template>
