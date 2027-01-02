<script setup lang="ts">
import { computed, ref } from 'vue'
import { flowApi, type FlowVersion } from '../../lib/flow/api'
import type { FlowEditor } from '../../lib/flow/editor'
import { placed } from '../../lib/flow/layout'
import { compare, type Words } from '../../lib/flow/words'
import { useSave } from '../../lib/adminUi'
import { formatDateTime } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'
import Notices from '../admin/Notices.vue'
import FlowCanvas from './FlowCanvas.vue'
import FlowDialog from './FlowDialog.vue'

// Every version that was tried or confirmed: look at one, or go back to it.
const props = defineProps<{ editor: FlowEditor; words: Words }>()
const emit = defineEmits<{ close: []; done: [] }>()
const locale = useLocaleStore()
const { busy, error, run, tx } = useSave()
const flow = computed(() => props.editor.flow.value)
const open = ref<FlowVersion | null>(null)
const state = (v: FlowVersion) => (v.number === flow.value.live_version ? tx('شغالة دلوقتي', 'Running now') : v.number === flow.value.trial_version ? tx('في التجربة', 'On trial') : v.confirmed_at ? tx('كانت معتمدة', 'Was confirmed') : tx('اتجربت ومتعتمدتش', 'Tried, not confirmed'))
const changes = computed(() => { const live = flow.value.versions.find((v) => v.number === flow.value.live_version); return open.value && live && live !== open.value ? compare(live.graph, open.value.graph, props.editor.subject, props.words) : [] })
async function restore(v: FlowVersion) {
  const ok = await run(async () => props.editor.reopen(await flowApi.restore(flow.value.id, v.number)))
  if (ok) emit('done')
}
</script>
<template>
  <FlowDialog :title="open ? `${tx('النسخة', 'Version')} ${open.number}` : tx('النسخ', 'Versions')" :wide="Boolean(open)" @close="open ? (open = null) : emit('close')">
    <template v-if="open">
      <div class="h-[46vh]"><FlowCanvas :graph="placed(open.graph)" :subject="editor.subject" :main="Boolean(flow.key)" :words="words" :rtl="locale.locale === 'ar'" :label="tx('رسمة النسخة', 'Drawing of the version')" /></div>
      <div v-if="changes.length"><h3 class="mb-1 font-extrabold text-brand-navy">{{ tx('الفرق عن الشغالة دلوقتي', 'Compared with the running one') }}</h3><ul class="list-disc space-y-1 ps-5"><li v-for="(c, i) in changes" :key="i">{{ c }}</li></ul></div>
      <p v-if="open.confirmed_at && open.number !== flow.live_version" class="rounded-xl bg-slate-50 p-3 leading-6">{{ tx('لو رجعت ليها، كل بلاغ جديد يمشي عليها من دلوقتي، والماشيين يكمّلوا على نسختهم. والرسمة اللي قدامك تبقى هي دي.', 'Going back makes every new report follow it from now on; those on the way finish on theirs. The drawing becomes this one.') }}</p>
    </template>
    <ul v-else class="divide-y divide-slate-100">
      <li v-for="v in flow.versions" :key="v.number" class="flex flex-wrap items-center justify-between gap-3 py-3">
        <div><b class="text-slate-900">{{ tx('النسخة', 'Version') }} {{ v.number }}</b> <span class="chip !min-h-6 !px-2.5 !py-0.5 !text-[11px]" :class="{ 'is-on': v.number === flow.live_version }">{{ state(v) }}</span><small class="mt-0.5 block text-xs text-slate-500">{{ formatDateTime(v.confirmed_at ?? v.created_at, locale.locale) }}<template v-if="v.by"> · {{ v.by }}</template><template v-if="v.runs"> · {{ tx(`${v.runs} ماشيين عليها`, `${v.runs} on the way`) }}</template></small></div>
        <button type="button" class="btn-outline" @click="open = v">{{ tx('افتحها', 'Open') }}</button>
      </li>
    </ul>
    <Notices :error="error" />
    <template v-if="open" #footer><button type="button" class="btn-outline" @click="open = null">{{ tx('كل النسخ', 'All versions') }}</button><button v-if="open.confirmed_at && open.number !== flow.live_version" type="button" class="btn-primary" :disabled="busy" data-testid="flow-restore" @click="restore(open)">{{ tx('ارجع للنسخة دي', 'Go back to this version') }}</button></template>
  </FlowDialog>
</template>
