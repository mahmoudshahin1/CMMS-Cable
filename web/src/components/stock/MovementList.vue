<script setup lang="ts">
import { RouterLink } from 'vue-router'
import { KINDS, type Movement } from '../../lib/stock'
import { formatDateTime } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'

// The lines of the book, newest first.
defineProps<{ rows: Movement[]; names: Record<string, string>; parts?: Record<string, { code: string; name: string }> }>()
defineEmits<{ part: [id: string] }>()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
</script>

<template>
  <div class="table-scroll overflow-x-auto"><table class="w-full text-sm" :class="parts ? 'min-w-[720px]' : ''">
    <thead class="bg-slate-50 text-xs text-slate-600"><tr>
      <th class="p-3 text-start">{{ tx('الوقت', 'When') }}</th><th v-if="parts" class="p-3 text-start">{{ tx('القطعة', 'Part') }}</th><th class="p-3 text-start">{{ tx('الحركة', 'Movement') }}</th>
      <th class="p-3 text-end">{{ tx('الكمية', 'Quantity') }}</th><th class="p-3 text-end">{{ tx('الرصيد بعدها', 'Balance') }}</th><th class="p-3 text-start">{{ tx('مين وليه', 'Who and why') }}</th>
    </tr></thead>
    <tbody><tr v-for="m in rows" :key="m.id" class="border-t border-slate-100 align-top">
      <td class="whitespace-nowrap p-3 text-xs text-slate-500">{{ formatDateTime(m.created_at, locale.locale) }}</td>
      <td v-if="parts" class="p-3"><button type="button" class="text-start hover:text-brand" @click="$emit('part', m.spare_part_id)"><b class="block text-xs" dir="ltr">{{ parts[m.spare_part_id]?.code }}</b><span class="text-xs text-slate-600">{{ parts[m.spare_part_id]?.name }}</span></button></td>
      <td class="p-3"><span class="whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold" :class="KINDS[m.kind].tone">{{ tx(KINDS[m.kind].ar, KINDS[m.kind].en) }}</span></td>
      <td class="p-3 text-end font-extrabold tabular-nums" :class="m.quantity > 0 ? 'text-emerald-700' : 'text-red-700'" dir="ltr">{{ m.quantity > 0 ? '+' : '' }}{{ m.quantity }}</td>
      <td class="p-3 text-end tabular-nums" dir="ltr">{{ m.balance }}</td>
      <td class="p-3 text-xs text-slate-600">
        <b class="text-slate-800">{{ m.actor_id ? names[m.actor_id] ?? '—' : tx('السيستم', 'The system') }}</b>
        <RouterLink v-if="m.work_order_id" :to="`/work-orders/${m.work_order_id}`" class="ms-1 font-bold text-brand hover:underline" dir="ltr">{{ m.order_code }}</RouterLink>
        <span v-if="m.machine_id && !m.work_order_id" class="ms-1" dir="ltr">{{ m.machine_id }}</span>
        <span v-if="m.reference" class="block">{{ tx('إذن/فاتورة', 'Ref.') }}: {{ m.reference }}</span><span v-if="m.reason" class="block">{{ m.reason }}</span>
      </td>
    </tr></tbody>
  </table></div>
</template>
