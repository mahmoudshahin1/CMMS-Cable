<script setup lang="ts">
import { RouterLink } from 'vue-router'
import { Hourglass } from 'lucide-vue-next'
import { useLocaleStore } from '../stores/locale'

defineProps<{ titleAr: string; titleEn: string }>()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
</script>

<template>
  <section class="surface-card mx-auto mt-6 max-w-lg px-6 py-14 text-center" data-testid="coming-soon">
    <span class="mx-auto grid h-14 w-14 place-items-center rounded-2xl bg-brand-50 text-brand"><Hourglass :size="26" /></span>
    <h1 class="mt-4 text-xl font-extrabold text-brand-navy">{{ tx(titleAr, titleEn) }}</h1>
    <p class="mt-1 text-sm font-bold text-accent-dark">{{ tx('قريباً', 'Coming soon') }}</p>
    <p class="mt-3 text-sm text-slate-500">{{ tx('الصفحة دي لسه مش متاحة. دلوقتي التركيز على أعطال الماكينات.', 'This page is not open yet. For now the focus is on machine breakdowns.') }}</p>
    <RouterLink to="/dashboard" class="btn-outline mt-6">{{ tx('رجوع للوحة القيادة', 'Back to the dashboard') }}</RouterLink>
  </section>
</template>
