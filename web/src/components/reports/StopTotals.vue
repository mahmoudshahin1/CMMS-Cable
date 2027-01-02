<script setup lang="ts">
import { computed } from 'vue'
import { hoursText, STOP_KINDS, type StopKind } from '../../lib/stopReport'
import { choiceTitle, NOBODY, totalsColumns, totalsNote, type ChoiceKey, type GroupKey, type StopGroupRow } from '../../lib/stopChoices'
import { useLocaleStore } from '../../stores/locale'

// The chosen stops added up by machine, shift, operator or maintenance person. A name narrows the report to it.
const props = defineProps<{ by: GroupKey; rows: readonly StopGroupRow[]; kinds: readonly StopKind[]; /** Other choices than the machine and the type hold too. */ narrowed?: boolean; /** The period has more stops than the page got. */ limited?: boolean }>()
defineEmits<{ pick: [key: ChoiceKey, value: string] }>()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const columns = computed(() => totalsColumns(props.by, STOP_KINDS.map((k) => k.key).filter((k) => props.kinds.includes(k) || props.rows.some((r) => r.kinds[k])), locale.locale, props.rows.some((r) => r.unknown)))
const note = computed(() => [props.narrowed ? tx('الأرقام دي للي اخترته فوق بس.', 'These numbers cover only what you picked above.') : '', totalsNote(props.by, locale.locale)].filter(Boolean).join(' '))
function text(row: StopGroupRow, c: (typeof columns.value)[number]): string {
  const value = c.value(row)
  return value === null ? '—' : c.hours ? hoursText(value, locale.locale) : String(value)
}
/** On a narrow screen the columns that do not fit stand in words under the name. */
const inWords = (row: StopGroupRow) => columns.value.filter((c) => !c.main && c.value(row)).map((c) => `${c.title}: ${text(row, c)}`).join(' · ')
</script>

<template>
  <div>
    <p v-if="note" class="px-4 pt-3 text-xs text-slate-500">{{ note }}</p>
    <p v-if="!rows.length" class="px-5 py-12 text-center text-sm text-slate-500">{{ limited ? tx('مفيش في الجزء المعروض من التوقفات.', 'None in the part of the stops shown.') : by === 'person' ? tx('مفيش حد من الصيانة على التوقفات دي.', 'Nobody from maintenance was on these stops.') : tx('مفيش توقفات بالاختيارات دي.', 'No stops with these choices.') }}</p>
    <table v-else class="totals" :data-testid="`totals-${by}`">
      <thead><tr><th scope="col">{{ by === 'shift' ? tx('الوردية', 'Shift') : choiceTitle(by, locale.locale) }}</th><th v-for="c in columns" :key="c.title" scope="col" :class="{ main: c.main }">{{ c.title }}</th></tr></thead>
      <tbody>
        <tr v-for="row in rows" :key="row.value" :data-testid="`total-${row.value}`">
          <th scope="row"><button v-if="by !== 'shift'" type="button" :title="tx('وريني توقفاته', 'Show the stops')" @click="$emit('pick', by, row.value)"><span dir="auto" :class="{ 'font-normal text-slate-500': row.value === NOBODY }">{{ row.label }}</span></button><template v-else>{{ row.label }}</template><small>{{ inWords(row) }}</small></th>
          <td v-for="c in columns" :key="c.title" :class="{ main: c.main, zero: !c.value(row) }"><button v-if="c.opens && c.value(row)" type="button" :title="tx('وريني التوقفات دي', 'Show these stops')" @click="$emit('pick', c.opens, row.value)">{{ text(row, c) }}</button><template v-else>{{ text(row, c) }}</template></td>
        </tr>
      </tbody>
    </table>
  </div>
</template>

<style scoped>
.totals { width: 100%; border-collapse: collapse; font-size: .84rem; }
.totals th, .totals td { border-top: 1px solid #f1f5f9; padding: .65rem 1rem; text-align: start; vertical-align: top; }
.totals thead th { border-top: 0; font-size: .75rem; font-weight: 700; color: #475569; }
.totals tbody tr:hover { background: #f5f8fd; }
.totals button { min-height: 28px; text-align: start; font-weight: 800; color: #1D63C4; overflow-wrap: anywhere; }
.totals button:hover { text-decoration: underline; }
.totals td { font-variant-numeric: tabular-nums; color: #0a2540; }
.totals td.main { white-space: nowrap; font-weight: 800; color: #082957; }
.totals td.zero { color: #94a3b8; font-weight: 400; }
.totals small { display: block; font-size: .75rem; font-weight: 400; color: #64748b; }
@media screen and (max-width: 767px) { .totals th:not(:first-child):not(.main), .totals td:not(.main) { display: none; } }
@media (min-width: 768px), print { .totals small { display: none; } }
@media print { .totals { font-size: .7rem; } .totals th, .totals td { padding: .35rem .25rem; } .totals tr { break-inside: avoid; } }
</style>
