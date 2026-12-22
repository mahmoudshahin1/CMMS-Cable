<script setup lang="ts">
import { computed, nextTick, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { Activity, ArrowLeft, ArrowRight, BarChart3, Check, Copy, Eye, EyeOff, Headphones, Lock, LockKeyhole, Mail, ShieldCheck, Smartphone, X, Zap } from 'lucide-vue-next'
import LoginShowcase from '../components/login/LoginShowcase.vue'
import { useAuthStore } from '../stores/auth'
import { supabaseConfigError } from '../api/supabase'
import { ADMIN_EMAIL_FALLBACK, fetchAdminEmail } from '../api/support'
import { useLocaleStore } from '../stores/locale'

const email = ref('')
const password = ref('')
const showPassword = ref(false)
const auth = useAuthStore()
const locale = useLocaleStore()
const t = locale.t
const router = useRouter()
const route = useRoute()
const logoWhiteUrl = `${import.meta.env.BASE_URL}energya-logo-white.png`
const contactOpen = ref(false)
const lockedOpen = ref(false)
const adminEmail = ref(ADMIN_EMAIL_FALLBACK)
const copied = ref(false)
const idleSignedOut = computed(() => route.query.reason === 'idle')
// Support email: main button opens the desktop Outlook (classic) via mailto with the message ready; secondary opens Outlook on the web.
// After a lock the message already says who is asking and what for.
const supportSubject = computed(() => t(auth.lock ? 'login.lockedSubject' : 'login.supportSubject'))
const supportBody = computed(() => (auth.lock ? t('login.lockedBody').replace('{id}', email.value.trim()) : t('login.supportBody')))
const supportQuery = computed(() => `subject=${encodeURIComponent(supportSubject.value)}&body=${encodeURIComponent(supportBody.value)}`)
const outlookComposeUrl = computed(() => `https://outlook.office.com/mail/deeplink/compose?to=${encodeURIComponent(adminEmail.value)}&${supportQuery.value}`)
const mailtoUrl = computed(() => `mailto:${adminEmail.value}?${supportQuery.value}`)

async function openContactDialog() {
  lockedOpen.value = false
  contactOpen.value = true
  copied.value = false
  adminEmail.value = await fetchAdminEmail()
}

async function copyAdminEmail() {
  try {
    if (navigator.clipboard?.writeText) {
      await navigator.clipboard.writeText(adminEmail.value)
    } else {
      // navigator.clipboard only exists on HTTPS; the factory server is plain HTTP.
      const box = document.createElement('textarea')
      box.value = adminEmail.value
      box.setAttribute('readonly', '')
      box.style.position = 'fixed'
      box.style.opacity = '0'
      document.body.appendChild(box)
      box.select()
      const ok = document.execCommand('copy')
      box.remove()
      if (!ok) return
    }
    copied.value = true
  } catch { /* clipboard unavailable */ }
}

async function submit() {
  try {
    await auth.signIn(email.value, password.value)
    const requestedPath = typeof route.query.redirect === 'string' ? route.query.redirect : ''
    await router.replace(requestedPath || (auth.webAccess ? '/dashboard' : '/no-access'))
  } catch {
    // The auth store holds the words for the form; a lock also needs the admin.
    if (!auth.lock) return
    lockedOpen.value = true
    await nextTick()
    document.getElementById('locked-contact')?.focus()
  }
}
</script>

<template>
  <main class="login-split" :dir="locale.direction">
    <!-- Brand hero panel (56% diagonal on desktop, 220px band on tablet, 160px logo band on mobile) -->
    <section class="login-hero flex h-[160px] flex-col justify-center px-6 py-5 md:h-auto md:min-h-[220px] md:justify-between md:px-10 md:py-7 lg:py-10 lg:ps-12 lg:pe-24">
      <div class="login-hero-bg pointer-events-none" aria-hidden="true"></div>

      <LoginShowcase />

      <!-- Top: Energya logo -->
      <div class="relative flex items-center justify-between gap-4">
        <!-- Brand lockup: company logo card + product wordmark -->
        <div class="enter flex min-w-0 items-center gap-3 sm:gap-4 md:gap-5" style="--d:80ms" dir="ltr">
          <img :src="logoWhiteUrl" alt="Energya Cables" class="block h-8 w-auto shrink-0 drop-shadow-[0_2px_10px_rgba(0,0,0,.25)] sm:h-11 md:h-14" />
          <div class="h-8 w-px shrink-0 bg-white/30 sm:h-10 md:h-12" aria-hidden="true"></div>
          <div class="min-w-0 leading-none">
            <p class="text-[15px] font-extrabold leading-tight tracking-[.02em] text-white sm:whitespace-nowrap sm:text-xl sm:leading-none md:text-[24px]">
              {{ t('login.product') }}
            </p>
            <p class="mt-2 hidden whitespace-nowrap text-[10px] font-semibold uppercase tracking-[.16em] text-slate-200/80 sm:block md:text-[11px]">{{ t('login.productSub') }}</p>
          </div>
        </div>
        <button
          type="button"
          class="rounded-lg border border-white/25 bg-white/10 px-3 py-2 text-xs font-bold text-white backdrop-blur-sm transition hover:bg-white/20 md:hidden"
          @click="locale.setLocale(locale.locale === 'ar' ? 'en' : 'ar')"
        >
          {{ locale.locale === 'ar' ? 'EN' : 'عربي' }}
        </button>
      </div>

      <!-- Middle: pitch, intro, feature list (tablet shows pitch; desktop shows full list) -->
      <div class="relative hidden md:mt-5 md:block lg:my-auto lg:max-w-lg xl:max-w-[25rem] min-[1920px]:max-w-lg">
        <p class="enter flex items-center gap-1.5 text-xs font-bold uppercase tracking-[.2em] text-accent-light" style="--d:140ms">
          <Zap :size="13" class="fill-current" />
          {{ t('login.eyebrow') }}
        </p>
        <h2 class="enter mt-2.5 text-2xl font-extrabold leading-[1.35] text-white lg:text-4xl lg:leading-[1.3]" style="--d:200ms">
          <span v-for="line in t('login.pitch').split(/(?<=\.)\s+/)" :key="line" class="block">{{ line }}</span>
        </h2>
        <p class="enter mt-3 max-w-md text-sm leading-7 text-slate-200/90 xl:max-w-[23rem] min-[1920px]:max-w-md" style="--d:260ms">
          {{ t('login.intro') }}
        </p>

        <ul class="mt-8 hidden space-y-3.5 lg:block">
          <li class="enter flex items-start gap-3.5" style="--d:320ms">
            <span class="mt-0.5 grid h-9 w-9 shrink-0 place-items-center rounded-xl border border-white/15 bg-white/10 text-accent-light">
              <Activity :size="18" />
            </span>
            <div>
              <p class="text-sm font-bold text-white">{{ t('login.live') }}</p>
              <p class="text-xs text-slate-200/80">{{ t('login.liveSub') }}</p>
            </div>
          </li>
          <li class="enter flex items-start gap-3.5" style="--d:380ms">
            <span class="mt-0.5 grid h-9 w-9 shrink-0 place-items-center rounded-xl border border-white/15 bg-white/10 text-accent-light">
              <Smartphone :size="18" />
            </span>
            <div>
              <p class="text-sm font-bold text-white">{{ t('login.mobileSync') }}</p>
              <p class="text-xs text-slate-200/80">{{ t('login.mobileSyncSub') }}</p>
            </div>
          </li>
          <li class="enter flex items-start gap-3.5" style="--d:440ms">
            <span class="mt-0.5 grid h-9 w-9 shrink-0 place-items-center rounded-xl border border-white/15 bg-white/10 text-accent-light">
              <BarChart3 :size="18" />
            </span>
            <div>
              <p class="text-sm font-bold text-white">{{ t('login.analytics') }}</p>
              <p class="text-xs text-slate-200/80">{{ t('login.analyticsSub') }}</p>
            </div>
          </li>
          <li class="enter flex items-start gap-3.5" style="--d:500ms">
            <span class="mt-0.5 grid h-9 w-9 shrink-0 place-items-center rounded-xl border border-white/15 bg-white/10 text-accent-light">
              <ShieldCheck :size="18" />
            </span>
            <div>
              <p class="text-sm font-bold text-white">{{ t('login.secure') }}</p>
              <p class="text-xs text-slate-200/80">{{ t('login.secureSub') }}</p>
            </div>
          </li>
        </ul>
      </div>

      <!-- Bottom: footer tagline with accent line (desktop) -->
      <div class="relative hidden lg:block">
        <div class="mb-2.5 h-0.5 w-10 rounded-full bg-accent"></div>
        <p class="text-xs font-semibold tracking-wide text-slate-200/85">{{ t('login.tagline') }}</p>
      </div>
    </section>

    <!-- Form panel (44% on desktop, full-width 16px gutters on mobile) -->
    <section class="login-form-pane relative flex flex-1 flex-col justify-between bg-white px-4 py-7 md:px-10 md:py-10 lg:px-12">
      <!-- Top-end language switch (tablet & desktop) -->
      <div class="hidden justify-end md:flex">
        <button
          type="button"
          class="rounded-lg border border-slate-200 bg-white px-3.5 py-2 text-xs font-bold text-slate-700 shadow-sm transition hover:border-brand hover:text-brand"
          @click="locale.setLocale(locale.locale === 'ar' ? 'en' : 'ar')"
        >
          {{ locale.locale === 'ar' ? 'EN' : 'عربي' }}
        </button>
      </div>

      <!-- Vertically centred form -->
      <div class="my-auto py-4 lg:py-8">
        <form class="mx-auto w-full max-w-[400px]" @submit.prevent="submit">
          <p class="enter text-xs font-extrabold uppercase tracking-[.18em] text-accent" style="--d:100ms">{{ t('login.welcome') }}</p>
          <h1 class="enter mt-2 text-3xl font-extrabold text-brand-navy" style="--d:150ms">{{ t('login.title') }}</h1>
          <p class="enter mt-2 text-sm text-slate-600" style="--d:200ms">{{ t('login.subtitle') }}</p>

          <label class="enter mt-7 block text-sm font-bold text-slate-800" style="--d:250ms">
            {{ locale.locale === 'ar' ? 'البريد الإلكتروني أو كود الموظف' : 'Email or employee code' }}
            <div class="field-wrap mt-2 flex items-center gap-2 rounded-xl border border-slate-300 bg-slate-50/70 px-3 transition focus-within:border-brand focus-within:bg-white focus-within:ring-2 focus-within:ring-brand/15">
              <Mail :size="17" class="shrink-0 text-slate-400" />
              <input
                v-model="email"
                required
                type="text"
                inputmode="email"
                autocapitalize="off"
                spellcheck="false"
                autocomplete="username"
                pattern="\s*(\d{1,10}|[^@\s]+@[^@\s]+\.[^@\s]+)\s*"
                placeholder="name@company.com / 830"
                class="w-full bg-transparent py-3.5 text-sm text-slate-900 outline-none placeholder:text-slate-400"
                dir="ltr"
              />
            </div>
          </label>

          <label class="enter mt-5 block text-sm font-bold text-slate-800" style="--d:300ms">
            {{ t('login.password') }}
            <div class="field-wrap mt-2 flex items-center gap-2 rounded-xl border border-slate-300 bg-slate-50/70 px-3 transition focus-within:border-brand focus-within:bg-white focus-within:ring-2 focus-within:ring-brand/15">
              <Lock :size="17" class="shrink-0 text-slate-400" />
              <input
                v-model="password"
                required
                :type="showPassword ? 'text' : 'password'"
                autocomplete="current-password"
                placeholder="••••••••"
                class="w-full bg-transparent py-3.5 text-sm text-slate-900 outline-none placeholder:text-slate-400"
                dir="ltr"
              />
              <button
                type="button"
                class="rounded-md p-1.5 text-slate-500 transition hover:bg-slate-100 hover:text-brand"
                :aria-label="showPassword ? (locale.locale === 'ar' ? 'إخفاء كلمة المرور' : 'Hide password') : (locale.locale === 'ar' ? 'إظهار كلمة المرور' : 'Show password')"
                @click="showPassword = !showPassword"
              >
                <component :is="showPassword ? EyeOff : Eye" :size="17" />
              </button>
            </div>
          </label>

          <p v-if="supabaseConfigError" role="alert" class="mt-4 rounded-xl border border-amber-200 bg-amber-50 p-3 text-xs font-medium leading-5 text-amber-900">{{ supabaseConfigError }}</p>
          <p v-else-if="idleSignedOut && !auth.error" role="status" class="rise-in mt-4 rounded-xl border border-amber-200 bg-amber-50 p-3 text-xs font-medium leading-5 text-amber-900">{{ t('idle.signedOut') }}</p>
          <p v-else-if="auth.error" role="alert" class="rise-in mt-4 rounded-xl border border-red-200 bg-red-50 p-3 text-xs font-medium leading-5 text-red-800">{{ auth.error }}</p>

          <button
            :disabled="auth.loading || Boolean(supabaseConfigError)"
            class="enter group mt-7 flex w-full items-center justify-center gap-2 rounded-xl bg-brand px-4 py-3.5 text-sm font-extrabold text-white shadow-sm transition hover:bg-brand-dark disabled:cursor-not-allowed disabled:opacity-60"
            style="--d:360ms"
          >
            <span v-if="auth.loading" class="h-4 w-4 animate-spin rounded-full border-2 border-white/40 border-t-white"></span>
            {{ auth.loading ? t('login.loading') : t('login.submit') }}
            <component :is="locale.direction === 'rtl' ? ArrowLeft : ArrowRight" v-if="!auth.loading" :size="17" class="transition-transform duration-200 ltr:group-hover:translate-x-1 rtl:group-hover:-translate-x-1" />
          </button>

          <div class="enter mt-5 text-center" style="--d:400ms">
            <button type="button" class="inline-flex items-center gap-1.5 text-xs font-bold text-brand transition hover:text-accent" @click="openContactDialog">
              <Headphones :size="14" />
              {{ t('login.contactAdmin') }}
            </button>
          </div>
        </form>
      </div>

      <!-- Footer access note -->
      <p class="mt-4 text-center text-xs text-slate-500">{{ t('login.access') }}</p>
    </section>

    <div v-if="lockedOpen && auth.lock" class="fixed inset-0 z-50 grid place-items-center bg-slate-950/50 p-4" @click.self="lockedOpen = false" @keydown.esc="lockedOpen = false">
      <div role="alertdialog" aria-modal="true" aria-labelledby="locked-title" aria-describedby="locked-text" class="rise-in w-full min-w-0 max-w-sm rounded-2xl bg-white p-6 text-center shadow-2xl" data-testid="login-locked">
        <span class="mx-auto grid h-14 w-14 place-items-center rounded-2xl bg-red-50 text-red-600"><LockKeyhole :size="28" /></span>
        <h2 id="locked-title" class="mt-4 text-lg font-extrabold text-slate-900">{{ t('login.lockedTitle') }}</h2>
        <p id="locked-text" class="mt-2 text-sm leading-relaxed text-slate-600">{{ t('login.lockedText').replace('{tries}', String(auth.lock.tries)).replace('{minutes}', String(auth.lock.minutes)) }}</p>
        <button id="locked-contact" type="button" class="mt-5 inline-flex w-full items-center justify-center gap-2 rounded-xl bg-brand px-4 py-3 text-sm font-bold text-white transition hover:bg-brand-dark" @click="openContactDialog">
          <Headphones :size="17" />{{ t('login.contactAdmin') }}
        </button>
        <button type="button" class="mt-2 w-full rounded-xl px-4 py-2.5 text-sm font-bold text-slate-600 transition hover:bg-slate-50" @click="lockedOpen = false">{{ t('login.lockedWait') }}</button>
      </div>
    </div>

    <div v-if="contactOpen" class="fixed inset-0 z-50 grid place-items-center bg-slate-950/50 p-4" @click.self="contactOpen = false">
      <div class="w-full min-w-0 max-w-md rounded-2xl bg-white p-5 shadow-2xl sm:p-6">
        <div class="flex items-start justify-between gap-3">
          <div class="flex items-center gap-2.5">
            <span class="grid h-10 w-10 place-items-center rounded-xl bg-brand/10 text-brand">
              <Headphones :size="20" />
            </span>
            <h2 class="text-base font-extrabold text-slate-900">{{ t('login.contactTitle') }}</h2>
          </div>
          <button type="button" class="rounded-lg p-1 text-slate-400 hover:bg-slate-100 hover:text-slate-700" :aria-label="t('login.close')" @click="contactOpen = false">
            <X :size="18" />
          </button>
        </div>
        <p class="mt-3 text-sm leading-relaxed text-slate-600">{{ t('login.contactSubtitle') }}</p>
        <div class="mt-4 flex min-w-0 items-center gap-2 rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5">
          <Mail :size="16" class="shrink-0 text-brand" />
          <span class="select-all truncate text-sm font-bold text-slate-800" dir="ltr">{{ adminEmail }}</span>
        </div>
        <div class="mt-5 flex flex-wrap gap-2">
          <a
            :href="mailtoUrl"
            class="inline-flex basis-full items-center justify-center gap-2 whitespace-nowrap rounded-xl bg-brand px-4 py-3 text-sm font-bold text-white transition hover:bg-brand-dark"
          >
            <Mail :size="16" />
            {{ t('login.sendEmail') }}
          </a>
          <a
            :href="outlookComposeUrl"
            target="_blank"
            rel="noopener"
            class="inline-flex flex-1 items-center justify-center gap-1.5 whitespace-nowrap rounded-xl border border-slate-200 px-4 py-2.5 text-sm font-bold text-slate-700 transition hover:bg-slate-50"
          >
            <Mail :size="15" />
            {{ t('login.openMailApp') }}
          </a>
          <button
            type="button"
            class="inline-flex flex-1 items-center justify-center gap-1.5 whitespace-nowrap rounded-xl border border-slate-200 px-4 py-2.5 text-sm font-bold text-slate-700 transition hover:bg-slate-50"
            @click="copyAdminEmail"
          >
            <component :is="copied ? Check : Copy" :size="15" />
            {{ copied ? t('login.emailCopied') : t('login.copyEmail') }}
          </button>
        </div>
      </div>
    </div>
  </main>
</template>
