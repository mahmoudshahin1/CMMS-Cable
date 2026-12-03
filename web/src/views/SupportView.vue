<script setup lang="ts">
import { onMounted, onUnmounted, ref } from 'vue'
import { AlertTriangle, CheckCircle2, Headphones, Mail, Send } from 'lucide-vue-next'
import { supabase } from '../api/supabase'
import {
  createTicket,
  listMyTickets,
  type ComplaintCategory,
  type SupportTicket,
  type TicketKind,
} from '../api/support'
import { createLiveRefresh } from '../lib/liveRefresh'
import { formatDateTime } from '../lib/workOrders'
import { useLocaleStore } from '../stores/locale'

const locale = useLocaleStore()
const t = locale.t

const kind = ref<TicketKind>('message')
const category = ref<ComplaintCategory | ''>('')
const subject = ref('')
const body = ref('')

const tickets = ref<SupportTicket[]>([])
const loading = ref(true)
const submitting = ref(false)
const flash = ref('')
const error = ref('')

const categories: ComplaintCategory[] = [
  'app',
  'equipment',
  'safety',
  'work_environment',
  'colleague',
  'other',
]

function statusBadgeClass(status: SupportTicket['status']) {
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
    tickets.value = await listMyTickets()
  } catch {
    error.value = t('support.errors.generic')
  } finally {
    loading.value = false
  }
}

async function submit() {
  error.value = ''
  flash.value = ''
  submitting.value = true
  try {
    await createTicket({
      kind: kind.value,
      category: kind.value === 'complaint' ? category.value : undefined,
      subject: subject.value,
      body: body.value,
    })
    subject.value = ''
    body.value = ''
    category.value = ''
    flash.value = t('support.submitted')
    await load()
  } catch (err) {
    const code = err instanceof Error ? err.message : ''
    if (code === 'category_required' || code === 'subject_invalid' || code === 'body_invalid') {
      error.value = t(`support.errors.${code}`)
    } else {
      error.value = t('support.errors.generic')
    }
  } finally {
    submitting.value = false
  }
}

const live = createLiveRefresh(load)
let channel: ReturnType<NonNullable<typeof supabase>['channel']> | null = null

onMounted(() => {
  void load()
  if (supabase) {
    channel = supabase
      .channel('web-my-support')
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
          <p class="text-xs font-bold uppercase tracking-[0.2em] text-accent-light">{{ t('support.eyebrow') }}</p>
          <h1 class="mt-2 flex items-center gap-3 text-2xl font-extrabold md:text-3xl">
            <Headphones :size="26" class="text-accent-light" />
            {{ t('support.title') }}
          </h1>
          <p class="mt-2 max-w-2xl text-sm text-white/70">{{ t('support.subtitle') }}</p>
        </div>
      </div>
    </section>

    <div v-if="flash" class="flex items-center gap-2 rounded-2xl border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm font-semibold text-emerald-800">
      <CheckCircle2 :size="18" />
      <span>{{ flash }}</span>
    </div>

    <div class="grid gap-6 lg:grid-cols-12">
      <!-- New ticket form -->
      <section class="rounded-2xl border border-slate-200/80 bg-white p-6 shadow-sm lg:col-span-5">
        <h2 class="text-base font-extrabold text-slate-900">{{ t('support.newRequest') }}</h2>
        <form class="mt-5 space-y-4" @submit.prevent="submit">
          <div>
            <p class="mb-2 text-xs font-bold text-slate-600">{{ t('support.kind') }}</p>
            <div class="grid grid-cols-2 gap-2">
              <button
                type="button"
                class="flex items-center justify-center gap-2 rounded-xl border px-3 py-2.5 text-sm font-bold transition"
                :class="kind === 'message' ? 'border-brand bg-brand text-white' : 'border-slate-200 bg-slate-50 text-slate-700 hover:border-brand/40'"
                @click="kind = 'message'; category = ''"
              >
                <Mail :size="16" />
                {{ t('support.kindMessage') }}
              </button>
              <button
                type="button"
                class="flex items-center justify-center gap-2 rounded-xl border px-3 py-2.5 text-sm font-bold transition"
                :class="kind === 'complaint' ? 'border-accent bg-accent text-white' : 'border-slate-200 bg-slate-50 text-slate-700 hover:border-accent/40'"
                @click="kind = 'complaint'"
              >
                <AlertTriangle :size="16" />
                {{ t('support.kindComplaint') }}
              </button>
            </div>
          </div>

          <label v-if="kind === 'complaint'" class="block text-xs font-bold text-slate-600">
            {{ t('support.category') }}
            <select v-model="category" required class="form-control mt-1.5 w-full">
              <option value="">{{ t('support.categoryPlaceholder') }}</option>
              <option v-for="cat in categories" :key="cat" :value="cat">
                {{ t(`support.categories.${cat}`) }}
              </option>
            </select>
          </label>

          <label class="block text-xs font-bold text-slate-600">
            {{ t('support.subject') }}
            <input
              v-model="subject"
              type="text"
              required
              minlength="3"
              maxlength="120"
              :placeholder="t('support.subjectPlaceholder')"
              class="form-control mt-1.5 w-full"
            />
          </label>

          <label class="block text-xs font-bold text-slate-600">
            {{ t('support.body') }}
            <textarea
              v-model="body"
              rows="5"
              required
              maxlength="4000"
              :placeholder="t('support.bodyPlaceholder')"
              class="form-control mt-1.5 w-full"
            ></textarea>
          </label>

          <p v-if="error" class="rounded-xl bg-red-50 px-3 py-2 text-xs font-semibold text-red-700">{{ error }}</p>

          <button
            type="submit"
            :disabled="submitting"
            class="inline-flex w-full items-center justify-center gap-2 rounded-xl bg-brand px-4 py-3 text-sm font-bold text-white shadow-sm transition hover:bg-brand-dark disabled:opacity-60"
          >
            <Send :size="16" />
            {{ submitting ? t('support.submitting') : t('support.submit') }}
          </button>
        </form>
      </section>

      <!-- My tickets list -->
      <section class="rounded-2xl border border-slate-200/80 bg-white p-6 shadow-sm lg:col-span-7">
        <h2 class="text-base font-extrabold text-slate-900">{{ t('support.myRequests') }}</h2>

        <div v-if="loading" class="mt-6 space-y-3">
          <div v-for="n in 3" :key="n" class="h-24 animate-pulse rounded-xl bg-slate-100"></div>
        </div>

        <p v-else-if="!tickets.length" class="mt-8 text-center text-sm text-slate-500">
          {{ t('support.empty') }}
        </p>

        <div v-else class="mt-4 space-y-3">
          <article
            v-for="item in tickets"
            :key="item.id"
            class="rounded-xl border border-slate-200/80 p-4 transition hover:border-slate-300"
          >
            <div class="flex flex-wrap items-center gap-2">
              <span
                class="rounded-full px-2.5 py-0.5 text-[11px] font-bold"
                :class="item.kind === 'complaint' ? 'bg-red-100 text-red-800' : 'bg-blue-100 text-blue-800'"
              >
                {{ item.kind === 'complaint' ? t('support.kindComplaint') : t('support.kindMessage') }}
              </span>
              <span v-if="item.category" class="rounded-full bg-slate-100 px-2.5 py-0.5 text-[11px] font-semibold text-slate-600">
                {{ t(`support.categories.${item.category}`) }}
              </span>
              <span class="rounded-full px-2.5 py-0.5 text-[11px] font-bold" :class="statusBadgeClass(item.status)">
                {{ t(`support.statuses.${item.status}`) }}
              </span>
              <span class="ms-auto text-xs text-slate-400">
                {{ formatDateTime(item.created_at, locale.locale) }}
              </span>
            </div>
            <h3 class="mt-2.5 text-sm font-extrabold text-slate-900">{{ item.subject }}</h3>
            <p dir="auto" class="mt-1 whitespace-pre-wrap text-sm text-slate-600">{{ item.body }}</p>

            <div
              v-if="item.admin_reply"
              class="mt-3 rounded-xl border border-emerald-200 bg-emerald-50/70 p-3 text-sm"
            >
              <p class="text-xs font-extrabold text-emerald-800">{{ t('support.adminReply') }}</p>
              <p dir="auto" class="mt-1 whitespace-pre-wrap text-slate-800">{{ item.admin_reply }}</p>
            </div>
          </article>
        </div>
      </section>
    </div>
  </div>
</template>
