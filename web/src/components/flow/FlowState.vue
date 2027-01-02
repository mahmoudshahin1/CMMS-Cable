<script setup lang="ts">
import type { FlowRow } from '../../lib/flow/api'
import { useLocaleStore } from '../../stores/locale'

// Where a flow stands, in chips.
defineProps<{ flow: FlowRow }>()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
</script>
<template>
  <span class="inline-flex flex-wrap gap-1.5 text-[11px] font-extrabold" data-testid="flow-state">
    <span v-if="!flow.live_version" class="rounded-full bg-slate-100 px-2.5 py-1 text-slate-600">{{ tx('مسودة، لسه متعتمدش', 'Draft, not confirmed') }}</span>
    <span v-else-if="flow.is_on" class="rounded-full bg-emerald-50 px-2.5 py-1 text-emerald-700">{{ tx('شغال', 'Running') }} · {{ tx('نسخة', 'version') }} {{ flow.live_version }}</span>
    <span v-else class="rounded-full bg-slate-100 px-2.5 py-1 text-slate-600">{{ tx('واقف', 'Off') }}</span>
    <span v-if="flow.trial_version" class="rounded-full bg-amber-100 px-2.5 py-1 text-amber-800">{{ tx('في التجربة', 'On trial') }} · {{ tx('نسخة', 'version') }} {{ flow.trial_version }}</span>
    <span v-if="flow.changed && (flow.live_version || flow.trial_version)" class="rounded-full bg-brand-50 px-2.5 py-1 text-brand">{{ tx('فيه تعديلات لسه متجربتش', 'Changes not tried yet') }}</span>
  </span>
</template>
