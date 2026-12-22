<script setup lang="ts">
import { computed, reactive, watch } from 'vue'
import { RouterLink } from 'vue-router'
import { CalendarDays, Play } from 'lucide-vue-next'
import type { Plan, ScheduleLine } from '../../api/pm'
import { isoForDepartment } from '../../lib/isoLookup'
import { dayDiff, dueText, missingParts } from '../../lib/pmPlans'
import { departmentLabel, statusClass, statusLabel } from '../../lib/workOrders'
import { useConfigStore } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'
import IsoIcon from '../IsoIcon.vue'

// One machine under one plan: when it is due, its order, and the two things a planner does with it.
const props = defineProps<{ line: ScheduleLine; plan?: Plan; today: string; canPlan: boolean; busy: boolean; newDate?: string }>()
const emit = defineEmits<{ now: []; move: [date: string, reason: string] }>()
const locale = useLocaleStore()
const config = useConfigStore()
const ar = computed(() => locale.locale === 'ar')
const tx = (a: string, e: string) => (ar.value ? a : e)
const form = reactive({ open: false, date: '', reason: '' })
watch(() => [props.line.due, props.newDate], () => { form.reason = ''; form.open = Boolean(props.newDate); form.date = props.newDate ?? (props.line.due < props.today ? props.today : props.line.due) }, { immediate: true })
const late = computed(() => props.line.due < props.today)
const hoursOnly = computed(() => !props.plan?.every_count)
const missing = computed(() => (dayDiff(props.today, props.line.due) <= 30 || props.line.order ? missingParts(props.plan) : []))
const dayText = (d: string) => new Date(`${d}T12:00:00Z`).toLocaleDateString(ar.value ? 'ar-EG-u-nu-latn' : 'en-GB', { weekday: 'short', day: 'numeric', month: 'short', timeZone: 'UTC' })
/** When the order will appear by itself. */
const comes = computed(() => {
  if (hoursOnly.value) return tx('هيتعمل لوحده لما الساعات تكمل', 'made by itself when the hours are reached')
  const d = dayDiff(props.today, props.line.due) - (props.plan?.lead_days ?? 0)
  return d <= 0 ? tx('الأمر هيتعمل لوحده خلال ساعة', 'the order is made within the hour') : tx(`الأمر هيتعمل لوحده بعد ${d} يوم`, `the order is made in ${d} days`)
})
</script>

<template>
  <div>
    <div class="flex flex-wrap items-center gap-x-4 gap-y-2">
      <IsoIcon :name="isoForDepartment(line.department)" :tone="late && !hoursOnly ? '#F04E37' : '#1D63C4'" :size="40" />
      <div class="min-w-44 flex-1"><RouterLink :to="`/machines/${line.machine}`" class="code-plate hover:opacity-90">{{ line.code }}</RouterLink><span class="ms-2 text-sm font-semibold text-slate-800">{{ ar ? plan?.name_ar : plan?.name_en }}</span><small class="mt-0.5 block text-xs text-slate-500">{{ departmentLabel(line.department, locale.locale) }}<template v-if="line.done_at"> · {{ tx('آخر مرة', 'last') }} {{ dayText(line.done_at.slice(0, 10)) }}</template></small></div>
      <div class="text-sm"><template v-if="!hoursOnly"><b :class="late ? 'text-red-700' : 'text-slate-900'">{{ dueText(line.due, today, ar) }}</b><small class="ms-1 text-xs text-slate-500">{{ dayText(line.due) }}</small></template><small v-if="line.run_hours !== null" class="block text-xs font-semibold text-slate-600"><span dir="ltr">{{ line.run_hours }} / {{ plan?.run_hours }}</span> {{ tx('ساعة تشغيل', 'running hours') }}</small></div>
      <div class="min-w-40 text-xs"><RouterLink v-if="line.order" :to="`/work-orders/${line.order}`" class="inline-flex items-center gap-1.5 font-bold text-brand hover:underline"><span dir="ltr">{{ line.order_code }}</span><span class="rounded-full px-2 py-0.5" :class="statusClass(line.order_status)">{{ statusLabel(line.order_status, locale.locale) }}</span></RouterLink><small v-if="line.technician" class="block text-slate-600">{{ line.technician }}</small><span v-if="!line.order" class="text-slate-500">{{ comes }}</span></div>
      <component :is="config.can('page_parts') ? RouterLink : 'span'" v-if="missing.length" :to="config.can('page_parts') ? '/spare-parts' : undefined" class="rounded-full bg-red-50 px-2.5 py-1 text-xs font-bold text-red-700">{{ tx('ناقص قطع', 'Parts missing') }}: {{ missing.map((p) => p.code).join('، ') }}</component>
      <div v-if="canPlan" class="flex gap-1"><button v-if="!line.order" type="button" class="btn-outline" :disabled="busy" @click="emit('now')"><Play :size="14" />{{ tx('اعمله دلوقتي', 'Now') }}</button><button v-if="!hoursOnly" type="button" class="btn-outline" :aria-expanded="form.open" @click="form.open = !form.open"><CalendarDays :size="14" />{{ tx('غيّر الميعاد', 'Move') }}</button></div>
    </div>
    <form v-if="form.open && canPlan" class="mt-3 flex flex-wrap items-end gap-2 rounded-xl bg-slate-50 p-3" @submit.prevent="emit('move', form.date, form.reason)"><label class="text-xs font-bold text-slate-600">{{ tx('الميعاد الجديد', 'New date') }}<input v-model="form.date" type="date" :min="today" required class="form-control mt-1 !min-h-10 !py-2" /></label><label class="min-w-48 flex-1 text-xs font-bold text-slate-600">{{ tx('السبب', 'Reason') }}<input v-model="form.reason" required maxlength="300" class="form-control mt-1 !min-h-10 !py-2" /></label><button class="btn-blue !min-h-10" :disabled="busy">{{ tx('حفظ', 'Save') }}</button></form>
  </div>
</template>
