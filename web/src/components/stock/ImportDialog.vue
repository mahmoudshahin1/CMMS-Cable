<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { Download, FileSpreadsheet, X } from 'lucide-vue-next'
import { friendlyError, useSave } from '../../lib/adminUi'
import { FIELDS, importStock, readSheet, sheetRows, type ImportCheck, type QuantityMeaning, type Sheet } from '../../lib/stock'
import { downloadExcel } from '../../lib/stopReport'
import { useLocaleStore } from '../../stores/locale'
import Notices from '../admin/Notices.vue'

// From a file to the store room: pick it, see exactly what will change, press once.
const props = defineProps<{ empty: boolean }>()
const emit = defineEmits<{ close: []; done: [text: string] }>()
const locale = useLocaleStore()
const { busy, error, run, tx } = useSave()
const ar = computed(() => locale.locale === 'ar')
const input = ref<HTMLInputElement | null>(null)
const file = ref('')
const sheet = ref<Sheet | null>(null)
const map = ref<Sheet['map']>({})
const meaning = ref<QuantityMeaning>(props.empty ? 'opening' : 'count')
const note = ref('')
const check = ref<ImportCheck | null>(null)
const columns = ref(false)
const over = ref(false)

const MEANING: [QuantityMeaning, string, string, string, string][] = [
  ['opening', 'أول رصيد', 'First stock', 'أول مرة تدخل المخزن. القطع اللي ليها حركة كميتها مش هتتغير.', 'Loading the store for the first time. Parts with a history keep their quantity.'],
  ['count', 'جرد', 'A count', 'الكمية اللي في الملف هي اللي على الرف. أي فرق هيتسجل.', 'The file says what is really there. Differences are recorded.'],
  ['receive', 'توريد', 'A delivery', 'الكمية تتضاف على الموجود.', 'Quantities are added to what is there.'],
  ['keep', 'من غير كميات', 'No quantities', 'حدّث الأسماء والأماكن والحدود بس.', 'Only names, places and levels.'],
]
const ERRORS: Record<string, [string, string]> = {
  code: ['مفيش كود', 'no code'], name: ['قطعة جديدة من غير اسم', 'new part without a name'], duplicate: ['الكود مكرر في الملف', 'code twice in the file'], quantity: ['الكمية مش رقم', 'quantity is not a number'],
  reorder: ['الحد الأدنى مش رقم', 'lowest level is not a number'], max: ['الحد الأقصى مش رقم', 'highest level is not a number'], cost: ['السعر مش رقم', 'price is not a number'], lead_days: ['مدة التوريد مش رقم', 'delivery time is not a number'], long: ['الكود أو الاسم طويل زيادة', 'code or name is too long'],
}
const rows = computed(() => (sheet.value ? sheetRows(sheet.value, map.value) : []))
const lines = computed(() => (check.value?.rows ?? []).map((r) => ({ ...r, at: rows.value[r.row - 1]?.row ?? r.row })))
const wrong = computed(() => lines.value.filter((r) => r.errors.length))
const moving = computed(() => lines.value.filter((r) => r.change !== 0))
const missing = computed(() => sheet.value !== null && (map.value.code === undefined || (map.value.name === undefined && props.empty)))

async function pick(f: File | undefined) {
  if (!f) return
  error.value = ''
  check.value = null
  await run(async () => {
    const XLSX = await import('xlsx')
    const book = XLSX.read(await f.arrayBuffer(), { type: 'array' })
    const first = book.Sheets[book.SheetNames[0] ?? '']
    const all = first ? XLSX.utils.sheet_to_json<unknown[]>(first, { header: 1, defval: '', raw: true }) : []
    if (!all.length) throw new Error(tx('الملف فاضي', 'The file is empty'))
    if (all.length > 5015) throw new Error(tx('الملف أكبر من 5000 صف. قسّمه.', 'More than 5000 rows. Split the file.'))
    sheet.value = readSheet(all)
    map.value = { ...sheet.value.map }
    file.value = f.name
    columns.value = missing.value
  })
}
let asked = 0
watch([map, meaning, sheet], async () => {
  check.value = null
  if (!sheet.value || missing.value || !rows.value.length) return
  const mine = ++asked
  try {
    const answer = await importStock(rows.value.map((r) => r.data), meaning.value, '', true)
    if (mine === asked) check.value = answer
  } catch (e) { error.value = friendlyError(e, ar.value) }
}, { deep: true })

async function apply() {
  const bad = new Set(wrong.value.map((r) => r.row))
  const good = rows.value.filter((_, i) => !bad.has(i + 1)).map((r) => r.data)
  let done: ImportCheck | null = null
  if (await run(async () => { done = await importStock(good, meaning.value, note.value || file.value, false) }) && done) {
    const d = done as ImportCheck
    emit('done', tx(`اتسجل: ${d.new} قطعة جديدة، ${d.updated} اتحدثت، ${d.moved} كمية اتغيرت`, `Done: ${d.new} new, ${d.updated} updated, ${d.moved} quantities changed`))
  }
}
const template = () => run(() => downloadExcel([
  { name: tx('قطع الغيار', 'Spare parts'), rows: [FIELDS.map((f) => tx(f.ar, f.en)), ['BRG-6205', tx('رولمان بلي 6205', 'Bearing 6205'), 10, 4, 20, 'A-01-3', tx('رولمان بلي', 'Bearings'), 'piece', 185, tx('اسم المورد', 'Supplier'), 14, '']] },
  { name: tx('شرح', 'Help'), rows: [[tx('العمود', 'Column'), tx('معناه', 'Meaning')], [tx('كود القطعة', 'Part code'), tx('لازم، ومش بيتكرر', 'Required, never twice')], [tx('الاسم', 'Name'), tx('لازم للقطع الجديدة', 'Required for new parts')], [tx('باقي الأعمدة', 'Other columns'), tx('اختيارية. الخانة الفاضية مش بتمسح القديم', 'Optional. An empty cell never erases a value')]] },
], 'spare-parts-template.xlsx', ar.value))
</script>

<template>
  <Teleport to="body">
  <div :dir="locale.direction" class="fixed inset-0 z-50 grid place-items-center bg-slate-950/50 p-3" @click.self="emit('close')" @keydown.esc="emit('close')">
    <div class="flex max-h-[94vh] w-full max-w-3xl flex-col rounded-2xl bg-white shadow-2xl" role="dialog" aria-modal="true" :aria-label="tx('استيراد من Excel', 'Import from Excel')">
      <header class="flex items-center justify-between border-b border-slate-200 px-5 py-4"><h2 class="text-lg font-extrabold text-brand-navy">{{ tx('استيراد من Excel', 'Import from Excel') }}</h2><button type="button" class="rounded-lg p-1.5 text-slate-500 hover:bg-slate-100" :aria-label="tx('قفل', 'Close')" @click="emit('close')"><X :size="20" /></button></header>
      <div class="flex-1 space-y-4 overflow-y-auto p-5">
        <button type="button" class="grid w-full place-items-center gap-2 rounded-xl border-2 border-dashed p-6 text-center transition" :class="over ? 'border-brand bg-brand-50' : 'border-slate-300 hover:border-brand'" @click="input?.click()" @dragover.prevent="over = true" @dragleave="over = false" @drop.prevent="over = false; pick($event.dataTransfer?.files[0])">
          <FileSpreadsheet :size="30" class="text-brand" /><b class="text-sm text-brand-navy">{{ file || tx('اختار ملف Excel أو اسحبه هنا', 'Choose an Excel file or drop it here') }}</b>
          <small class="text-xs text-slate-500">{{ sheet ? tx(`${rows.length} صف. اضغط عشان تغيّر الملف`, `${rows.length} rows. Press to change the file`) : tx('الأعمدة بتتعرف لوحدها، من أي سيستم', 'Columns are recognised by name, from any system') }}</small>
        </button>
        <input ref="input" type="file" accept=".xlsx,.xls,.csv" class="hidden" @change="pick(($event.target as HTMLInputElement).files?.[0]); ($event.target as HTMLInputElement).value = ''" />
        <button v-if="!sheet" type="button" class="inline-flex items-center gap-1.5 text-xs font-bold text-brand hover:underline" @click="template"><Download :size="14" />{{ tx('نزّل ملف جاهز تملاه', 'Download a ready file to fill in') }}</button>

        <template v-if="sheet">
          <fieldset><legend class="mb-2 text-sm font-extrabold text-brand-navy">{{ tx('الكمية اللي في الملف يعني إيه؟', 'What does the quantity in the file mean?') }}</legend>
            <div class="grid gap-2 sm:grid-cols-2"><label v-for="[v, a, e, ha, he] in MEANING" :key="v" class="flex cursor-pointer gap-2 rounded-xl border p-3" :class="meaning === v ? 'border-brand bg-brand-50' : 'border-slate-200'"><input v-model="meaning" type="radio" :value="v" class="mt-1" /><span><b class="block text-sm text-slate-900">{{ tx(a, e) }}</b><small class="text-xs leading-5 text-slate-600">{{ tx(ha, he) }}</small></span></label></div></fieldset>
          <div class="rounded-xl border border-slate-200">
            <button type="button" class="flex w-full items-center justify-between p-3 text-sm font-bold" :class="missing ? 'text-red-700' : 'text-slate-700'" :aria-expanded="columns" @click="columns = !columns">{{ missing ? tx('حدد عمود الكود والاسم', 'Choose the code and name columns') : tx(`الأعمدة: ${Object.keys(map).length} اتعرفوا`, `Columns: ${Object.keys(map).length} recognised`) }}<span class="text-xs text-brand">{{ columns ? tx('إخفاء', 'Hide') : tx('راجعها', 'Review') }}</span></button>
            <div v-if="columns" class="grid gap-2 border-t border-slate-100 p-3 sm:grid-cols-3"><label v-for="f in FIELDS" :key="f.key" class="text-xs font-bold text-slate-600">{{ tx(f.ar, f.en) }}<select class="form-control mt-1 !min-h-9 !py-1.5 !text-xs" :value="map[f.key] ?? ''" @change="map = { ...map, [f.key]: ($event.target as HTMLSelectElement).value === '' ? undefined : Number(($event.target as HTMLSelectElement).value) }"><option value="">—</option><option v-for="(h, i) in sheet.heads" :key="i" :value="i">{{ h || `${tx('عمود', 'Column')} ${i + 1}` }}</option></select></label></div>
          </div>

          <section v-if="check" class="space-y-3">
            <div class="grid grid-cols-2 gap-2 text-center sm:grid-cols-4"><p v-for="[n, l, c] in ([[check.new, tx('جديدة', 'New'), 'text-emerald-700'], [check.updated, tx('موجودة', 'Existing'), 'text-brand-navy'], [check.moved, tx('كميتها هتتغير', 'Quantities change'), 'text-amber-700'], [check.bad, tx('فيها غلط', 'With a mistake'), check.bad ? 'text-red-700' : 'text-slate-400']] as const)" :key="l" class="rounded-xl bg-slate-50 p-3"><b class="block text-2xl font-extrabold tabular-nums" :class="c">{{ n }}</b><small class="text-xs font-semibold text-slate-600">{{ l }}</small></p></div>
            <div v-if="wrong.length" class="rounded-xl border border-red-200 bg-red-50 p-3 text-xs text-red-800"><b>{{ tx('الصفوف دي مش هتدخل. صلّحها في الملف لو محتاجها:', 'These rows will be left out. Correct the file if you need them:') }}</b><ul class="mt-1 max-h-32 overflow-y-auto"><li v-for="r in wrong.slice(0, 50)" :key="r.row">{{ tx('صف', 'Row') }} {{ r.at }} <b dir="ltr">{{ r.code }}</b>: {{ r.errors.map((e) => tx(...(ERRORS[e] ?? [e, e]))).join(tx('، ', ', ')) }}</li></ul></div>
            <div v-if="moving.length" class="max-h-56 overflow-y-auto rounded-xl border border-slate-200"><table class="w-full text-xs"><thead class="sticky top-0 bg-slate-50 text-slate-600"><tr><th class="p-2 text-start">{{ tx('القطعة', 'Part') }}</th><th class="p-2 text-end">{{ tx('دلوقتي', 'Now') }}</th><th class="p-2 text-end">{{ tx('التغيير', 'Change') }}</th><th class="p-2 text-end">{{ tx('هتبقى', 'Will be') }}</th></tr></thead><tbody><tr v-for="r in moving.slice(0, 200)" :key="r.row" class="border-t border-slate-100"><td class="p-2"><b dir="ltr">{{ r.code }}</b> <span class="text-slate-600">{{ r.name }}</span></td><td class="p-2 text-end tabular-nums">{{ r.have ?? 0 }}</td><td class="p-2 text-end font-bold tabular-nums" :class="r.change > 0 ? 'text-emerald-700' : 'text-red-700'" dir="ltr">{{ r.change > 0 ? '+' : '' }}{{ r.change }}</td><td class="p-2 text-end font-bold tabular-nums">{{ (r.have ?? 0) + r.change }}</td></tr></tbody></table></div>
            <label class="block text-xs font-bold text-slate-600">{{ tx('ملاحظة تتسجل مع الحركة', 'A note kept with the movements') }}<input v-model="note" maxlength="300" class="form-control mt-1 !min-h-10 !py-2" :placeholder="file" /></label>
          </section>
          <p v-else-if="!missing && !error" class="text-sm text-slate-500">{{ tx('بيراجع الملف…', 'Checking the file…') }}</p>
        </template>
        <Notices :error="error" />
      </div>
      <footer v-if="check" class="border-t border-slate-200 p-4"><button type="button" class="btn-blue w-full justify-center !py-3 !text-sm" :disabled="busy || check.new + check.updated === 0" @click="apply">{{ busy ? tx('بيسجل…', 'Saving…') : tx(`سجّل ${check.new + check.updated} قطعة`, `Save ${check.new + check.updated} parts`) }}</button></footer>
    </div>
  </div>
  </Teleport>
</template>
