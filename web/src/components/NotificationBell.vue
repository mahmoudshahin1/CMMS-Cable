<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import { Bell, CheckCheck } from 'lucide-vue-next'
import { liveChannel, supabase } from '../api/supabase'
import { createLiveRefresh } from '../lib/liveRefresh'
import { forgetMine, loadMine } from '../lib/flow/mine'
import { kindLabel, type NotificationRow, pageOf, unreadCount } from '../lib/notifications'
import { formatDateTime } from '../lib/workOrders'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'

const auth = useAuthStore()
const locale = useLocaleStore()
const router = useRouter()
const rows = ref<NotificationRow[]>([])
const open = ref(false)
const root = ref<HTMLElement | null>(null)
const unread = computed(() => unreadCount(rows.value))
const arabic = computed(() => locale.locale === 'ar')

const live = createLiveRefresh(async () => {
  if (!supabase || !auth.user?.id) { rows.value = []; return }
  const { data, error } = await supabase.from('notifications')
    .select('id,kind,work_order_id,subject,subject_id,title,body,created_at,read_at')
    .eq('user_id', auth.user.id).order('created_at', { ascending: false }).limit(100)
  if (!error) rows.value = (data ?? []) as NotificationRow[]
  void loadMine().catch(() => undefined)
}, 300)
let channel: ReturnType<typeof liveChannel> | null = null
let poll: ReturnType<typeof setInterval> | undefined

function stop() {
  if (supabase && channel) void supabase.removeChannel(channel)
  channel = null
}
function start() {
  stop()
  rows.value = []
  forgetMine()
  if (!supabase || !auth.user?.id) return
  live.request()
  channel = liveChannel('web-notifications')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'notifications', filter: `user_id=eq.${auth.user.id}` }, () => live.request())
    .subscribe()
}

async function markRead(ids: string[] | null) {
  const now = new Date().toISOString()
  for (const r of rows.value) if (!r.read_at && (!ids || ids.includes(r.id))) r.read_at = now
  await supabase?.rpc('rpc_mark_notifications_read', { p_ids: ids })
}
async function show(row: NotificationRow) {
  open.value = false
  if (!row.read_at) void markRead([row.id])
  await router.push(pageOf(row))
}
const outside = (event: MouseEvent) => { if (open.value && root.value && !root.value.contains(event.target as Node)) open.value = false }

onMounted(() => {
  start()
  document.addEventListener('click', outside)
  // In case the live connection drops.
  poll = setInterval(() => live.request(), 60000)
})
watch(() => auth.user?.id, start)
onUnmounted(() => {
  document.removeEventListener('click', outside)
  if (poll) clearInterval(poll)
  live.dispose()
  stop()
})
</script>

<template>
  <div ref="root" class="static sm:relative">
    <button type="button" class="relative grid h-9 w-9 place-items-center rounded-xl border border-slate-200 text-slate-600 transition hover:border-brand hover:bg-brand-50 hover:text-brand" data-testid="notification-bell" :aria-label="arabic ? 'الإشعارات' : 'Notifications'" :aria-expanded="open" @click="open = !open">
      <Bell :size="16" />
      <span v-if="unread" class="absolute -end-1.5 -top-1.5 min-w-5 rounded-full bg-red-500 px-1 text-center text-[10px] font-extrabold text-white" data-testid="notification-count">{{ unread > 99 ? '99+' : unread }}</span>
    </button>
    <div v-if="open" class="absolute inset-x-2 top-full z-40 overflow-hidden sm:absolute sm:inset-x-auto sm:end-0 sm:top-auto sm:mt-2 sm:w-[22rem] rounded-xl border border-slate-200 bg-white shadow-xl" data-testid="notification-list">
      <div class="flex items-center justify-between gap-2 border-b border-slate-100 px-3 py-2">
        <b class="text-sm text-brand-navy">{{ arabic ? 'الإشعارات' : 'Notifications' }}</b>
        <button v-if="unread" type="button" class="inline-flex items-center gap-1 text-xs font-bold text-brand hover:underline" @click="markRead(null)"><CheckCheck :size="14" />{{ arabic ? 'اتقرا كله' : 'Mark all read' }}</button>
      </div>
      <p v-if="!rows.length" class="p-4 text-center text-sm text-slate-500">{{ arabic ? 'مفيش إشعارات' : 'No notifications' }}</p>
      <ul class="max-h-96 overflow-y-auto">
        <li v-for="row in rows" :key="row.id">
          <button type="button" class="block w-full border-b border-slate-100 px-3 py-2.5 text-start hover:bg-slate-50" :class="{ 'bg-brand-50': !row.read_at }" @click="show(row)">
            <span class="block text-xs font-extrabold text-brand-dark">{{ kindLabel(row.kind, arabic) }}</span>
            <span class="block truncate text-sm font-bold text-slate-800"><bdi>{{ row.title }}</bdi></span>
            <span class="block truncate text-xs text-slate-600"><bdi>{{ row.body }}</bdi></span>
            <span class="block text-[10px] text-slate-400">{{ formatDateTime(row.created_at, locale.locale) }}</span>
          </button>
        </li>
      </ul>
    </div>
  </div>
</template>
