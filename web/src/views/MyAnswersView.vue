<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { RouterLink } from 'vue-router'
import Notices from '../components/admin/Notices.vue'
import FlowQuestion from '../components/flow/FlowQuestion.vue'
import { useSave } from '../lib/adminUi'
import { loadMine, mine, type Mine } from '../lib/flow/mine'
import { useLocaleStore } from '../stores/locale'

// Everything the flows are asking the signed-in person.
const locale = useLocaleStore()
const { error, run, tx } = useSave()
const loaded = ref(false)
onMounted(async () => { await run(loadMine); loaded.value = true })
const about = (t: Mine) => [t.about.code, t.about.machine_name, t.about.title].filter(Boolean).join(' · ')
const page = (t: Mine) => (t.subject === 'order' ? `/work-orders/${t.subject_id}` : t.subject === 'request' ? `/requests/${t.subject_id}` : null)
const extra = (t: Mine) => [t.about.by, t.subject === 'internal_stop' ? `${t.about.minutes} ${tx('دقيقة', 'minutes')}` : ''].filter(Boolean).join(' · ')
</script>

<template>
  <section class="mx-auto max-w-3xl space-y-4">
    <header class="page-head !mb-0"><div><h1>{{ tx('مستني ردي', 'Waiting for me') }}</h1><p class="sub">{{ tx('الموافقات والمهام اللي الفلو طالبها منك.', 'The approvals and tasks the flows ask of you.') }}</p></div></header>
    <Notices :error="error" />
    <p v-if="loaded && !error && !mine.length" class="surface-card p-8 text-center text-sm text-slate-500">{{ tx('مفيش حاجة مستنياك.', 'Nothing is waiting for you.') }}</p>
    <article v-for="t in mine" :key="t.id" class="surface-card divide-y divide-slate-100">
      <header class="flex flex-wrap items-center justify-between gap-2 px-4 py-3"><div class="min-w-0"><component :is="page(t) ? RouterLink : 'b'" :to="page(t) ?? undefined" class="block truncate text-sm font-bold text-brand-navy" :class="{ 'hover:underline': page(t) }"><bdi>{{ about(t) }}</bdi></component><small class="text-xs text-slate-500">{{ locale.locale === 'ar' ? t.flow_ar : t.flow_en }}<template v-if="extra(t)"> · {{ extra(t) }}</template></small></div><span v-if="t.trial" class="rounded-full bg-amber-100 px-2.5 py-0.5 text-xs font-bold text-amber-800">{{ tx('تجربة', 'Trial') }}</span></header>
      <FlowQuestion :task="t" />
    </article>
  </section>
</template>
