<script setup lang="ts">
import { computed, ref } from 'vue'
import { RouterLink, useRouter } from 'vue-router'
import { countMachineGroups, machineGroup, type MachineGroup } from '../../lib/dashboard'
import { box, HEIGHT, layout, SHADES } from '../../lib/plantMap'
import { departmentLabel } from '../../lib/workOrders'
import IsoIcon from '../IsoIcon.vue'
import { isoForDepartment } from '../../lib/isoLookup'
import { useConfigStore } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'

// Every machine as a block on its department's floor. Tall and red = stopped. Press one to open it.
type M = { id: string; code: string; name: string; status: string; department: string }
const props = defineProps<{ machines: readonly M[] }>()
const config = useConfigStore()
const locale = useLocaleStore()
const router = useRouter()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const NAMES: Record<MachineGroup, [string, string]> = { running: ['شغالة', 'Running'], repair: ['بتتصلح', 'Under repair'], partial: ['شغالة جزئي', 'In part'], down: ['واقفة', 'Stopped'], idle: ['مش شغالة', 'Idle'] }
const counts = computed(() => countMachineGroups(props.machines))
const legend = computed(() => (['down', 'repair', 'partial', 'idle', 'running'] as MachineGroup[]).filter((g) => !['idle', 'partial'].includes(g) || counts.value[g]))
const hovered = ref<M | null>(null)
const departments = computed(() => {
  const groups = new Map<string, M[]>()
  for (const m of props.machines) groups.set(m.department, [...(groups.get(m.department) ?? []), m])
  return [...groups].map(([code, list]) => {
    const l = layout(list.length)
    const c = countMachineGroups(list)
    return { code, name: departmentLabel(code, locale.locale), total: list.length, bad: c.down + c.repair, partial: c.partial, l,
      blocks: [...list].sort((a, b) => a.code.localeCompare(b.code, 'en', { numeric: true })).map((m, i) => { const g = machineGroup(m.status); const p = l.cell(i); return { m, g, faces: box(p.x, p.y, p.size, p.size, HEIGHT[g]) } }) }
  // A department with something stopped comes first, then the bigger ones.
  }).sort((a, b) => b.bad - a.bad || b.partial - a.partial || b.total - a.total || a.code.localeCompare(b.code))
})
const open = (m: M) => void router.push(`/machines/${encodeURIComponent(m.id)}`)
</script>

<template>
  <article class="surface-card min-w-0" data-testid="plant-map">
    <header class="flex flex-wrap items-center justify-between gap-x-6 gap-y-2 px-4 pt-4 sm:px-5">
      <h2 class="font-extrabold text-brand-navy">{{ tx('المصنع دلوقتي', 'The plant now') }}</h2>
      <ul class="flex flex-wrap gap-x-5 gap-y-1 text-sm">
        <li v-for="g in legend" :key="g"><component :is="config.can('page_plant') ? RouterLink : 'span'" :to="config.can('page_plant') ? { path: '/plant-floor', query: { status: g } } : undefined" class="flex items-center gap-2 text-slate-600 hover:text-brand"><i class="w-2.5 rounded-sm" :style="{ background: SHADES[g].left, height: `${6 + HEIGHT[g] / 2.4}px` }" aria-hidden="true" /><b class="text-lg tabular-nums text-brand-navy">{{ counts[g] }}</b>{{ tx(...NAMES[g]) }}</component></li>
      </ul>
    </header>
    <div class="floor">
      <figure v-for="d in departments" :key="d.code" class="dept" :class="{ 'is-bad': d.bad, 'is-partial': !d.bad && d.partial }" :data-department="d.code">
        <svg :viewBox="d.l.viewBox" :style="{ width: `${d.l.width}px` }" class="block h-auto max-w-full overflow-visible" role="img" :aria-label="`${d.name}: ${d.bad} ${tx('واقفة أو بتتصلح من', 'stopped or under repair of')} ${d.total}`">
          <g><polygon :points="d.l.slab.top" fill="#E4EAF2" /><polygon :points="d.l.slab.left" fill="#C3CFDD" /><polygon :points="d.l.slab.right" fill="#AAB9CB" /></g>
          <g v-for="b in d.blocks" :key="b.m.id" class="block-m" :data-group="b.g" @mouseenter="hovered = b.m" @mouseleave="hovered = null" @click="open(b.m)"><title>{{ b.m.code }} · {{ tx(...NAMES[b.g]) }}</title><polygon :points="b.faces.left" :fill="SHADES[b.g].left" /><polygon :points="b.faces.right" :fill="SHADES[b.g].right" /><polygon :points="b.faces.top" :fill="SHADES[b.g].top" /></g>
        </svg>
        <figcaption class="mt-1.5 w-full text-center"><span class="flex items-center justify-center gap-1.5"><IsoIcon :name="isoForDepartment(d.code)" :tone="d.bad ? '#C62828' : d.partial ? '#0E7490' : '#1D63C4'" :size="30" /><component :is="config.can('page_plant') ? RouterLink : 'span'" :to="config.can('page_plant') ? { path: '/plant-floor', query: { dept: d.code } } : undefined" class="block min-w-0 truncate text-sm font-bold text-brand-navy hover:underline">{{ d.name }}</component></span>
          <small v-if="hovered?.department === d.code" class="block truncate text-xs font-bold text-brand" dir="auto"><span dir="ltr">{{ hovered.code }}</span> · {{ tx(...NAMES[machineGroup(hovered.status)]) }}</small>
          <small v-else class="block text-xs" :class="d.bad ? 'font-bold text-red-700' : 'text-slate-500'">{{ d.bad ? tx(`${d.bad} من ${d.total} واقفة`, `${d.bad} of ${d.total} stopped`) : tx(`${d.total} شغالين`, `all ${d.total} running`) }}</small></figcaption>
      </figure>
    </div>
  </article>
</template>

<style scoped>
.floor { display: grid; grid-template-columns: repeat(auto-fit, minmax(158px, 1fr)); gap: .75rem; align-items: stretch; padding: .75rem 1rem 1.25rem; }
.dept { margin: 0; display: flex; min-width: 0; flex-direction: column; align-items: center; justify-content: flex-end; padding: .75rem .5rem .65rem; border-radius: 1rem; border: 1px solid #E4EAF2; background: #F8FAFD; transition: border-color .16s ease; }
.dept:hover { border-color: #0C4595; }
.dept.is-bad { border-color: #F4B8B8; background: linear-gradient(170deg, #FEECEC, #fff 75%); }
.dept.is-partial { border-color: #A8DEE6; background: linear-gradient(170deg, #E6F7F9, #fff 75%); }
.block-m { cursor: pointer; transition: transform .16s cubic-bezier(.2,.75,.25,1); }
.block-m:hover { transform: translateY(-4px); }
@media (max-width: 480px) { .floor { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
</style>
