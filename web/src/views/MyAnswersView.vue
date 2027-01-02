<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { RouterLink } from 'vue-router'
import Notices from '../components/admin/Notices.vue'
import FlowQuestion from '../components/flow/FlowQuestion.vue'
import { useSave } from '../lib/adminUi'
import { loadMine, mine, type Mine } from '../lib/flow/mine'
import { useConfigStore } from '../stores/config'
import { useLocaleStore } from '../stores/locale'

// Everything the flows are asking the signed-in person.
const config = useConfigStore()
const locale = useLocaleStore()
const { error, run, tx } = useSave()
const loaded = ref(false)
onMounted(async () => { await run(loadMine); loaded.value = true })
const about = (t: Mine) => [t.about.code, t.about.machine_name, t.about.title].filter(Boolean).join(' · ')
const page = (t: Mine) => (t.subject === 'order' ? `/work-orders/${t.subject_id}` : t.subject === 'request' && config.requestsOpen && config.can('page_requests') ? `/requests/${t.subject_id}` : null)
const extra = (t: Mine) => [t.about.by, t.subject === 'internal_stop' ? `${t.about.minutes} ${tx('دقيقة', 'minutes')}` : ''].filter(Boolean).join(' · ')
const groups = computed(() => [{ key: 'mine', name: '', list: mine.value.filter((t) => t.asked) }, { key: 'others', name: tx('مستنية ناس تانية، وتقدر ترد مكانهم', 'Waiting for others; you may answer in their place'), list: mine.value.filter((t) => !t.asked) }].filter((g) => g.list.length))
// Somebody else was faster, and the question is gone from the list: say why here.
async function gone(id: string, why: string) { if (await run(loadMine) && !mine.value.some((t) => t.id === id)) error.value = why }
</script>

<template>
  <section class="mx-auto max-w-3xl space-y-4">
    <header class="page-head !mb-0"><div><h1>{{ tx('مستني ردي', 'Waiting for me') }}</h1><p class="sub">{{ tx('الموافقات والمهام اللي الفلو طالبها.', 'The approvals and tasks the flows ask for.') }}</p></div></header>
    <Notices :error="error" />
    <p v-if="loaded && !error && !mine.length" class="surface-card p-8 text-center text-sm text-slate-500">{{ tx('مفيش حاجة مستنياك.', 'Nothing is waiting for you.') }}</p>
    <template v-for="g in groups" :key="g.key">
      <h2 v-if="g.name" class="pt-3 text-sm font-extrabold text-slate-600">{{ g.name }}</h2>
    <article v-for="t in g.list" :key="t.id" class="surface-card divide-y divide-slate-100">
      <header class="flex flex-wrap items-center justify-between gap-2 px-4 py-3"><div class="min-w-0"><component :is="page(t) ? RouterLink : 'b'" :to="page(t) ?? undefined" class="block truncate text-sm font-bold text-brand-navy" :class="{ 'hover:underline': page(t) }"><bdi>{{ about(t) }}</bdi></component><small class="text-xs text-slate-500">{{ locale.locale === 'ar' ? t.flow_ar : t.flow_en }}<template v-if="extra(t)"> · {{ extra(t) }}</template></small><p v-if="t.about.details" class="mt-1 whitespace-pre-line text-sm leading-6 text-slate-600" dir="auto">{{ t.about.details }}</p></div><span v-if="t.trial" class="rounded-full bg-amber-100 px-2.5 py-0.5 text-xs font-bold text-amber-800">{{ tx('تجربة', 'Trial') }}</span></header>
      <FlowQuestion :task="t" @stale="gone(t.id, $event)" />
    </article>
    </template>
  </section>
</template>
