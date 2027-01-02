<script setup lang="ts">
import { computed, ref } from 'vue'
import { flowApi } from '../../lib/flow/api'
import type { FlowEditor } from '../../lib/flow/editor'
import { stageOf } from '../../lib/flow/model'
import type { Choices } from '../../lib/flow/words'
import { useSave } from '../../lib/adminUi'
import { useConfigStore } from '../../stores/config'
import Notices from '../admin/Notices.vue'
import FlowDialog from './FlowDialog.vue'
import FlowPeople from './FlowPeople.vue'

// Puts the drawing on the trial machine. Real reports are not touched.
const props = defineProps<{ editor: FlowEditor; choices: Choices }>()
const emit = defineEmits<{ close: []; done: [only: boolean] }>()
const { busy, error, run, tx } = useSave()
const now = { ...props.editor.flow.value.trial, only: Boolean(props.editor.flow.value.trial_version) && !props.editor.flow.value.changed }   // only = the trial runs; just its people change
const department = ref(now.machine?.department ?? props.choices.departments[0]?.value ?? '')
const testers = ref([...now.testers])
// The apps offer the test by the confirmed flow, so a trial that switches it is not seen in full.
const testDiffers = computed(() => props.editor.flow.value.key === 'maintenance' && Boolean(stageOf(props.editor.graph.value, 'verified')) !== (useConfigStore().orderFlow.test_run !== 'off'))
async function start() {
  const ok = await run(async () => {
    if (!now.only && !(await props.editor.settled())) throw new Error(props.editor.error.value || tx('الرسمة متحفظتش', 'The drawing was not saved'))
    if (department.value !== now.machine?.department || testers.value.join() !== now.testers.join()) await flowApi.setupTrial(department.value, testers.value)
    const { id, draft_at } = props.editor.flow.value
    props.editor.take(await (now.only ? flowApi.open(id) : flowApi.trial(id, draft_at)))
    if (props.editor.state.value === 'elsewhere') throw new Error(props.editor.error.value)
  })
  if (ok) emit('done', now.only)
}
</script>
<template>
  <FlowDialog :title="now.only ? tx('مين بيجرّب', 'Who is trying it') : tx('ابدأ التجربة', 'Start the trial')" @close="emit('close')">
    <ul v-if="!now.only" class="list-disc space-y-1.5 ps-5 leading-6">
      <li>{{ tx('الفلو هيشتغل على "ماكينة التجربة" بس. البلاغات الحقيقية ماشية زي ما هي.', 'The flow runs on the “trial machine” only. Real reports go on as they are.') }}</li>
      <li>{{ tx('الأدمن واللي تختارهم هنا بس هما اللي بيشوفوا الماكينة دي، من الموبايل والويب، والإشعارات بتروحلهم هما بس.', 'Only the admins and the people you choose here see that machine, on the phone and the web, and only they get its notices.') }}</li>
      <li>{{ tx('بلاغات التجربة مش بتدخل في أي تقرير، ومفيش واتساب منها.', 'Trial reports are in no report and send no WhatsApp.') }}</li>
      <li>{{ tx('لما تطمن، ارجع ودوس "اعتمد".', 'When you are happy with it, come back and press “Confirm”.') }}</li>
    </ul>
    <label class="block font-bold">{{ tx('ماكينة التجربة في قسم', 'The trial machine is in') }}<select v-model="department" class="form-control mt-1 !min-h-11 !py-2"><option v-for="d in choices.departments" :key="d.value" :value="d.value">{{ d.label }}</option></select><small class="mt-1 block text-xs font-normal text-slate-500">{{ tx('عشان مشرفين ومهندس القسم ده يبقوا هما المعنيين بالبلاغ.', 'So that this department’s supervisors and engineer are the ones concerned.') }}</small></label>
    <div><p class="mb-1.5 font-bold">{{ tx('مين هيجرب معاك؟', 'Who tries it with you?') }}</p><FlowPeople v-model="testers" :options="choices.people" :tx="tx" /><small class="mt-1 block text-xs text-slate-500">{{ tx('اختار حد من كل دور في الفلو: اللي يبلّغ، اللي يصلّح، واللي يوافق.', 'Choose somebody for each part: who reports, who repairs, who approves.') }}</small></div>
    <p v-if="testDiffers" class="rounded-xl bg-amber-50 p-3 text-xs font-semibold leading-5 text-amber-800">{{ tx('خطوة "الإنتاج جرّب" في الفلو ده غير الفلو المعتمد. زرار التجربة في الموبايل بيمشي على المعتمد، فالخطوة دي مش هتبان كاملة غير بعد الاعتماد.', 'The “Tested by production” step differs from the confirmed flow. The phone shows its button by the confirmed one, so this step is complete only after you confirm.') }}</p>
    <Notices :error="error" />
    <template #footer><button type="button" class="btn-outline" @click="emit('close')">{{ tx('رجوع', 'Back') }}</button><button type="button" class="btn-blue" :disabled="busy || !department" data-testid="trial-start" @click="start">{{ now.only ? tx('احفظ', 'Save') : tx('ابدأ التجربة', 'Start the trial') }}</button></template>
  </FlowDialog>
</template>
