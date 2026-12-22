<script setup lang="ts">
import { computed, reactive, ref } from 'vue'
import { Package, Plus, Undo2, X } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import { readNumber } from '../../lib/stock'
import { safeRandomUUID } from '../../lib/uuid'
import { formatDateTime } from '../../lib/workOrders'
import { useConfigStore } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'
import Notices from '../admin/Notices.vue'

// Parts used on one order. Whoever repairs takes from the store here and gives back what was not used.
export type OrderPart = { id: string; part_code: string | null; part_name: string; quantity: number; returned_quantity: number; unit_cost: number | null; added_by: string | null; occurred_at: string | null; received_at: string | null }
type Item = { id: string; part_code: string; name: string; unit: string; quantity_on_hand: number }
const props = defineProps<{ orderId: string; parts: OrderPart[]; canAdd: boolean; canReturn: boolean; nameOf: (id: string | null) => string }>()
const emit = defineEmits<{ changed: [] }>()
const locale = useLocaleStore()
const config = useConfigStore()
const { busy, error, notice, run, tx } = useSave()
const catalog = ref<Item[] | null>(null)
const form = reactive({ open: false, search: '', item: null as Item | null, quantity: '1' })
const back = reactive({ id: '', quantity: '', note: '' })
const db = () => { if (!supabase) throw new Error('Supabase is not configured'); return supabase }

async function open() {
  Object.assign(form, { open: true, search: '', item: null, quantity: '1' })
  if (!catalog.value) await run(async () => {
    const { data, error: e } = await db().from('spare_parts').select('id, part_code, name, unit, quantity_on_hand').eq('is_active', true).order('name')
    if (e) throw e
    catalog.value = (data as Item[]).map((p) => ({ ...p, quantity_on_hand: Number(p.quantity_on_hand) }))
  })
}
const found = computed(() => { const q = form.search.trim().toLowerCase(); return (catalog.value ?? []).filter((p) => !q || `${p.part_code} ${p.name}`.toLowerCase().includes(q)).slice(0, 8) })
const wanted = computed(() => Number(readNumber(form.quantity)))
const tooMany = computed(() => Boolean(form.item && wanted.value > form.item.quantity_on_hand))
async function add() {
  const item = form.item
  if (!item || !(wanted.value > 0)) return
  const ok = await run(() => db().rpc('rpc_add_work_order_part', { p_command_id: safeRandomUUID(), p_wo_id: props.orderId, p_part_id: safeRandomUUID(), p_spare_part_id: item.id, p_part_code: item.part_code, p_part_name: item.name, p_quantity: wanted.value, p_unit_cost: null }), tx('القطعة اتصرفت', 'Part taken'))
  if (ok) { form.open = false; catalog.value = null; emit('changed') }
}
const left = (p: OrderPart) => Number(p.quantity) - Number(p.returned_quantity ?? 0)
async function giveBack(p: OrderPart) {
  if (await run(() => db().rpc('rpc_return_order_part', { p_order_part_id: p.id, p_quantity: Number(readNumber(back.quantity)), p_note: back.note.trim() }), tx('رجعت المخزن', 'Returned to the store'))) { back.id = ''; catalog.value = null; emit('changed') }
}
</script>

<template>
  <section class="panel p-5">
    <div class="mb-3 flex items-center justify-between gap-3"><h2 class="flex items-center gap-2 text-lg font-extrabold text-brand-navy"><Package :size="18" class="text-brand" />{{ tx('قطع الغيار', 'Parts used') }}</h2><button v-if="canAdd && !form.open" type="button" class="btn-outline" @click="open"><Plus :size="14" />{{ tx('صرف قطعة', 'Take a part') }}</button></div>
    <Notices :error="error" :notice="notice" />
    <form v-if="form.open" class="mb-4 space-y-3 rounded-xl bg-slate-50 p-3" @submit.prevent="add">
      <div v-if="form.item" class="flex items-center justify-between gap-2"><p class="min-w-0 text-sm font-bold text-slate-900"><span class="code-plate me-1.5">{{ form.item.part_code }}</span>{{ form.item.name }}<small class="block text-xs font-semibold" :class="tooMany ? 'text-red-700' : 'text-slate-600'">{{ tx('في المخزن', 'in the store') }}: {{ form.item.quantity_on_hand }}</small></p><button type="button" class="grid h-9 w-9 place-items-center rounded-lg hover:bg-slate-200" :aria-label="tx('غيّر القطعة', 'Change')" @click="form.item = null"><X :size="16" /></button></div>
      <template v-else><input v-model="form.search" class="form-control !min-h-10 !py-2" :placeholder="tx('دوّر بالكود أو الاسم', 'Search by code or name')" autofocus /><ul class="max-h-60 divide-y divide-slate-200 overflow-auto"><li v-for="p in found" :key="p.id"><button type="button" class="flex w-full items-center justify-between gap-2 px-1 py-2 text-start text-sm hover:bg-white" @click="form.item = p"><span class="min-w-0"><span class="code-plate me-1.5">{{ p.part_code }}</span>{{ p.name }}</span><b class="shrink-0 text-xs" :class="p.quantity_on_hand > 0 ? 'text-slate-600' : 'text-red-700'">{{ p.quantity_on_hand > 0 ? p.quantity_on_hand : tx('خلصت', 'none') }}</b></button></li><li v-if="catalog && !found.length" class="py-3 text-center text-xs text-slate-500">{{ tx('مفيش قطعة بالاسم ده', 'No part found') }}</li></ul></template>
      <div class="flex items-end gap-2"><label v-if="form.item" class="text-xs font-bold text-slate-600">{{ tx('الكمية', 'Quantity') }}<input v-model="form.quantity" inputmode="decimal" dir="ltr" class="form-control mt-1 !min-h-10 !w-24 !py-2" /></label><button v-if="form.item" class="btn-blue !min-h-10" :disabled="busy || !(wanted > 0)">{{ tx('صرف', 'Take') }}</button><button type="button" class="btn-outline !min-h-10" @click="form.open = false">{{ tx('إلغاء', 'Cancel') }}</button></div>
    </form>
    <p v-if="!parts.length && !form.open" class="text-sm text-slate-500">{{ tx('مفيش قطع اتصرفت.', 'No parts were used.') }}</p>
    <ul class="divide-y divide-slate-100"><li v-for="p in parts" :key="p.id" class="py-3 first:pt-0 last:pb-0">
      <div class="flex items-start justify-between gap-3"><div class="min-w-0"><p class="font-semibold text-slate-900">{{ p.part_name }}</p><p class="mt-1 text-xs text-slate-500"><span v-if="p.part_code" class="code-plate me-1.5">{{ p.part_code }}</span>{{ nameOf(p.added_by) }} · {{ formatDateTime(p.occurred_at || p.received_at, locale.locale) }}</p><p v-if="Number(p.returned_quantity) > 0" class="mt-1 text-xs font-bold text-emerald-700">{{ tx('رجع', 'Returned') }} {{ Number(p.returned_quantity) }}</p></div>
        <div class="flex shrink-0 items-center gap-1.5"><b class="rounded-full bg-brand-50 px-2.5 py-1 text-xs text-brand">× {{ Number(p.quantity) }}</b><button v-if="(canReturn || config.can('parts_manage')) && left(p) > 0 && back.id !== p.id" type="button" class="btn-outline !px-2.5" :title="tx('رجّع للمخزن', 'Return to the store')" :aria-label="tx('رجّع للمخزن', 'Return to the store')" @click="Object.assign(back, { id: p.id, quantity: String(left(p)), note: '' })"><Undo2 :size="14" /></button></div></div>
      <form v-if="back.id === p.id" class="mt-2 flex flex-wrap items-end gap-2 rounded-xl bg-slate-50 p-3" @submit.prevent="giveBack(p)"><label class="text-xs font-bold text-slate-600">{{ tx('يرجع كام', 'How many') }}<input v-model="back.quantity" inputmode="decimal" dir="ltr" class="form-control mt-1 !min-h-10 !w-24 !py-2" /></label><label class="min-w-32 flex-1 text-xs font-bold text-slate-600">{{ tx('ملاحظة', 'Note') }}<input v-model="back.note" maxlength="300" class="form-control mt-1 !min-h-10 !py-2" /></label><button class="btn-blue !min-h-10" :disabled="busy">{{ tx('رجّع', 'Return') }}</button><button type="button" class="btn-outline !min-h-10" @click="back.id = ''">{{ tx('إلغاء', 'Cancel') }}</button></form>
    </li></ul>
  </section>
</template>
