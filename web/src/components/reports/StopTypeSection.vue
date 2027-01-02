<script setup lang="ts">
import { computed } from 'vue'
import { useConfigStore } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'
import { hoursText, mergedHours, type Period } from '../../lib/stopReport'
import { causeOf, internalCauses, internalShifts, stopCount, type StopSection } from '../../lib/stopSections'
import type { ChoiceContext } from '../../lib/stopChoices'
import { KIND_STYLE } from './kindStyle'
import StopEventList from './StopEventList.vue'

// One type of stop: how many, how long, and its own stops. Internal stops also say what they were for and on which shift.
const PREVIEW = 10
const CAUSES = 8
const props = defineProps<{ section: StopSection; period: Period; note?: string; /** The period has more stops than the page got, so none here does not mean there were none. */ limited?: boolean; /** Something was picked, so none here means none that fits it. */ narrowed?: boolean; /** Every stop; otherwise the first ten. */ full?: boolean; /** With the names, each stop says who reported it and who was on it. */ context?: ChoiceContext }>()
defineEmits<{ all: [] }>()
const config = useConfigStore()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
// Causes can be typed freely, so the rare ones share a line here; the Excel file names them all.
const causes = computed(() => {
  const all = internalCauses(props.section.events, props.period, locale.locale)
  if (all.length <= CAUSES + 1) return all
  const named = new Set(all.slice(0, CAUSES).map((c) => c.label))
  const rest = props.section.events.filter((e) => !named.has(causeOf(e, locale.locale)))
  return [...all.slice(0, CAUSES), { label: `${tx('أسباب تانية', 'Other causes')} (${all.length - CAUSES})`, count: rest.length, hours: mergedHours(rest, props.period.from, props.period.to) }]
})
const groups = computed(() => (props.section.kind !== 'internal' || !props.section.events.length ? [] : [
  { title: tx('حسب السبب', 'By cause'), list: causes.value },
  { title: tx('حسب الوردية اللي بدأ فيها', 'By the shift it began on'), list: internalShifts(props.section.events, props.period, config.shifts, locale.locale) },
]))
const folded = computed(() => !props.full && props.section.events.length > PREVIEW)
</script>

<template>
  <section class="type" :style="{ '--kind': KIND_STYLE[section.kind].color }" :aria-labelledby="`type-${section.kind}`" :data-testid="`section-${section.kind}`">
    <header class="type-head">
      <component :is="KIND_STYLE[section.kind].icon" :size="20" class="shrink-0 text-[color:var(--kind)]" aria-hidden="true" />
      <h2 :id="`type-${section.kind}`">{{ section[locale.locale] }}</h2>
      <p v-if="section.events.length"><b>{{ stopCount(section.events.length, locale.locale) }}</b> · <b>{{ hoursText(section.hours, locale.locale) }}</b></p>
      <p v-else>{{ limited ? tx('مفيش في الجزء المعروض', 'None in the part shown') : narrowed ? tx('مفيش بالاختيارات دي', 'None with these choices') : tx('مفيش في الفترة دي', 'None in this period') }}</p>
    </header>
    <p v-if="note" class="px-4 pb-3 text-xs text-amber-800">{{ note }}</p>
    <div v-if="groups.length" class="groups">
      <div v-for="g in groups" :key="g.title">
        <h3>{{ g.title }}</h3>
        <ul><li v-for="item in g.list" :key="item.label"><span dir="auto">{{ item.label }}</span><small>{{ stopCount(item.count, locale.locale) }}</small><b>{{ hoursText(item.hours, locale.locale) }}</b></li></ul>
      </div>
    </div>
    <StopEventList v-if="section.events.length" :events="folded ? section.events.slice(0, PREVIEW) : section.events" :kind="section.kind" :context="context" :before="period.from" />
    <button v-if="folded" type="button" class="more" :data-testid="`section-all-${section.kind}`" @click="$emit('all')">{{ tx(`اعرض الكل (${section.events.length})`, `Show all ${section.events.length}`) }}</button>
  </section>
</template>

<style scoped>
.type + .type { border-top: 8px solid #f1f5f9; }
.type-head { display: flex; flex-wrap: wrap; align-items: center; gap: .35rem .6rem; border-inline-start: 5px solid var(--kind); padding: .9rem 1rem; }
.type-head h2 { flex: 1; font-size: 1.05rem; font-weight: 800; color: #082957; }
.type-head p { font-size: .85rem; color: #475569; }
.type-head b { color: #082957; }
.groups { display: grid; gap: .75rem 2rem; padding: 0 1rem 1rem; }
.groups h3 { margin-bottom: .25rem; font-size: .75rem; font-weight: 700; color: #475569; }
.groups li { display: grid; grid-template-columns: minmax(0, 1fr) auto 5.5rem; align-items: baseline; gap: .75rem; border-top: 1px solid #f1f5f9; padding: .35rem 0; font-size: .84rem; color: #334155; overflow-wrap: anywhere; }
.groups small { color: #64748b; }
.groups b { text-align: end; color: #082957; }
.more { width: 100%; border-top: 1px solid #f1f5f9; padding: .8rem; font-size: .85rem; font-weight: 700; color: #1D63C4; }
.more:hover, .more:focus-visible { background: #f5f8fd; }
@media (min-width: 768px), print { .groups { grid-template-columns: 1fr 1fr; } }
@media print {
  .type + .type { border-top: 0; margin-top: 1.25rem; }
  .type-head, .groups { break-inside: avoid; break-after: avoid; }
  .type-head { padding: .4rem .6rem; }
}
</style>
