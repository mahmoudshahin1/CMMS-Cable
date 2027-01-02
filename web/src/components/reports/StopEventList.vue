<script setup lang="ts">
import { computed } from 'vue'
import { RouterLink } from 'vue-router'
import { causeText, eventStatus, kindLabel, shiftText, type StopEvent, type StopKind } from '../../lib/stopReport'
import { fmtDuration } from '../../lib/machineReportStats'
import { departmentLabel, statusClass } from '../../lib/workOrders'
import { useLocaleStore } from '../../stores/locale'
import { KIND_STYLE } from './kindStyle'

// Every stop given, one line each. A breakdown opens its report, an internal stop opens its machine.
// With `kind` all of them are of that type: the type is not repeated, and internal stops have no work done.
// With `preview` the screen shows only that many; paper shows them all.
const props = defineProps<{ events: readonly StopEvent[]; kind?: StopKind; preview?: number }>()
const internal = computed(() => props.kind === 'internal')
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const when = (iso: string) => new Intl.DateTimeFormat(locale.locale === 'ar' ? 'ar-EG-u-nu-latn' : 'en-GB', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit', timeZone: 'Africa/Cairo' }).format(new Date(iso))
const link = (e: StopEvent) => (e.work_order_id ? `/work-orders/${e.work_order_id}` : `/machines/${encodeURIComponent(e.machine_id)}`)
</script>

<template>
  <div class="events" :class="{ typed: kind, internal }">
    <div class="event head" aria-hidden="true">
      <span>{{ tx('الوقت', 'Time') }}</span><span>{{ internal ? tx('الماكينة', 'Machine') : tx('الأمر / الماكينة', 'Order / machine') }}</span><span v-if="!kind">{{ tx('النوع', 'Type') }}</span><span>{{ internal ? tx('السبب', 'Cause') : tx('العطل والسبب', 'Problem and cause') }}</span><span v-if="!internal">{{ tx('اللي اتعمل', 'Work done') }}</span><span>{{ tx('المدة', 'Duration') }}</span><span>{{ tx('الحالة', 'Status') }}</span>
    </div>
    <RouterLink v-for="(e, i) in events" :key="e.event_id" :to="link(e)" class="event" :class="{ 'paper-only': preview && i >= preview }" :data-testid="`event-${e.event_id}`">
      <span class="when">{{ shiftText(e, locale.locale) ?? when(e.started_at) }}</span>
      <span class="machine"><b dir="ltr">{{ e.work_order_code ?? e.code }}</b><small>{{ departmentLabel(e.department, locale.locale) }}</small></span>
      <span v-if="!kind" class="kind"><i :style="{ background: KIND_STYLE[e.kind].color }" />{{ kindLabel(e.kind, locale.locale) }}</span>
      <span class="problem" dir="auto">{{ e.title || '—' }}<small v-if="causeText(e, locale.locale)">{{ internal ? tx('النوع', 'Type') : tx('السبب', 'Cause') }}: {{ causeText(e, locale.locale) }}</small></span>
      <span v-if="!internal" class="done" dir="auto">{{ e.action_taken || '—' }}</span>
      <b class="time">{{ fmtDuration(e.hours, locale.locale) }}</b>
      <span class="status"><em :class="e.work_order_id ? statusClass(e.status) : 'bg-slate-100 text-slate-600'">{{ eventStatus(e, locale.locale) }}</em></span>
    </RouterLink>
  </div>
</template>

<style scoped>
.event { display: grid; grid-template-columns: minmax(0, 1fr) auto; grid-template-areas: 'machine time' 'problem problem' 'kind status' 'when when'; gap: .3rem .75rem; border-top: 1px solid #f1f5f9; padding: .8rem 1rem; font-size: .84rem; color: #334155; transition: background-color .15s ease; }
a.event:hover, a.event:focus-visible { background: #f5f8fd; }
.event.head { display: none; }
.machine { grid-area: machine; display: flex; flex-wrap: wrap; align-items: baseline; gap: .1rem .5rem; }
.machine b { color: #082957; }
.when { grid-area: when; font-size: .75rem; color: #64748b; }
.kind { grid-area: kind; display: inline-flex; align-items: center; gap: .4rem; font-weight: 700; }
.kind i { width: .6rem; height: .6rem; flex-shrink: 0; border-radius: 3px; }
.problem { grid-area: problem; font-weight: 600; overflow-wrap: anywhere; }
.done { display: none; overflow-wrap: anywhere; }
.time { grid-area: time; white-space: nowrap; color: #082957; }
.status { grid-area: status; text-align: end; }
.status em { display: inline-block; border-radius: 9999px; padding: .1rem .55rem; font-size: .7rem; font-style: normal; font-weight: 700; white-space: nowrap; }
small { display: block; font-size: .75rem; font-weight: 400; color: #64748b; }
@media (min-width: 1100px), print {
  .event, .event.head { display: grid; grid-template-areas: none; grid-template-columns: 6.5rem 7rem 7.5rem minmax(0, 1.4fr) minmax(0, 1fr) 5rem 6.5rem; align-items: start; }
  .typed .event, .typed .event.head { grid-template-columns: 6.5rem 7rem minmax(0, 1.4fr) minmax(0, 1fr) 5rem 6.5rem; }
  .internal .event, .internal .event.head { grid-template-columns: 12rem 7rem minmax(0, 1fr) 5rem 6.5rem; }
  .event > * { grid-area: auto; }
  .event.head { padding-block: .55rem; background: #f8fafc; font-size: .75rem; font-weight: 700; color: #475569; }
  .done { display: block; }
  .machine { display: block; }
  .when { font-size: .8rem; }
  .status { text-align: start; }
}
@media screen { .event.paper-only { display: none; } }
@media print { .event { break-inside: avoid; padding: .35rem 0; font-size: .7rem; } }
</style>
