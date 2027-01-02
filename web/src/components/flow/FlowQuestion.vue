<script setup lang="ts">
import { computed, ref } from 'vue'
import { CircleCheck, CircleX, Hourglass } from 'lucide-vue-next'
import { useSave } from '../../lib/adminUi'
import { answerTask, type Asked } from '../../lib/flow/mine'
import type { Outcome } from '../../lib/flow/model'
import { formatDateTime } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'
import Notices from '../admin/Notices.vue'

// One question of a flow: agree, refuse or done for whoever is asked; what came out of it for the others.
const props = defineProps<{ task: Asked }>()
const emit = defineEmits<{ answered: []; stale: [why: string] }>()
const locale = useLocaleStore()
const { busy, error, run, tx } = useSave()
const note = ref('')
const refusing = ref(false)
const ar = computed(() => locale.locale === 'ar')
const text = computed(() => (ar.value ? props.task.text_ar || props.task.text_en : props.task.text_en || props.task.text_ar))
const late = computed(() => props.task.status === 'waiting' && (props.task.late || Boolean(props.task.due_at && Date.parse(props.task.due_at) < Date.now())))
const needed = computed(() => props.task.note_required || refusing.value)
const when = (at: string) => formatDateTime(at, locale.locale)
async function answer(out: Outcome) {
  // A refusal says why: the box comes first.
  if (out === 'no' && !refusing.value && !note.value.trim()) { refusing.value = true; return }
  if ((out === 'no' || props.task.note_required) && !note.value.trim()) { error.value = tx('اكتب السبب الأول', 'Write the reason first'); return }
  if (await run(() => answerTask(props.task.id, out, note.value))) emit('answered')
  // Refused, or the reply was lost: what the database says now.
  else emit('stale', error.value)
}
</script>

<template>
  <div class="space-y-3 p-4" :data-testid="`question-${task.status}`">
    <div class="flex items-start gap-2.5">
      <CircleX v-if="task.answer === 'no'" :size="19" class="mt-0.5 shrink-0 text-red-600" /><CircleCheck v-else-if="task.status === 'answered'" :size="19" class="mt-0.5 shrink-0 text-emerald-600" /><Hourglass v-else :size="19" class="mt-0.5 shrink-0 text-amber-600" />
      <div class="min-w-0 space-y-0.5"><b class="block text-sm text-slate-800" dir="auto">{{ ar ? task.title_ar : task.title_en || task.title_ar }}</b>
        <p v-if="text" class="text-sm leading-6 text-slate-600" dir="auto">{{ text }}</p>
        <small v-if="task.status === 'answered'" class="block text-xs text-slate-500">{{ task.answer === 'no' ? tx('رفض', 'Refused') : task.kind === 'task' ? tx('تم', 'Done') : tx('وافق', 'Approved') }} · {{ task.by ?? tx('لوحدها بعد المهلة', 'by itself when the time ran out') }}<template v-if="task.at"> · {{ when(task.at) }}</template><span v-if="task.note" dir="auto"> · {{ task.note }}</span></small>
        <small v-else class="block text-xs" :class="late ? 'font-bold text-red-700' : 'text-slate-500'">{{ late ? tx('عدّت المهلة', 'Past its time') : tx('مستني الرد', 'Waiting for an answer') }}<template v-if="task.due_at"> · {{ tx('المهلة', 'due') }} {{ when(task.due_at) }}</template><template v-if="task.votes.length"> · {{ tx('وافق لحد دلوقتي', 'agreed so far') }}: {{ task.votes.map((v) => v.by).join(ar ? '، ' : ', ') }}</template></small></div>
    </div>
    <div v-if="task.mine" class="flex flex-wrap gap-2">
      <input v-model="note" class="form-control !min-h-11 !py-2 !text-sm sm:!w-72" maxlength="1000" dir="auto" :aria-invalid="Boolean(error)" :placeholder="refusing ? tx('ليه؟ (مطلوب)', 'Why? (required)') : needed ? tx('ملاحظة (مطلوبة)', 'Note (required)') : tx('ملاحظة', 'Note')" :aria-label="tx('ملاحظة', 'Note')" />
      <button v-if="task.answers.includes('yes') && !refusing" type="button" class="btn-blue" :disabled="busy" data-testid="answer-yes" @click="answer('yes')">{{ tx('موافق', 'Approve') }}</button>
      <button v-if="task.answers.includes('done')" type="button" class="btn-blue" :disabled="busy" data-testid="answer-done" @click="answer('done')">{{ tx('تم', 'Done') }}</button>
      <button v-if="task.answers.includes('no')" type="button" class="btn-danger" :disabled="busy" data-testid="answer-no" @click="answer('no')">{{ refusing ? tx('أكّد الرفض', 'Confirm the refusal') : tx('ارفض', 'Refuse') }}</button>
      <button v-if="refusing" type="button" class="btn-outline" @click="refusing = false; error = ''">{{ tx('رجوع', 'Back') }}</button>
    </div>
    <Notices :error="error" />
  </div>
</template>
