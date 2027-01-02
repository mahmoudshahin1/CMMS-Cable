<script setup lang="ts">
import { computed } from 'vue'
import { flowApi } from '../../lib/flow/api'
import type { FlowEditor } from '../../lib/flow/editor'
import { compare, type Words } from '../../lib/flow/words'
import { useSave } from '../../lib/adminUi'
import Notices from '../admin/Notices.vue'
import FlowDialog from './FlowDialog.vue'

// Makes the version that is on trial the one every new report follows. Says first what is different.
const props = defineProps<{ editor: FlowEditor; words: Words }>()
const emit = defineEmits<{ close: []; done: [] }>()
const { busy, error, run, tx } = useSave()
const flow = computed(() => props.editor.flow.value)
const graphOf = (n: number | null) => flow.value.versions.find((v) => v.number === n)?.graph
const now = computed(() => graphOf(flow.value.trial_version))
const before = computed(() => graphOf(flow.value.live_version))
const changes = computed(() => (now.value && before.value ? compare(before.value, now.value, props.editor.subject, props.words) : []))
async function confirm() {
  const ok = await run(async () => props.editor.take(await flowApi.confirm(flow.value.id, flow.value.trial_version!)))
  if (ok) emit('done')
}
</script>
<template>
  <FlowDialog :title="tx('اعتمد الفلو', 'Confirm the flow')" @close="emit('close')">
    <p v-if="now" class="leading-6"><b>{{ tx('يبدأ لما', 'Starts when') }}</b> {{ words.start(now.start) }} ({{ words.scope(now.start) }}).<br /><b>{{ tx('وبعدها', 'Then') }}</b> {{ words.steps(now, editor.subject) }}</p>
    <div v-if="before"><h3 class="mb-1 font-extrabold text-brand-navy">{{ tx('اللي هيتغيّر عن النسخة الشغالة', 'What changes from the running version') }}</h3><ul v-if="changes.length" class="list-disc space-y-1 ps-5"><li v-for="(c, i) in changes" :key="i">{{ c }}</li></ul><p v-else>{{ tx('ولا حاجة غير أماكن الكروت.', 'Nothing but the places of the cards.') }}</p></div>
    <ul class="list-disc space-y-1.5 rounded-xl bg-slate-50 p-4 ps-8 leading-6">
      <li>{{ !flow.key ? tx('من أول دلوقتي الفلو ده هيشتغل مع كل حاجة حقيقية ينطبق عليها.', 'From now on it runs for everything real that it fits.') : tx('كل بلاغ جديد من دلوقتي هيمشي عليه، من الموبايل والويب.', 'Every new report follows it from now on, from the phone and the web.') }}</li>
      <li v-if="flow.running">{{ tx(`${flow.running} ماشيين دلوقتي هيكمّلوا على النسخة اللي بدأوا بيها.`, `${flow.running} on the way now finish on the version they started with.`) }}</li>
      <li>{{ tx('تقدر ترجع لأي نسخة قديمة من "النسخ".', 'You can go back to any earlier version from “Versions”.') }}</li>
    </ul>
    <p v-if="now?.nodes.some((n) => n.kind === 'approval' || n.kind === 'task')" class="rounded-xl bg-amber-50 p-3 leading-6 text-amber-800">{{ tx('اللي موبايله لسه على نسخة أقدم من 1.7.0 يقدر يوافق على بلاغات الصيانة بس، ومش هيقدر يرفض ولا يرد على أسئلة التوقفات والطلبات. حدّث الموبايلات الأول.', 'A phone with an app older than 1.7.0 can only agree, and only on fault reports: it cannot refuse, or answer about stops and requests. Update the phones first.') }}</p>
    <p v-if="!flow.trial_finished" class="rounded-xl bg-amber-50 p-3 font-semibold leading-6 text-amber-800">{{ tx('لسه مفيش بلاغ تجربة خلص على النسخة دي.', 'No trial report has finished on this version yet.') }}</p>
    <p v-if="flow.changed" class="rounded-xl bg-amber-50 p-3 font-semibold leading-6 text-amber-800">{{ tx('في تعديلات رسمتها بعد ما بدأت التجربة، ودي مش هتتعتمد. جدّد التجربة بيها الأول لو عايزها.', 'You changed the drawing after the trial started; that is not confirmed. Renew the trial first if you want it.') }}</p>
    <Notices :error="error" />
    <template #footer><button type="button" class="btn-outline" @click="emit('close')">{{ tx('لسه', 'Not yet') }}</button><button type="button" class="btn-primary" :disabled="busy" data-testid="flow-confirm" @click="confirm">{{ tx('اعتمد النسخة', 'Confirm version') }} {{ flow.trial_version }}</button></template>
  </FlowDialog>
</template>
