<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import type { RealtimeChannel } from '@supabase/supabase-js'
import { ArrowDownToLine, ClipboardCheck, Download, Package, PackageCheck, PackageMinus, PackageX, Plus, ShoppingCart, TriangleAlert, Upload } from 'lucide-vue-next'
import { liveChannel, supabase } from '../api/supabase'
import Notices from '../components/admin/Notices.vue'
import StatTile from '../components/StatTile.vue'
import ImportDialog from '../components/stock/ImportDialog.vue'
import MovementList from '../components/stock/MovementList.vue'
import PartDrawer from '../components/stock/PartDrawer.vue'
import { useSave } from '../lib/adminUi'
import { createLiveRefresh } from '../lib/liveRefresh'
import { fetchNames } from '../lib/people'
import { countStock, fetchMovements, fetchStock, KINDS, lasts, level, toOrder, type Level, type Movement, type MoveKind, type Part } from '../lib/stock'
import { downloadExcel } from '../lib/stopReport'
import { useConfigStore } from '../stores/config'
import { useLocaleStore } from '../stores/locale'

// The store room: what is there, what runs out, and every movement behind it.
const locale = useLocaleStore()
const config = useConfigStore()
const { busy, error, notice, run, tx } = useSave()
const ar = computed(() => locale.locale === 'ar')
const canManage = computed(() => config.can('parts_manage'))

const parts = ref<Part[]>([])
const loading = ref(true)
const tab = ref<'parts' | 'moves'>('parts')
const search = ref('')
const show = ref<'all' | Level | 'short'>('all')
const category = ref('')
const withOff = ref(false)
const open = ref<string | null>(null)       // part id, or 'new'
const start = ref<'receive' | ''>('')
const importing = ref(false)
const counting = ref(false)
const counted = ref<Record<string, number | ''>>({})
const limit = ref(100)

const load = async () => { parts.value = await fetchStock(); loading.value = false }
const live = createLiveRefresh(() => load().catch(() => undefined))
let channel: RealtimeChannel | null = null
onMounted(async () => {
  await run(load)
  loading.value = false
  channel = liveChannel('web-stock').on('postgres_changes', { event: '*', schema: 'public', table: 'spare_parts' }, () => live.request()).subscribe()
})
onUnmounted(() => { live.dispose(); if (supabase && channel) void supabase.removeChannel(channel) })

const active = computed(() => parts.value.filter((p) => p.active))
const count = (test: (p: Part) => boolean) => active.value.filter(test).length
const tiles = computed(() => [
  { key: 'all', label: tx('كل القطع', 'All parts'), value: active.value.length, tone: 'brand', icon: Package },
  { key: 'ok', label: tx('كفاية', 'Enough'), value: count((p) => level(p) === 'ok'), tone: 'emerald', icon: PackageCheck },
  { key: 'low', label: tx('بدأت تخلص', 'Running low'), value: count((p) => level(p) === 'low'), tone: 'amber', icon: PackageMinus },
  { key: 'out', label: tx('خلصت', 'None left'), value: count((p) => level(p) === 'out'), tone: 'red', icon: PackageX },
] as const)
const categories = computed(() => [...new Set(parts.value.map((p) => p.category).filter((c): c is string => Boolean(c)))].sort())
const plain = (s: string) => s.toLowerCase().replace(/[أإآ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي')
const found = computed(() => {
  const q = plain(search.value.trim())
  const urgency = (p: Part) => (level(p) === 'out' ? 0 : level(p) === 'low' ? 1 : 2)
  return parts.value
    .filter((p) => (withOff.value || p.active) && (show.value === 'all' || (show.value === 'short' ? p.short > 0 : level(p) === show.value)) && (!category.value || p.category === category.value)
      && (!q || plain([p.code, p.name, p.category, p.location, p.supplier, p.description].filter(Boolean).join(' ')).includes(q)))
    // What needs buying first, critical parts before the rest.
    .sort((a, b) => urgency(a) - urgency(b) || Number(b.critical) - Number(a.critical) || a.code.localeCompare(b.code))
})
const short = computed(() => count((p) => p.short > 0))
const unbalanced = computed(() => parts.value.filter((p) => !p.balanced))
const toBuy = computed(() => active.value.filter((p) => level(p) !== 'ok'))
const value = computed(() => active.value.reduce((n, p) => n + p.on_hand * (p.cost ?? 0), 0))
const chosen = computed(() => (open.value && open.value !== 'new' ? parts.value.find((p) => p.id === open.value) ?? null : null))
const bar = (p: Part) => `${Math.round(Math.min(1, p.on_hand / Math.max(p.max ?? p.reorder * 2, 1)) * 100)}%`
const BAR = { ok: 'bg-emerald-500', low: 'bg-amber-500', out: 'bg-red-500' }
function pick(id: string, action: 'receive' | '' = '') { start.value = action; open.value = id }
async function changed(id: string) { await run(load); if (open.value === 'new') { start.value = 'receive'; open.value = id } }

// ---- counting ----
const differences = computed(() => Object.entries(counted.value).filter(([, v]) => v !== '').map(([id, v]) => ({ id, counted: Number(v) })))
function beginCount() { counting.value = true; counted.value = {} }
async function saveCount() {
  let text = ''
  const ok = await run(async () => {
    const r = await countStock(differences.value, tx('جرد', 'Count'))
    text = tx(`اتجرد ${r.same + r.changed} قطعة، ${r.changed} فيها فرق اتسجل`, `${r.same + r.changed} counted, ${r.changed} differences recorded`)
    await load()
  })
  if (ok) { counting.value = false; counted.value = {}; notice.value = text }
}

// ---- movements ----
const moves = ref<Movement[]>([])
const names = ref<Record<string, string>>({})
const kind = ref<MoveKind | ''>('')
const from = ref('')
const byId = computed(() => Object.fromEntries(parts.value.map((p) => [p.id, p])))
async function loadMoves() { moves.value = await fetchMovements({ kind: kind.value, from: from.value ? new Date(`${from.value}T00:00:00`).toISOString() : undefined }, 300); names.value = await fetchNames(moves.value.map((m) => m.actor_id)) }
watch([tab, kind, from], () => { if (tab.value === 'moves') void run(loadMoves) })

// ---- files ----
const HEAD = () => [tx('كود القطعة', 'Part code'), tx('الاسم', 'Name'), tx('الكمية', 'Quantity'), tx('الحد الأدنى', 'Lowest level'), tx('الحد الأقصى', 'Highest level'), tx('المكان', 'Place'), tx('النوع', 'Category'), tx('الوحدة', 'Unit'), tx('سعر الوحدة', 'Unit price'), tx('المورد', 'Supplier'), tx('مدة التوريد (يوم)', 'Delivery time (days)'), tx('الوصف', 'Description')]
const row = (p: Part) => [p.code, p.name, p.on_hand, p.reorder, p.max ?? '', p.location ?? '', p.category ?? '', p.unit, p.cost ?? '', p.supplier ?? '', p.lead_days ?? '', p.description ?? '']
const today = () => new Date().toLocaleDateString('en-CA')
const exportAll = () => run(() => downloadExcel([{ name: tx('قطع الغيار', 'Spare parts'), rows: [HEAD(), ...found.value.map(row)] }], `spare-parts-${today()}.xlsx`, ar.value))
const exportBuy = () => run(() => downloadExcel([{ name: tx('محتاجين نشتري', 'To buy'), rows: [
  [tx('كود القطعة', 'Part code'), tx('الاسم', 'Name'), tx('الموجود', 'On hand'), tx('الحد الأدنى', 'Lowest level'), tx('اطلب', 'Order'), tx('الوحدة', 'Unit'), tx('سعر الوحدة', 'Unit price'), tx('الإجمالي', 'Total'), tx('المورد', 'Supplier'), tx('مدة التوريد (يوم)', 'Delivery time (days)'), tx('حرجة', 'Critical')],
  ...toBuy.value.map((p) => [p.code, p.name, p.on_hand, p.reorder, toOrder(p), p.unit, p.cost ?? '', p.cost ? Math.round(p.cost * toOrder(p) * 100) / 100 : '', p.supplier ?? '', p.lead_days ?? '', p.critical ? tx('أيوه', 'Yes') : '']),
] }], `to-buy-${today()}.xlsx`, ar.value))
const exportMoves = () => run(() => downloadExcel([{ name: tx('حركة المخزن', 'Movements'), rows: [
  [tx('الوقت', 'When'), tx('كود القطعة', 'Part code'), tx('الاسم', 'Name'), tx('الحركة', 'Movement'), tx('الكمية', 'Quantity'), tx('الرصيد بعدها', 'Balance'), tx('البلاغ', 'Order'), tx('مين', 'Who'), tx('إذن/فاتورة', 'Ref.'), tx('السبب', 'Reason')],
  ...moves.value.map((m) => [new Date(m.created_at).toLocaleString('en-GB'), byId.value[m.spare_part_id]?.code ?? '', byId.value[m.spare_part_id]?.name ?? '', tx(KINDS[m.kind].ar, KINDS[m.kind].en), m.quantity, m.balance, m.order_code ?? '', names.value[m.actor_id ?? ''] ?? '', m.reference, m.reason]),
] }], `stock-movements-${today()}.xlsx`, ar.value))
</script>

<template>
  <section class="space-y-4">
    <header class="page-head !mb-0">
      <div><h1>{{ tx('قطع الغيار', 'Spare parts') }}</h1><p class="sub">{{ tx('كل كمية بتتغير بحركة مسجلة: مين، إمتى، وليه.', 'Every quantity changes through a recorded movement: who, when and why.') }}<template v-if="value > 0 && canManage"> · {{ tx('قيمة المخزن', 'Stock value') }} <b dir="ltr">{{ Math.round(value).toLocaleString('en') }}</b></template></p></div>
      <div class="flex flex-wrap gap-2">
        <button type="button" class="btn-outline" :disabled="busy || !parts.length" @click="exportAll"><Download :size="15" />{{ tx('نزّل Excel', 'Excel') }}</button>
        <template v-if="canManage"><button type="button" class="btn-outline" @click="importing = true"><Upload :size="15" />{{ tx('استيراد Excel', 'Import Excel') }}</button><button type="button" class="btn-outline" :disabled="!parts.length" @click="tab = 'parts'; beginCount()"><ClipboardCheck :size="15" />{{ tx('جرد', 'Count') }}</button><button type="button" class="btn-blue" @click="pick('new')"><Plus :size="15" />{{ tx('قطعة جديدة', 'New part') }}</button></template>
      </div>
    </header>
    <Notices :error="error" :notice="notice" />

    <div v-if="loading" class="space-y-3" role="status"><div v-for="i in 5" :key="i" class="skeleton h-14 rounded-xl"></div></div>
    <div v-else-if="!parts.length" class="surface-card grid place-items-center gap-3 p-10 text-center"><Package :size="34" class="text-slate-400" /><p class="text-sm font-semibold text-slate-600">{{ tx('المخزن فاضي. ابدأ بملف Excel من السيستم القديم.', 'The store is empty. Start with an Excel file from the old system.') }}</p><button v-if="canManage" type="button" class="btn-blue" @click="importing = true"><Upload :size="15" />{{ tx('استيراد Excel', 'Import Excel') }}</button></div>

    <template v-else>
      <div class="grid grid-cols-2 gap-3 lg:grid-cols-4"><StatTile v-for="t in tiles" :key="t.key" interactive :active="show === t.key" :label="t.label" :value="t.value" :tone="t.tone" :icon="t.icon" @select="tab = 'parts'; show = show === t.key ? 'all' : t.key" /></div>

      <div v-if="toBuy.length || short || unbalanced.length" class="surface-card divide-y divide-slate-100 text-sm">
        <div v-if="toBuy.length" class="flex flex-wrap items-center gap-3 px-4 py-2.5"><ShoppingCart :size="18" class="shrink-0 text-amber-700" /><span class="flex-1 font-semibold text-slate-800">{{ tx(`${toBuy.length} قطعة وصلت الحد الأدنى`, `${toBuy.length} parts reached their lowest level`) }}</span><button type="button" class="btn-outline" :disabled="busy" @click="exportBuy"><Download :size="14" />{{ tx('قايمة الشراء', 'Shopping list') }}</button></div>
        <button v-if="short" type="button" class="flex w-full items-center gap-3 px-4 py-2.5 text-start font-semibold text-red-800 hover:bg-red-50" @click="tab = 'parts'; show = 'short'"><TriangleAlert :size="18" class="shrink-0" />{{ tx(`${short} قطعة اتصرف منها أكتر من المسجل. عدّها`, `${short} parts were used more than the book had. Count them`) }}</button>
        <p v-if="unbalanced.length" class="px-4 py-2.5 font-semibold text-red-800">{{ tx(`السجل مش مطابق في: ${unbalanced.map((p) => p.code).join('، ')}. كلّم الأدمن`, `The book does not add up for: ${unbalanced.map((p) => p.code).join(', ')}. Tell the admin`) }}</p>
      </div>

      <div class="flex flex-wrap items-center gap-2">
        <button type="button" class="chip" :class="{ 'is-on': tab === 'parts' }" @click="tab = 'parts'">{{ tx('القطع', 'Parts') }}</button><button type="button" class="chip" :class="{ 'is-on': tab === 'moves' }" @click="tab = 'moves'; counting = false">{{ tx('حركة المخزن', 'Movements') }}</button>
        <template v-if="tab === 'parts'">
          <input v-model="search" type="search" class="form-control !min-h-10 !w-full !py-2 sm:!w-72" :placeholder="tx('كود، اسم، مكان، مورد…', 'Code, name, place, supplier…')" :aria-label="tx('بحث', 'Search')" />
          <select v-if="categories.length" v-model="category" class="form-control !min-h-10 !w-auto !py-2 !text-sm" :aria-label="tx('النوع', 'Category')"><option value="">{{ tx('كل الأنواع', 'All categories') }}</option><option v-for="c in categories" :key="c">{{ c }}</option></select>
          <label v-if="parts.some((p) => !p.active)" class="inline-flex items-center gap-1.5 text-xs font-bold text-slate-600"><input v-model="withOff" type="checkbox" class="h-4 w-4" />{{ tx('والمقفولة', 'Include switched off') }}</label>
          <span class="ms-auto text-xs text-slate-500">{{ found.length }} / {{ parts.length }}</span>
        </template>
        <template v-else>
          <select v-model="kind" class="form-control !min-h-10 !w-auto !py-2 !text-sm" :aria-label="tx('نوع الحركة', 'Kind')"><option value="">{{ tx('كل الحركات', 'All kinds') }}</option><option v-for="(k, key) in KINDS" :key="key" :value="key">{{ tx(k.ar, k.en) }}</option></select>
          <label class="flex items-center gap-2 text-xs font-bold text-slate-600">{{ tx('من يوم', 'From') }}<input v-model="from" type="date" class="form-control !min-h-10 !w-auto !py-2 !text-sm" /></label>
          <button type="button" class="btn-outline ms-auto" :disabled="busy || !moves.length" @click="exportMoves"><Download :size="14" />Excel</button>
        </template>
      </div>

      <div v-if="counting && tab === 'parts'" class="sticky top-2 z-10 flex flex-wrap items-center gap-3 rounded-xl border border-brand bg-brand-50 p-3 text-sm font-semibold text-brand-navy"><ClipboardCheck :size="18" />{{ tx('اكتب العدد اللي على الرف. اللي تسيبه فاضي مش هيتغير.', 'Type what is on the shelf. What you leave empty stays.') }}<span class="ms-auto flex gap-2"><button type="button" class="btn-outline" @click="counting = false">{{ tx('إلغاء', 'Cancel') }}</button><button type="button" class="btn-blue" :disabled="busy || !differences.length" @click="saveCount">{{ tx(`سجّل جرد ${differences.length}`, `Record ${differences.length}`) }}</button></span></div>

      <div v-if="tab === 'parts'" class="panel overflow-hidden">
        <p v-if="!found.length" class="p-10 text-center text-sm text-slate-500">{{ tx('مفيش قطع بالاختيار ده.', 'No parts match.') }}</p>
        <div v-else class="table-scroll overflow-x-auto"><table class="w-full min-w-[720px] text-sm">
          <thead class="bg-slate-50 text-xs text-slate-600"><tr><th class="p-3 text-start">{{ tx('القطعة', 'Part') }}</th><th class="p-3 text-start">{{ tx('المكان', 'Place') }}</th><th class="p-3 text-start">{{ tx('الموجود', 'On hand') }}</th><th class="p-3 text-start">{{ tx('يكفي', 'Lasts') }}</th><th class="p-3 text-start">{{ tx('الحد الأدنى', 'Lowest') }}</th><th class="p-3 text-start">{{ tx('اطلب', 'Order') }}</th><th v-if="canManage" class="p-3"></th></tr></thead>
          <tbody><tr v-for="p in found.slice(0, limit)" :key="p.id" class="cursor-pointer border-t border-slate-100" :class="{ 'opacity-50': !p.active }" @click="counting || pick(p.id)">
            <td class="p-3"><button type="button" class="text-start" @click.stop="pick(p.id)"><b class="block text-xs text-slate-500" dir="ltr">{{ p.code }}</b><span class="font-bold text-slate-900">{{ p.name }}</span></button><span v-if="p.critical" class="ms-2 rounded-full bg-red-50 px-2 py-0.5 text-[10px] font-bold text-red-700">{{ tx('حرجة', 'Critical') }}</span><span v-if="p.short > 0" class="ms-2 rounded-full bg-amber-100 px-2 py-0.5 text-[10px] font-bold text-amber-900">{{ tx('محتاجة جرد', 'Count it') }}</span></td>
            <td class="p-3 text-slate-600">{{ p.location || '—' }}</td>
            <td class="p-3" @click.stop="counting || pick(p.id)"><input v-if="counting" v-model.number="counted[p.id]" type="number" min="0" step="any" class="form-control !min-h-9 !w-24 !py-1 !text-sm" dir="ltr" :placeholder="String(p.on_hand)" :aria-label="`${tx('العدد', 'Counted')} ${p.code}`" /><template v-else><b class="text-base tabular-nums" :class="{ ok: 'text-slate-900', low: 'text-amber-700', out: 'text-red-700' }[level(p)]">{{ p.on_hand }}</b><span class="relative mt-1 block h-1.5 w-24 overflow-hidden rounded-full bg-slate-100" aria-hidden="true"><span class="block h-full rounded-full" :class="BAR[level(p)]" :style="{ width: bar(p) }"></span></span></template></td>
            <td class="p-3 tabular-nums text-slate-700">{{ lasts(p.days_left, ar) }}</td><td class="p-3 tabular-nums text-slate-700">{{ p.reorder || '—' }}</td>
            <td class="p-3 font-extrabold tabular-nums text-amber-800">{{ level(p) === 'ok' ? '' : toOrder(p) }}</td>
            <td v-if="canManage" class="p-2 text-end"><button type="button" class="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 text-xs font-bold text-brand hover:border-brand" @click.stop="pick(p.id, 'receive')"><ArrowDownToLine :size="14" />{{ tx('وارد', 'Receive') }}</button></td>
          </tr></tbody></table></div>
        <button v-if="found.length > limit" type="button" class="w-full border-t border-slate-100 p-3 text-sm font-bold text-brand hover:bg-slate-50" @click="limit += 200">{{ tx(`باقي ${found.length - limit} قطعة`, `${found.length - limit} more`) }}</button>
      </div>
      <div v-else class="panel overflow-hidden"><p v-if="!moves.length" class="p-10 text-center text-sm text-slate-500">{{ busy ? tx('بيحمّل…', 'Loading…') : tx('مفيش حركة.', 'No movements.') }}</p><MovementList v-else :rows="moves" :names="names" :parts="byId" @part="pick($event)" /></div>
    </template>

    <PartDrawer v-if="open" :part="chosen" :can-manage="canManage" :start="start" @close="open = null" @changed="changed" />
    <ImportDialog v-if="importing" :empty="!parts.length" @close="importing = false" @done="(text) => { importing = false; void run(load, text) }" />
  </section>
</template>
