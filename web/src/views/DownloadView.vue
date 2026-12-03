<script setup lang="ts">
import { computed } from 'vue'
import { Smartphone, Download, ShieldCheck } from 'lucide-vue-next'
import { useLocaleStore } from '../stores/locale'

const locale = useLocaleStore()
const isAr = computed(() => locale.locale === 'ar')
const apkUrl = `${import.meta.env.BASE_URL}downloads/cmms-mobile.apk`
</script>

<template>
  <div class="mx-auto max-w-2xl space-y-6 p-4 sm:p-6">
    <header class="rounded-2xl bg-brand-navy p-6 text-white shadow-brand sm:p-8">
      <div class="flex items-center gap-3">
        <Smartphone :size="28" />
        <h1 class="text-xl font-bold sm:text-2xl">{{ isAr ? 'تطبيق الموبايل' : 'Mobile App' }}</h1>
      </div>
      <p class="mt-2 text-sm text-white/80">
        {{ isAr
          ? 'نسخة تجريبية من تطبيق أندرويد لمشغّلي خطوط الإنتاج وفنّيي ومهندسي الصيانة، متصلة بنفس خادم المصنع.'
          : 'A test build of the Android app for line operators, maintenance technicians and engineers, connected to the same factory server.' }}
      </p>
    </header>

    <section class="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
      <a
        :href="apkUrl"
        download
        class="flex items-center justify-center gap-2 rounded-xl bg-brand px-5 py-3.5 text-base font-bold text-white shadow-brand transition hover:-translate-y-0.5 hover:shadow-lg"
      >
        <Download :size="20" />
        {{ isAr ? 'تحميل ملف التطبيق (APK)' : 'Download App (APK)' }}
      </a>
      <p class="mt-3 text-center text-xs text-slate-400">cmms-mobile.apk</p>
    </section>

    <section class="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
      <h2 class="mb-3 flex items-center gap-2 text-sm font-bold text-slate-700">
        <ShieldCheck :size="18" class="text-emerald-600" />
        {{ isAr ? 'خطوات التثبيت على أندرويد' : 'Install steps (Android)' }}
      </h2>
      <ol class="list-inside list-decimal space-y-2 text-sm text-slate-600">
        <li v-if="isAr">افتح هذه الصفحة من متصفح الموبايل واضغط زر التحميل أعلاه.</li>
        <li v-else>Open this page from your phone's browser and tap the download button above.</li>
        <li v-if="isAr">لو ظهرت رسالة "التثبيت من مصادر غير معروفة"، اسمح بها لمرة واحدة.</li>
        <li v-else>If prompted "Install from unknown sources", allow it once.</li>
        <li v-if="isAr">افتح الملف بعد التحميل واضغط "تثبيت".</li>
        <li v-else>Open the downloaded file and tap "Install".</li>
        <li v-if="isAr">هذه نسخة اختبار داخلية (ليست من متجر Google Play).</li>
        <li v-else>This is an internal test build (not from the Google Play Store).</li>
      </ol>
    </section>
  </div>
</template>
