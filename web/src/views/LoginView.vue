<script setup lang="ts">
import { ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { Activity, ArrowLeft, ArrowRight, BarChart3, Check, Copy, Eye, EyeOff, Headphones, Lock, Mail, ShieldCheck, Smartphone, X, Zap } from 'lucide-vue-next'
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
const logoUrl = `${import.meta.env.BASE_URL}energya-logo.png`
const contactOpen = ref(false)
// Copper strand centres of the animated cable (1 + 6 around, 62 apart).
const strands = [[0, 0], [62, 0], [31, 53.7], [-31, 53.7], [-62, 0], [-31, -53.7], [31, -53.7]]
const adminEmail = ref(ADMIN_EMAIL_FALLBACK)
const copied = ref(false)

async function openContactDialog() {
  contactOpen.value = true
  copied.value = false
  adminEmail.value = await fetchAdminEmail()
}

async function copyAdminEmail() {
  try {
    await navigator.clipboard.writeText(adminEmail.value)
    copied.value = true
  } catch { /* clipboard unavailable */ }
}

async function submit() {
  try {
    await auth.signIn(email.value, password.value)
    const requestedPath = typeof route.query.redirect === 'string' ? route.query.redirect : ''
    await router.replace(requestedPath || (auth.webAccess ? '/dashboard' : '/no-access'))
  } catch { /* The auth store exposes a localized error for the form. */ }
}
</script>

<template>
  <main class="login-split" :dir="locale.direction">
    <!-- Brand hero panel (56% diagonal on desktop, 220px band on tablet, 160px logo band on mobile) -->
    <section class="login-hero flex h-[160px] flex-col justify-center px-6 py-5 md:h-auto md:min-h-[220px] md:justify-between md:px-10 md:py-7 lg:py-10 lg:ps-12 lg:pe-24">
      <div class="login-hero-bg pointer-events-none" aria-hidden="true"></div>

      <!-- Animated cable cross-section (desktop). Rings counter-rotate, the copper
           core glows and a spark orbits the jacket; paused for reduced motion. -->
      <svg class="login-cable pointer-events-none absolute hidden lg:block" viewBox="-400 -400 800 800" aria-hidden="true">
        <defs>
          <radialGradient id="lcCu" cx="35%" cy="30%" r="70%"><stop offset="0%" stop-color="#FFD0B5"/><stop offset="55%" stop-color="#F04E37"/><stop offset="100%" stop-color="#9A2616"/></radialGradient>
          <radialGradient id="lcGlow"><stop offset="45%" stop-color="#FF7A5C" stop-opacity=".5"/><stop offset="100%" stop-color="#FF7A5C" stop-opacity="0"/></radialGradient>
          <linearGradient id="lcSheath" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#F04E37"/><stop offset="100%" stop-color="#FF7A5C"/></linearGradient>
        </defs>
        <g class="cable-spin-rev"><circle r="380" fill="none" stroke="#fff" stroke-opacity=".07" stroke-width="2" stroke-dasharray="10 14"/></g>
        <circle r="325" fill="none" stroke="#38BDF8" stroke-opacity=".14" stroke-width="1.5"/>
        <circle r="275" fill="#061D3E" fill-opacity=".55" stroke="#fff" stroke-opacity=".1" stroke-width="2"/>
        <circle r="245" fill="none" stroke="url(#lcSheath)" stroke-width="18" stroke-opacity=".75"/>
        <g class="cable-spin-rev"><circle r="210" fill="none" stroke="#9FB7DE" stroke-width="14" stroke-dasharray="14 9" stroke-opacity=".5"/></g>
        <circle r="178" fill="#0F3A7D" fill-opacity=".8" stroke="#38BDF8" stroke-opacity=".3" stroke-width="2"/>
        <g class="cable-spin"><circle r="144" fill="none" stroke="#2563EB" stroke-width="22" stroke-opacity=".7"/><circle r="144" fill="none" stroke="#fff" stroke-width="2" stroke-dasharray="4 18" stroke-opacity=".4"/></g>
        <circle r="110" fill="#072149"/>
        <g class="cable-core">
          <circle r="125" fill="url(#lcGlow)"/>
          <circle v-for="(s, i) in strands" :key="i" :cx="s[0]" :cy="s[1]" r="28" fill="url(#lcCu)"/>
        </g>
        <g class="cable-orbit"><circle cx="245" cy="0" r="22" fill="#FF7A5C" opacity=".35"/><circle cx="245" cy="0" r="9" fill="#fff"/></g>
      </svg>

      <!-- Top: Energya logo -->
      <div class="relative flex items-center justify-between gap-4">
        <div class="enter inline-flex rounded-2xl bg-white px-4 py-3 shadow-lg shadow-black/25 md:px-5 md:py-3.5" style="--d:80ms">
          <img :src="logoUrl" alt="Energya Cables" class="h-10 w-[160px] object-contain md:h-12 md:w-[196px]" />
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
      <div class="relative hidden md:mt-5 md:block lg:my-auto lg:max-w-lg">
        <p class="enter flex items-center gap-1.5 text-xs font-bold uppercase tracking-[.2em] text-accent-light" style="--d:140ms">
          <Zap :size="13" class="fill-current" />
          {{ t('login.eyebrow') }}
        </p>
        <h2 class="enter mt-2.5 text-2xl font-extrabold leading-[1.35] text-white lg:text-4xl lg:leading-[1.3]" style="--d:200ms">
          {{ t('login.pitch') }}
        </h2>
        <p class="enter mt-3 max-w-md text-sm leading-7 text-slate-200/90" style="--d:260ms">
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
            {{ t('login.email') }}
            <div class="field-wrap mt-2 flex items-center gap-2 rounded-xl border border-slate-300 bg-slate-50/70 px-3 transition focus-within:border-brand focus-within:bg-white focus-within:ring-2 focus-within:ring-brand/15">
              <Mail :size="17" class="shrink-0 text-slate-400" />
              <input
                v-model="email"
                required
                type="email"
                autocomplete="username"
                placeholder="name@company.com"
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

    <div v-if="contactOpen" class="fixed inset-0 z-50 grid place-items-center bg-slate-950/50 p-4" @click.self="contactOpen = false">
      <div class="w-full max-w-md rounded-2xl bg-white p-6 shadow-2xl">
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
        <div class="mt-4 flex items-center gap-2 rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5">
          <Mail :size="16" class="shrink-0 text-brand" />
          <span class="select-all truncate text-sm font-bold text-slate-800" dir="ltr">{{ adminEmail }}</span>
        </div>
        <div class="mt-5 flex flex-wrap gap-2">
          <a
            :href="`mailto:${adminEmail}?subject=${encodeURIComponent('CMMS - طلب دعم')}`"
            class="inline-flex flex-1 items-center justify-center gap-2 rounded-xl bg-brand px-4 py-2.5 text-sm font-bold text-white transition hover:bg-brand-dark"
          >
            <Mail :size="16" />
            {{ t('login.sendEmail') }}
          </a>
          <button
            type="button"
            class="inline-flex items-center justify-center gap-1.5 rounded-xl border border-slate-200 px-4 py-2.5 text-sm font-bold text-slate-700 transition hover:bg-slate-50"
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
