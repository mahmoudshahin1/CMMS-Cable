<script setup lang="ts">
import { useRouter } from 'vue-router'
import { LogOut, ShieldAlert, Smartphone } from 'lucide-vue-next'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'

const auth = useAuthStore()
const locale = useLocaleStore()
const t = locale.t
const router = useRouter()
const apkUrl = `${import.meta.env.BASE_URL}downloads/cmms-mobile.apk?v=5`
const logoUrl = `${import.meta.env.BASE_URL}energya-logo.png`

async function logout() {
  await auth.signOut()
  await router.replace('/login')
}
</script>

<template>
  <main :dir="locale.direction" class="grid min-h-screen place-items-center bg-slate-50 p-4 md:p-8">
    <section class="w-full max-w-xl rounded-xl border border-slate-200 bg-white p-7 text-center md:p-12">
      <div class="mx-auto mb-8 inline-flex px-5 py-2">
        <img :src="logoUrl" alt="Energya Cables" class="h-12 w-[200px] object-contain" />
      </div>

      <div class="mx-auto grid h-16 w-16 place-items-center rounded-2xl bg-amber-50 text-amber-700">
        <ShieldAlert :size="30" />
      </div>
      <p class="mt-6 text-xs font-extrabold tracking-[.18em] text-brand-dark">{{ t('noAccess.eyebrow') }}</p>
      <h1 class="mt-2 text-2xl font-extrabold text-brand-navy md:text-3xl">{{ t('noAccess.title') }}</h1>
      <p class="mx-auto mt-3 max-w-md text-sm leading-7 text-slate-600">{{ t('noAccess.message') }}</p>

      <div class="mx-auto mt-7 max-w-sm rounded-2xl border border-slate-200 bg-slate-50 p-4 text-start">
        <p class="text-xs text-slate-500">{{ t('noAccess.account') }}</p>
        <p class="mt-1 font-bold text-brand-navy">{{ auth.fullName || auth.user?.email || (locale.locale === 'ar' ? 'مستخدم' : 'User') }}</p>
        <p class="mt-2 text-xs text-slate-500">{{ t('noAccess.role') }}</p>
        <p class="mt-1 font-semibold text-slate-700">{{ auth.roleLabel || (locale.locale === 'ar' ? 'غير محدد' : 'Not specified') }}</p>
      </div>

      <div class="mt-7 flex flex-col items-center gap-3">
        <div class="mb-3 flex justify-center"><button class="rounded-lg border px-3 py-2 text-xs font-bold" @click="locale.setLocale(locale.locale === 'ar' ? 'en' : 'ar')">{{ locale.locale === 'ar' ? 'EN' : 'عربي' }}</button></div>
        <a :href="apkUrl" download class="btn-primary"><Smartphone :size="16" />{{ locale.locale === 'ar' ? 'نزّل تطبيق الموبايل' : 'Get the phone app' }}</a>
        <button class="btn-blue" @click="logout">
          <LogOut :size="16" />
          {{ t('noAccess.logout') }}
        </button>
      </div>
    </section>
  </main>
</template>
