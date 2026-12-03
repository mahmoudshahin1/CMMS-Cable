<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { AlertTriangle, CheckCircle2, ClipboardCheck } from 'lucide-vue-next'
import { listPmReadingsForWorkOrder, listPmTemplateItems, type PmReading, type PmTemplateItem } from '../../api/pm'
import { formatDateTime } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'

const props = defineProps<{
  workOrderId: string
  pmTemplateId: string
}>()

const locale = useLocaleStore()
const t = locale.t

const items = ref<PmTemplateItem[]>([])
const readings = ref<PmReading[]>([])
const loading = ref(true)
const error = ref('')

const readingsByItem = computed(() => {
  const map = new Map<string, PmReading>()
  for (const r of readings.value) map.set(r.item_id, r)
  return map
})

const exceptionCount = computed(() => readings.value.filter((r) => r.is_exception).length)
const completedCount = computed(() => items.value.filter((i) => readingsByItem.value.has(i.id)).length)

async function load() {
  loading.value = true
  error.value = ''
  try {
    const [tplItems, woReadings] = await Promise.all([
      listPmTemplateItems(props.pmTemplateId),
      listPmReadingsForWorkOrder(props.workOrderId),
    ])
    items.value = tplItems
    readings.value = woReadings
  } catch (err) {
    error.value = err instanceof Error ? err.message : t('pm.loadFailed')
  } finally {
    loading.value = false
  }
}

function itemLabel(item: PmTemplateItem): string {
  return locale.locale === 'ar' ? item.label_ar : item.label_en
}

function formatLimit(item: PmTemplateItem): string {
  if (item.item_type !== 'numeric') return t('pm.passFail')
  const unit = item.unit ? ` ${item.unit}` : ''
  return `${item.min_value}–${item.max_value}${unit}`
}

function formatReading(item: PmTemplateItem, reading: PmReading | undefined): string {
  if (!reading) return '—'
  if (item.item_type === 'numeric') {
    const unit = item.unit ? ` ${item.unit}` : ''
    return reading.numeric_value !== null ? `${reading.numeric_value}${unit}` : '—'
  }
  if (reading.pass === true) return t('pm.pass')
  if (reading.pass === false) return t('pm.fail')
  return '—'
}

onMounted(() => void load())
watch(() => [props.workOrderId, props.pmTemplateId], () => void load())
</script>

<template>
  <section class="panel p-5">
    <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
      <h2 class="flex items-center gap-2 text-lg font-extrabold text-brand-navy">
        <span class="h-5 w-1.5 rounded-full bg-gradient-to-b from-accent to-brand"></span>
        <ClipboardCheck :size="18" class="text-brand" />
        <span>{{ t('pm.readingsTitle') }}</span>
      </h2>
      <div class="flex items-center gap-2 text-xs font-bold">
        <span class="rounded-full bg-slate-100 px-2.5 py-1 text-slate-700">
          {{ completedCount }} / {{ items.length }}
        </span>
        <span
          v-if="exceptionCount > 0"
          class="inline-flex items-center gap-1 rounded-full bg-red-100 px-2.5 py-1 text-red-700"
        >
          <AlertTriangle :size="13" />
          {{ exceptionCount }} {{ t('pm.exceptions') }}
        </span>
      </div>
    </div>

    <p v-if="loading" class="text-sm text-slate-500">{{ t('common.loading') }}</p>
    <p v-else-if="error" class="rounded-lg bg-red-50 p-3 text-sm text-red-700">{{ error }}</p>
    <p v-else-if="!items.length" class="rounded-lg border border-dashed p-5 text-center text-sm text-slate-500">
      {{ t('pm.noItems') }}
    </p>

    <div v-else class="overflow-x-auto">
      <table class="w-full min-w-[560px] text-sm">
        <thead>
          <tr class="border-b border-slate-200 text-xs font-bold text-slate-500">
            <th class="px-3 py-2 text-start">#</th>
            <th class="px-3 py-2 text-start">{{ t('pm.item') }}</th>
            <th class="px-3 py-2 text-start">{{ t('pm.limit') }}</th>
            <th class="px-3 py-2 text-start">{{ t('pm.reading') }}</th>
            <th class="px-3 py-2 text-start">{{ t('pm.status') }}</th>
            <th class="px-3 py-2 text-start">{{ t('pm.comment') }}</th>
          </tr>
        </thead>
        <tbody class="divide-y divide-slate-100">
          <tr
            v-for="(item, idx) in items"
            :key="item.id"
            :class="readingsByItem.get(item.id)?.is_exception ? 'bg-red-50/90' : ''"
          >
            <td class="px-3 py-2.5 font-mono text-xs text-slate-400">{{ idx + 1 }}</td>
            <td class="px-3 py-2.5 font-semibold text-slate-800">
              <span>{{ itemLabel(item) }}</span>
              <span v-if="item.is_required" class="ms-1 text-red-500">*</span>
            </td>
            <td class="px-3 py-2.5 font-mono text-xs text-slate-600" dir="ltr">
              {{ formatLimit(item) }}
            </td>
            <td
              class="px-3 py-2.5 font-bold"
              :class="readingsByItem.get(item.id)?.is_exception ? 'text-red-700' : 'text-slate-800'"
            >
              {{ formatReading(item, readingsByItem.get(item.id)) }}
            </td>
            <td class="px-3 py-2.5">
              <span
                v-if="readingsByItem.get(item.id)?.is_exception"
                class="inline-flex items-center gap-1 rounded-full bg-red-100 px-2.5 py-0.5 text-xs font-bold text-red-700"
              >
                <AlertTriangle :size="12" />
                {{ t('pm.exception') }}
              </span>
              <span
                v-else-if="readingsByItem.has(item.id)"
                class="inline-flex items-center gap-1 rounded-full bg-emerald-100 px-2.5 py-0.5 text-xs font-bold text-emerald-700"
              >
                <CheckCircle2 :size="12" />
                {{ t('pm.ok') }}
              </span>
              <span v-else class="text-xs text-slate-400">{{ t('pm.pending') }}</span>
            </td>
            <td class="px-3 py-2.5 text-slate-700">
              <p v-if="readingsByItem.get(item.id)?.comment" dir="auto" class="whitespace-pre-wrap text-xs leading-5">
                {{ readingsByItem.get(item.id)?.comment }}
              </p>
              <span v-else class="text-xs text-slate-400">—</span>
              <p v-if="readingsByItem.get(item.id)?.recorded_at" class="mt-0.5 text-[10px] text-slate-400">
                {{ formatDateTime(readingsByItem.get(item.id)!.recorded_at, locale.locale) }}
              </p>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
  </section>
</template>
