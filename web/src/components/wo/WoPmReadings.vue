<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import { AlertTriangle, Check, ClipboardCheck, X } from 'lucide-vue-next'
import { fetchChecklist, recordReading, type PmItem, type PmReading } from '../../api/pm'
import { useSave } from '../../lib/adminUi'
import { readNumber } from '../../lib/stock'
import { useLocaleStore } from '../../stores/locale'
import Notices from '../admin/Notices.vue'

// The checklist of a preventive order. Whoever does the work fills it in here,
// everyone else reads it. `count` tells the page how many required checks are left.
const props = defineProps<{ workOrderId: string; pmTemplateId: string; canRecord?: boolean }>()
const emit = defineEmits<{ left: [n: number] }>()
const locale = useLocaleStore()
const { busy, error, run, tx } = useSave()
const items = ref<PmItem[]>([])
const readings = ref<Record<string, PmReading>>({})
const loading = ref(true)
const draft = reactive<Record<string, { value: string; pass: boolean | null; comment: string }>>({})

const done = computed(() => items.value.filter((i) => readings.value[i.id]).length)
const wrong = computed(() => Object.values(readings.value).filter((r) => r.is_exception).length)
const label = (i: PmItem) => (locale.locale === 'ar' ? i.label_ar : i.label_en)

async function load() {
  const { items: list, readings: got } = await fetchChecklist(props.workOrderId, props.pmTemplateId)
  items.value = list
  readings.value = Object.fromEntries(got.map((r) => [r.item_id, r]))
  for (const i of list) {
    const r = readings.value[i.id]
    draft[i.id] = { value: r?.numeric_value?.toString() ?? '', pass: r?.pass ?? null, comment: r?.comment ?? '' }
  }
  emit('left', list.filter((i) => i.is_required && !readings.value[i.id]).length)
}
watch(() => [props.workOrderId, props.pmTemplateId], async () => { await run(load); loading.value = false }, { immediate: true })

/** Out of its limits, or not OK: needs a few words before it is saved. */
function outside(i: PmItem): boolean {
  const d = draft[i.id]!
  if (i.item_type === 'pass_fail') return d.pass === false
  const n = Number(readNumber(d.value))
  return d.value.trim() !== '' && Number.isFinite(n) && ((i.min_value !== null && n < i.min_value) || (i.max_value !== null && n > i.max_value))
}
async function save(i: PmItem) {
  const d = draft[i.id]!
  const n = i.item_type === 'numeric' ? Number(readNumber(d.value)) : null
  if (i.item_type === 'numeric' && (d.value.trim() === '' || !Number.isFinite(n))) return
  if (i.item_type === 'pass_fail' && d.pass === null) return
  if (outside(i) && !d.comment.trim()) return
  const old = readings.value[i.id]
  if (old && old.numeric_value === n && old.pass === d.pass && (old.comment ?? '') === d.comment.trim()) return
  await run(async () => { await recordReading(props.workOrderId, i.id, { number: n, pass: d.pass, comment: d.comment.trim() }); await load() })
}
function choose(i: PmItem, pass: boolean) { draft[i.id]!.pass = pass; if (pass) draft[i.id]!.comment = ''; void save(i) }
</script>

<template>
  <section class="panel p-5">
    <div class="mb-3 flex flex-wrap items-center justify-between gap-3"><h2 class="flex items-center gap-2 text-lg font-extrabold text-brand-navy"><ClipboardCheck :size="18" class="text-brand" />{{ tx('بنود الفحص', 'Checklist') }}</h2>
      <div class="flex items-center gap-2 text-xs font-bold"><span class="rounded-full bg-slate-100 px-2.5 py-1 text-slate-700">{{ done }} / {{ items.length }}</span><span v-if="wrong" class="inline-flex items-center gap-1 rounded-full bg-red-100 px-2.5 py-1 text-red-700"><AlertTriangle :size="13" />{{ wrong }} {{ tx('مش سليم', 'not OK') }}</span></div></div>
    <Notices :error="error" />
    <p v-if="loading" class="text-sm text-slate-500">{{ tx('بيحمّل…', 'Loading…') }}</p>
    <p v-else-if="!items.length" class="text-sm text-slate-500">{{ tx('الخطة دي مفيهاش بنود.', 'This plan has no checks.') }}</p>
    <ol v-else class="divide-y divide-slate-100"><li v-for="(i, n) in items" :key="i.id" class="py-3" :class="{ '-mx-5 bg-red-50/70 px-5': readings[i.id]?.is_exception }">
      <div class="flex flex-wrap items-center gap-3"><span class="w-5 text-xs font-bold text-slate-400">{{ n + 1 }}</span><p class="min-w-40 flex-1 text-sm font-semibold text-slate-800">{{ label(i) }}<span v-if="i.is_required" class="ms-1 text-red-500">*</span><small v-if="i.item_type === 'numeric'" class="ms-2 text-xs text-slate-500" dir="ltr">{{ i.min_value }}–{{ i.max_value }} {{ i.unit }}</small></p>
        <template v-if="canRecord">
          <input v-if="i.item_type === 'numeric'" v-model="draft[i.id]!.value" inputmode="decimal" class="form-control !min-h-10 !w-28 !py-2" :class="{ '!border-red-400': outside(i) }" dir="ltr" :placeholder="i.unit ?? ''" :aria-label="label(i)" @change="save(i)" />
          <span v-else class="flex gap-1.5"><button type="button" class="chip" :class="{ 'is-on': draft[i.id]!.pass === true }" :disabled="busy" @click="choose(i, true)"><Check :size="14" />{{ tx('سليم', 'OK') }}</button><button type="button" class="chip" :class="{ '!border-red-600 !bg-red-600 !text-white': draft[i.id]!.pass === false }" :disabled="busy" @click="choose(i, false)"><X :size="14" />{{ tx('مش سليم', 'Not OK') }}</button></span>
        </template>
        <b v-else class="text-sm" :class="readings[i.id]?.is_exception ? 'text-red-700' : 'text-slate-800'">{{ !readings[i.id] ? '—' : i.item_type === 'numeric' ? `${readings[i.id]!.numeric_value} ${i.unit ?? ''}` : readings[i.id]!.pass ? tx('سليم', 'OK') : tx('مش سليم', 'Not OK') }}</b>
      </div>
      <input v-if="canRecord && outside(i)" v-model="draft[i.id]!.comment" class="form-control mt-2 !min-h-10 !py-2 !text-sm" maxlength="500" :placeholder="tx('اكتب المشكلة (لازم)', 'What is wrong (required)')" @change="save(i)" />
      <p v-else-if="readings[i.id]?.comment" class="ms-8 mt-1 text-xs text-slate-600">{{ readings[i.id]!.comment }}</p>
    </li></ol>
  </section>
</template>
