<script setup lang="ts">
import { nextTick, onUnmounted, ref, watch } from 'vue'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { MessageSquare, Send } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { useLocaleStore } from '../../stores/locale'
import { formatCommentTime } from '../../lib/commentTime'
import { WEB_ROLE_LABELS, WEB_ROLE_LABELS_EN } from '../../lib/roles'

type CommentRow = {
  id: string
  work_order_id: string
  author_id: string
  body: string
  created_at: string
}

type AuthorProfile = {
  full_name: string
  role: string | null
}

const props = defineProps<{ workOrderId: string }>()
const locale = useLocaleStore()
const t = locale.t

const comments = ref<CommentRow[]>([])
const authors = ref<Record<string, AuthorProfile>>({})
const draft = ref('')
const loading = ref(true)
const sending = ref(false)
const error = ref('')
const listRef = ref<HTMLElement | null>(null)
const nowTick = ref(Date.now())
let channel: RealtimeChannel | null = null
let tickTimer: ReturnType<typeof setInterval> | null = null
let requestId = 0

const EXTRA_ROLE_AR: Record<string, string> = {
  ...WEB_ROLE_LABELS,
  OPERATOR: 'مشغل',
  TECHNICIAN: 'فني صيانة',
  MAINTENANCE_TECH: 'فني صيانة',
}

const EXTRA_ROLE_EN: Record<string, string> = {
  ...WEB_ROLE_LABELS_EN,
  OPERATOR: 'Operator',
  TECHNICIAN: 'Maintenance Tech',
  MAINTENANCE_TECH: 'Maintenance Tech',
}

function authorName(id: string): string {
  return authors.value[id]?.full_name || id.slice(0, 8)
}

function authorRole(id: string): string {
  const raw = (authors.value[id]?.role || '').toUpperCase()
  if (!raw) return ''
  return locale.locale === 'ar' ? (EXTRA_ROLE_AR[raw] ?? raw) : (EXTRA_ROLE_EN[raw] ?? raw)
}

function authorInitials(id: string): string {
  const name = authorName(id).trim()
  const parts = name.split(/\s+/).filter(Boolean)
  if (parts.length >= 2) return (parts[0][0] + parts[1][0]).toUpperCase()
  return name.slice(0, 2).toUpperCase()
}

async function scrollToBottom() {
  await nextTick()
  if (listRef.value) {
    listRef.value.scrollTop = listRef.value.scrollHeight
  }
}

async function loadComments(scroll = true) {
  const req = ++requestId
  if (!supabase || !props.workOrderId) {
    loading.value = false
    return
  }
  error.value = ''
  try {
    const { data, error: queryError } = await supabase
      .from('work_order_comments')
      .select('id, work_order_id, author_id, body, created_at')
      .eq('work_order_id', props.workOrderId)
      .order('created_at', { ascending: true })
    if (queryError) throw queryError
    if (req !== requestId) return

    const rows = (data ?? []) as CommentRow[]
    comments.value = rows

    const ids = [...new Set(rows.map((r) => r.author_id).filter(Boolean))]
    if (ids.length) {
      const { data: profiles } = await supabase
        .from('user_profiles')
        .select('id, full_name, role')
        .in('id', ids)
      if (req !== requestId) return
      authors.value = Object.fromEntries(
        (profiles ?? []).map((p) => [p.id, { full_name: p.full_name, role: p.role }]),
      )
    }
    if (scroll) await scrollToBottom()
  } catch (cause) {
    if (req === requestId) {
      error.value = cause instanceof Error ? cause.message : t('workOrders.commentError')
    }
  } finally {
    if (req === requestId) loading.value = false
  }
}

async function submitComment() {
  const body = draft.value.trim()
  if (!body || !supabase || sending.value) return
  sending.value = true
  error.value = ''
  try {
    const { error: insertError } = await supabase
      .from('work_order_comments')
      .insert({ work_order_id: props.workOrderId, body })
    if (insertError) throw insertError
    draft.value = ''
    await loadComments(true)
  } catch (cause) {
    error.value = cause instanceof Error ? cause.message : t('workOrders.commentError')
  } finally {
    sending.value = false
  }
}

watch(
  () => props.workOrderId,
  async (id) => {
    if (supabase && channel) {
      await supabase.removeChannel(channel)
      channel = null
    }
    loading.value = true
    await loadComments(true)
    if (!supabase || !id) return
    channel = supabase
      .channel(`wo-comments-${id}`)
      .on(
        'postgres_changes',
        { event: 'INSERT', schema: 'public', table: 'work_order_comments', filter: `work_order_id=eq.${id}` },
        () => void loadComments(true),
      )
      .subscribe()
  },
  { immediate: true },
)

tickTimer = setInterval(() => { nowTick.value = Date.now() }, 30000)
onUnmounted(() => {
  if (tickTimer) clearInterval(tickTimer)
  if (supabase && channel) void supabase.removeChannel(channel)
})
</script>

<template>
  <section class="panel p-5">
    <div class="mb-4 flex items-center justify-between gap-3">
      <h2 class="flex items-center gap-2 text-lg font-extrabold text-brand-navy">
        <span class="h-5 w-1.5 rounded-full bg-gradient-to-b from-accent to-brand"></span>
        <MessageSquare :size="18" class="text-brand" />
        {{ t('workOrders.comments') }}
      </h2>
      <span class="rounded-full bg-slate-100 px-2.5 py-1 text-xs font-semibold text-slate-600">{{ comments.length }}</span>
    </div>

    <p v-if="loading" class="py-4 text-sm text-slate-500" role="status">{{ t('workOrders.loadingComments') }}</p>
    <div v-else>
      <div
        v-if="!comments.length"
        class="mb-4 rounded-lg border border-dashed p-5 text-center text-sm text-slate-500"
      >
        {{ t('workOrders.noComments') }}
      </div>
      <div
        v-else
        ref="listRef"
        class="mb-4 max-h-80 space-y-3 overflow-y-auto pe-1"
      >
        <article
          v-for="comment in comments"
          :key="comment.id"
          class="flex items-start gap-3 rounded-xl bg-slate-50 p-3.5"
        >
          <span class="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-brand-navy text-xs font-bold text-white">
            {{ authorInitials(comment.author_id) }}
          </span>
          <div class="min-w-0 flex-1">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <div class="flex flex-wrap items-center gap-2">
                <span class="text-sm font-bold text-slate-800">{{ authorName(comment.author_id) }}</span>
                <span
                  v-if="authorRole(comment.author_id)"
                  class="rounded-full bg-brand-50 px-2 py-0.5 text-[11px] font-semibold text-brand-dark"
                >
                  {{ authorRole(comment.author_id) }}
                </span>
              </div>
              <time class="text-xs text-slate-400">
                {{ formatCommentTime(comment.created_at, locale.locale, nowTick) }}
              </time>
            </div>
            <p dir="auto" class="mt-1.5 whitespace-pre-wrap text-sm leading-6 text-slate-700">{{ comment.body }}</p>
          </div>
        </article>
      </div>

      <p v-if="error" class="mb-3 rounded-lg bg-red-50 p-2.5 text-xs text-red-700" role="alert">{{ error }}</p>

      <form class="flex items-end gap-2" @submit.prevent="submitComment">
        <textarea
          v-model="draft"
          rows="2"
          maxlength="2000"
          class="min-h-[44px] flex-1 rounded-xl border border-slate-300 px-3 py-2 text-sm focus:border-brand focus:outline-none"
          :placeholder="t('workOrders.commentPlaceholder')"
          @keydown.enter.exact.prevent="submitComment"
        />
        <button
          type="submit"
          :disabled="sending || !draft.trim()"
          class="inline-flex h-11 shrink-0 items-center gap-1.5 rounded-xl bg-brand px-4 text-sm font-bold text-white transition hover:bg-brand-dark disabled:opacity-50"
        >
          <Send :size="15" />
          <span>{{ sending ? t('workOrders.sendingComment') : t('workOrders.sendComment') }}</span>
        </button>
      </form>
    </div>
  </section>
</template>
