<script setup lang="ts">
import { onMounted, onUnmounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { Clock } from 'lucide-vue-next'
import { liveChannel, supabase } from '../api/supabase'
import { IDLE_DEFAULT_MINUTES, IDLE_SETTING_KEY, LAST_ACTIVITY_KEY, markActivity, readLastActivity } from '../lib/idle'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'

// Signs the user out after the admin-set minutes without use (app_settings.idle_timeout_minutes,
// 0 = off). Activity in any open tab counts, via localStorage. A warning shows 60 s before.
const WARN_SECONDS = 60
const ACTIVITY_EVENTS = ['mousemove', 'mousedown', 'keydown', 'wheel', 'scroll', 'touchstart'] as const

const auth = useAuthStore()
const locale = useLocaleStore()
const t = (key: string) => locale.t(`idle.${key}`)
const route = useRoute()
const router = useRouter()

const timeoutMinutes = ref(IDLE_DEFAULT_MINUTES)
const warning = ref(false)
const secondsLeft = ref(WARN_SECONDS)
let timer: ReturnType<typeof setInterval> | null = null
let settingsChannel: ReturnType<NonNullable<typeof supabase>['channel']> | null = null
let lastWrite = 0
let signingOut = false

function onActivity() {
  if (warning.value) return // only the "I'm still here" button dismisses the warning
  const now = Date.now()
  if (now - lastWrite < 5000) return
  lastWrite = now
  markActivity(now)
}

async function expire() {
  if (signingOut) return
  signingOut = true
  warning.value = false
  const redirect = route.fullPath
  await auth.signOut()
  await router.replace({ path: '/login', query: { reason: 'idle', redirect } })
}

function tick() {
  if (!auth.isAuthenticated || timeoutMinutes.value <= 0) { warning.value = false; return }
  const idleMs = Date.now() - readLastActivity()
  const remaining = Math.ceil((timeoutMinutes.value * 60_000 - idleMs) / 1000)
  if (remaining <= 0) { void expire(); return }
  warning.value = remaining <= WARN_SECONDS
  secondsLeft.value = remaining
}

function stayActive() {
  warning.value = false
  lastWrite = Date.now()
  markActivity(lastWrite)
}

function onStorage(event: StorageEvent) {
  if (event.key === LAST_ACTIVITY_KEY) tick()
}

function applySetting(value: string | null | undefined) {
  const minutes = Number(value)
  timeoutMinutes.value = Number.isFinite(minutes) && minutes >= 0 ? minutes : IDLE_DEFAULT_MINUTES
  tick()
}

async function loadSetting() {
  if (!supabase) return
  const { data } = await supabase.from('app_settings').select('value').eq('key', IDLE_SETTING_KEY).maybeSingle()
  if (data) applySetting(data.value as string)
  settingsChannel = liveChannel('web-idle-setting')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'app_settings', filter: `key=eq.${IDLE_SETTING_KEY}` }, (payload) => {
      applySetting((payload.new as { value?: string })?.value)
    })
    .subscribe()
}

onMounted(() => {
  // A session left from long ago (closed browser, sleeping PC) ends right away.
  tick()
  for (const name of ACTIVITY_EVENTS) window.addEventListener(name, onActivity, { passive: true })
  window.addEventListener('storage', onStorage)
  document.addEventListener('visibilitychange', tick)
  timer = setInterval(tick, 1000)
  void loadSetting()
})
onUnmounted(() => {
  for (const name of ACTIVITY_EVENTS) window.removeEventListener(name, onActivity)
  window.removeEventListener('storage', onStorage)
  document.removeEventListener('visibilitychange', tick)
  if (timer) clearInterval(timer)
  if (supabase && settingsChannel) void supabase.removeChannel(settingsChannel)
})
</script>

<template>
  <div v-if="warning" class="fixed inset-0 z-[60] flex items-center justify-center bg-slate-950/60 p-4" :dir="locale.direction">
    <section role="alertdialog" aria-modal="true" aria-labelledby="idle-title" aria-describedby="idle-body" class="w-full min-w-0 max-w-sm rounded-2xl bg-white p-6 text-center shadow-2xl">
      <div class="mx-auto grid h-12 w-12 place-items-center rounded-full bg-amber-50 text-amber-600"><Clock :size="24" /></div>
      <h2 id="idle-title" class="mt-4 text-lg font-extrabold text-brand-navy">{{ t('title') }}</h2>
      <p id="idle-body" class="mt-2 text-sm leading-6 text-slate-600">{{ t('body').replace('{s}', String(secondsLeft)) }}</p>
      <p class="mt-3 text-3xl font-extrabold tabular-nums text-accent" aria-live="polite">{{ secondsLeft }}</p>
      <div class="mt-5 flex flex-wrap gap-2">
        <button type="button" class="flex-1 whitespace-nowrap rounded-xl border border-slate-200 px-4 py-2.5 text-sm font-bold text-slate-700 hover:bg-slate-50" @click="expire">{{ t('logout') }}</button>
        <button type="button" class="flex-1 whitespace-nowrap rounded-xl bg-brand px-4 py-2.5 text-sm font-bold text-white hover:bg-brand-dark" autofocus @click="stayActive">{{ t('stay') }}</button>
      </div>
    </section>
  </div>
</template>
