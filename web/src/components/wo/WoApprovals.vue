<script setup lang="ts">
import { ref, watch } from 'vue'
import { CircleCheck, Hourglass } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import { formatDateTime, statusLabel } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'
import Notices from '../admin/Notices.vue'

// The extra approval steps the admin added to the order's path. Shows nothing when there are none.
type Step = { step_id: string; name_ar: string; name_en: string; before_status: string; note_required: boolean; approved_at: string | null; approved_by_name: string | null; note: string | null; can_approve: boolean }
const props = defineProps<{ orderId: string; version: number }>()
const emit = defineEmits<{ approved: [] }>()
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const steps = ref<Step[]>([])
const notes = ref<Record<string, string>>({})

async function load() {
  if (!supabase) return
  const { data } = await supabase.rpc('rpc_order_approvals', { p_wo_id: props.orderId })
  steps.value = (data ?? []) as Step[]
}
async function approve(step: Step) {
  const ok = await run(() => supabase!.rpc('rpc_approve_order_step', { p_wo_id: props.orderId, p_step_id: step.step_id, p_note: notes.value[step.step_id] ?? '' }), tx('تمت الموافقة', 'Approved'))
  if (ok) { await load(); emit('approved') }
}
watch(() => [props.orderId, props.version], load, { immediate: true })
</script>

<template>
  <section v-if="steps.length" class="surface-card divide-y divide-slate-100" data-testid="wo-approvals">
    <h2 class="px-4 py-3 text-sm font-extrabold text-brand-navy">{{ tx('موافقات مطلوبة', 'Approvals needed') }}</h2>
    <div v-for="s in steps" :key="s.step_id" class="flex flex-wrap items-center justify-between gap-3 px-4 py-3">
      <div class="flex min-w-0 items-start gap-2.5">
        <CircleCheck v-if="s.approved_at" :size="19" class="mt-0.5 shrink-0 text-emerald-600" /><Hourglass v-else :size="19" class="mt-0.5 shrink-0 text-amber-600" />
        <div class="min-w-0"><b class="block text-sm text-slate-800">{{ locale.locale === 'ar' ? s.name_ar : s.name_en }}</b>
          <small v-if="s.approved_at" class="block text-xs text-slate-500">{{ s.approved_by_name }} · {{ formatDateTime(s.approved_at, locale.locale) }}<span v-if="s.note"> · {{ s.note }}</span></small>
          <small v-else class="block text-xs text-slate-500">{{ tx('قبل', 'Before') }}: {{ statusLabel(s.before_status, locale.locale) }}</small></div>
      </div>
      <form v-if="s.can_approve" class="flex w-full gap-2 sm:w-auto" @submit.prevent="approve(s)">
        <input v-model="notes[s.step_id]" class="form-control !min-h-10 !py-2 !text-sm sm:w-56" :required="s.note_required" maxlength="1000" :placeholder="s.note_required ? tx('ملاحظة (مطلوبة)', 'Note (required)') : tx('ملاحظة', 'Note')" :aria-label="tx('ملاحظة', 'Note')" />
        <button class="btn-blue shrink-0" :disabled="busy">{{ tx('موافق', 'Approve') }}</button>
      </form>
    </div>
    <div v-if="error || notice" class="p-3"><Notices :error="error" :notice="notice" /></div>
  </section>
</template>
