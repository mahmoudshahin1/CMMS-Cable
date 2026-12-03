<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { CheckCircle2, Inbox, RefreshCw, Search, X } from 'lucide-vue-next'
import { supabase } from '../api/supabase'
import {
  listInbox,
  updateTicket,
  type InboxTicket,
  type TicketStatus,
} from '../api/support'
import { createLiveRefresh } from '../lib/liveRefresh'
import { departmentLabel, formatDateTime, relativeTime } from '../lib/workOrders'
import { useLocaleStore } from '../stores/locale'

const locale = useLocaleStore()
const t = locale.t

const allTickets = ref<InboxTicket[]>([])
const loading = ref(true)
const statusFilter = ref<string>('all')
const kindFilter = ref<string>('all')
const search = ref('')

const selected = ref<InboxTicket | null>(null)
const draftStatus = ref<TicketStatus>('open')
const draftReply = ref('')
const saving = ref(false)
const flash = ref('')
const error = ref('')

const counts = computed(() => ({
  all: allTickets.value.length,
  open: allTickets.value.filter((i) => i.status === 'open').length,
  in_review: allTickets.value.filter((i) => i.status === 'in_review').length,
  resolved: allTickets.value.filter((i) => i.status === 'resolved').length,
}))

const filtered = computed(() => {
  const q = search.value.trim().toLowerCase()
  return allTickets.value.filter((item) => {
    if (statusFilter.value !== 'all' && item.status !== statusFilter.value) return false
    if (kindFilter.value !== 'all' && item.kind !== kindFilter.value) return false
    if (!q) return true
    return (
      item.subject.toLowerCase().includes(q) ||
      item.body.toLowerCase().includes(q) ||
      (item.full_name ?? '').toLowerCase().includes(q)
    )
  })
})

function statusBadgeClass(status: TicketStatus) {
  switch (status) {
    case 'open':
      return 'bg-sky-100 text-sky-800'
    case 'in_review':
      return 'bg-amber-100 text-amber-800'
    case 'resolved':
      return 'bg-emerald-100 text-emerald-800'
    default:
      return 'bg-slate-200 text-slate-700'
  }
}

async function load() {
  loading.value = true
  try {
    allTickets.value = await listInbox()
    if (selected.value) {
      const updated = allTickets.value.find((i) => i.id === selected.value?.id) ?? null
      selected.value = updated
    }
  } finally {
    loading.value = false
  }
}

function openTicket(ticket: InboxTicket) {
  selected.value = ticket
  draftStatus.value = ticket.status
  draftReply.value = ticket.admin_reply ?? ''
  error.value = ''
}

async function save() {
  if (!selected.value) return
  saving.value = true
  error.value = ''
  flash.value = ''
  try {
    await updateTicket(selected.value.id, draftStatus.value, draftReply.value)
    flash.value = t('inbox.saved')
    await load()
  } catch {
    error.value = t('inbox.saveError')
  } finally {
    saving.value = false
  }
}

const live = createLiveRefresh(load)
let channel: ReturnType<NonNullable<typeof supabase>['channel']> | null = null

onMounted(() => {
  void load()
  if (supabase) {
    channel = supabase
      .channel('web-admin-inbox')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'support_tickets' }, () => live.request())
      .subscribe()
  }
})

onUnmounted(() => {
  live.dispose()
  if (supabase && channel) void supabase.removeChannel(channel)
})
</script>

<template>
  <div class="space-y-6">
    <section class="relative overflow-hidden rounded-[26px] bg-brand-navy p-6 text-white shadow-brand md:p-8">
      <div class="pointer-events-none absolute -end-20 -top-20 h-64 w-64 rounded-full bg-accent/25 blur-3xl"></div>
      <div class="relative flex flex-wrap items-center justify-between gap-4">
        <div>
          <p class="text-xs font-bold uppercase tracking-[0.2em] text-accent-light">{{ t('inbox.eyebrow') }}</p>
          <h1 class="mt-2 flex items-center gap-3 text-2xl font-extrabold md:text-3xl">
            <Inbox :size="26" class="text-accent-light" />
            {{ t('inbox.title') }}
          </h1>
          <p class="mt-2 max-w-2xl text-sm text-white/70">{{ t('inbox.subtitle') }}</p>
        </div>
        <button
          type="button"
          class="inline-flex items-center gap-2 rounded-xl border border-white/20 bg-white/10 px-4 py-2.5 text-xs font-bold text-white transition hover:bg-white/20"
          @click="load"
        >
          <RefreshCw :size="15" :class="{ 'animate-spin': loading }" />
          {{ t('inbox.refresh') }}
        </button>
      </div>
    </section>

    <div v-if="flash" class="flex items-center gap-2 rounded-2xl border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm font-semibold text-emerald-800">
      <CheckCircle2 :size="18" />
      <span>{{ flash }}</span>
    </div>

    <!-- Filter tiles -->
    <div class="grid grid-cols-2 gap-3 sm:grid-cols-4">
      <button
        v-for="tile in [
          { key: 'all', label: t('inbox.filterAll'), count: counts.all },
          { key: 'open', label: t('inbox.filterOpen'), count: counts.open },
          { key: 'in_review', label: t('inbox.filterInReview'), count: counts.in_review },
          { key: 'resolved', label: t('inbox.filterResolved'), count: counts.resolved },
        ]"
        :key="tile.key"
        type="button"
        class="rounded-2xl border p-4 text-start transition"
        :class="statusFilter === tile.key ? 'border-brand bg-brand/5 shadow-sm' : 'border-slate-200 bg-white hover:border-slate-300'"
        @click="statusFilter = tile.key"
      >
        <p class="text-xs font-bold text-slate-500">{{ tile.label }}</p>
        <p class="mt-1 text-2xl font-extrabold text-slate-900">{{ tile.count }}</p>
      </button>
    </div>

    <!-- Kind pills + Search -->
    <div class="flex flex-wrap items-center gap-3 rounded-2xl border border-slate-200/80 bg-white p-4 shadow-sm">
      <div class="flex gap-1.5">
        <button
          v-for="k in [
            { key: 'all', label: t('inbox.kindAll') },
            { key: 'message', label: t('inbox.kindMessages') },
            { key: 'complaint', label: t('inbox.kindComplaints') },
          ]"
          :key="k.key"
          type="button"
          class="rounded-xl px-3 py-1.5 text-xs font-bold transition"
          :class="kindFilter === k.key ? 'bg-brand-navy text-white' : 'bg-slate-100 text-slate-600 hover:bg-slate-200'"
          @click="kindFilter = k.key"
        >
          {{ k.label }}
        </button>
      </div>
      <div class="relative ms-auto w-full sm:w-72">
        <Search :size="15" class="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-slate-400" />
        <input
          v-model="search"
          type="search"
          :placeholder="t('inbox.searchPlaceholder')"
          class="form-control w-full ps-9"
        />
      </div>
    </div>

    <!-- List + Side Drawer -->
    <div class="grid gap-6 lg:grid-cols-12">
      <section class="rounded-2xl border border-slate-200/80 bg-white p-4 shadow-sm lg:col-span-7">
        <div v-if="loading" class="space-y-3 p-2">
          <div v-for="n in 4" :key="n" class="h-20 animate-pulse rounded-xl bg-slate-100"></div>
        </div>
        <p v-else-if="!filtered.length" class="py-12 text-center text-sm text-slate-500">
          {{ t('inbox.empty') }}
        </p>
        <div v-else class="divide-y divide-slate-100">
          <button
            v-for="item in filtered"
            :key="item.id"
            type="button"
            class="flex w-full flex-col gap-1.5 rounded-xl p-3.5 text-start transition hover:bg-slate-50"
            :class="selected?.id === item.id ? 'bg-brand/5 ring-1 ring-brand/30' : ''"
            @click="openTicket(item)"
          >
            <div class="flex flex-wrap items-center gap-2">
              <span
                class="rounded-full px-2 py-0.5 text-[11px] font-bold"
                :class="item.kind === 'complaint' ? 'bg-red-100 text-red-800' : 'bg-blue-100 text-blue-800'"
              >
                {{ item.kind === 'complaint' ? t('support.kindComplaint') : t('support.kindMessage') }}
              </span>
              <span class="rounded-full px-2 py-0.5 text-[11px] font-bold" :class="statusBadgeClass(item.status)">
                {{ t(`support.statuses.${item.status}`) }}
              </span>
              <span class="ms-auto text-xs text-slate-400">
                {{ relativeTime(item.created_at, locale.locale) }}
              </span>
            </div>
            <p class="text-sm font-extrabold text-slate-900">{{ item.subject }}</p>
            <p class="text-xs text-slate-500">
              {{ item.full_name || '—' }} · {{ item.role || '—' }} ·
              {{ item.department ? departmentLabel(item.department, locale.locale) : t('inbox.noDepartment') }}
            </p>
          </button>
        </div>
      </section>

      <aside class="rounded-2xl border border-slate-200/80 bg-white p-6 shadow-sm lg:col-span-5">
        <div v-if="!selected" class="py-16 text-center text-sm text-slate-400">
          {{ t('inbox.selectHint') }}
        </div>
        <div v-else class="space-y-4">
          <div class="flex items-start justify-between gap-2">
            <div>
              <p class="text-xs font-bold text-slate-400">{{ t('inbox.drawerTitle') }}</p>
              <h2 class="mt-1 text-lg font-extrabold text-slate-900">{{ selected.subject }}</h2>
            </div>
            <button
              type="button"
              class="rounded-lg p-1.5 text-slate-400 hover:bg-slate-100 hover:text-slate-700"
              :aria-label="t('inbox.close')"
              @click="selected = null"
            >
              <X :size="18" />
            </button>
          </div>

          <div class="rounded-xl bg-slate-50 p-3 text-xs text-slate-600">
            <p class="font-bold text-slate-800">
              {{ t('inbox.sender') }}: {{ selected.full_name || '—' }}
            </p>
            <p class="mt-0.5">
              {{ selected.role || '—' }} ·
              {{ selected.department ? departmentLabel(selected.department, locale.locale) : t('inbox.noDepartment') }}
              · {{ formatDateTime(selected.created_at, locale.locale) }}
            </p>
            <p v-if="selected.category" class="mt-1 font-semibold text-slate-700">
              {{ t('support.category') }}: {{ t(`support.categories.${selected.category}`) }}
            </p>
          </div>

          <div dir="auto" class="rounded-xl border border-slate-200 p-4 text-sm whitespace-pre-wrap text-slate-800">
            {{ selected.body }}
          </div>

          <label class="block text-xs font-bold text-slate-600">
            {{ t('inbox.status') }}
            <select v-model="draftStatus" class="form-control mt-1.5 w-full">
              <option value="open">{{ t('support.statuses.open') }}</option>
              <option value="in_review">{{ t('support.statuses.in_review') }}</option>
              <option value="resolved">{{ t('support.statuses.resolved') }}</option>
              <option value="closed">{{ t('support.statuses.closed') }}</option>
            </select>
          </label>

          <label class="block text-xs font-bold text-slate-600">
            {{ t('inbox.replyLabel') }}
            <textarea
              v-model="draftReply"
              rows="4"
              maxlength="4000"
              :placeholder="t('inbox.replyPlaceholder')"
              class="form-control mt-1.5 w-full"
            ></textarea>
          </label>

          <p v-if="error" class="rounded-xl bg-red-50 px-3 py-2 text-xs font-semibold text-red-700">{{ error }}</p>

          <button
            type="button"
            :disabled="saving"
            class="w-full rounded-xl bg-brand px-4 py-3 text-sm font-bold text-white shadow-sm transition hover:bg-brand-dark disabled:opacity-60"
            @click="save"
          >
            {{ saving ? t('inbox.saving') : t('inbox.save') }}
          </button>
        </div>
      </aside>
    </div>
  </div>
</template>
