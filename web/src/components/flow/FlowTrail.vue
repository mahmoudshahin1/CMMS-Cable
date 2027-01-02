<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useLocaleStore } from '../../stores/locale'
import { fetchTrail, type Trail } from '../../lib/flow/mine'
import type { Subject } from '../../lib/flow/model'
import FlowQuestion from './FlowQuestion.vue'

// What the flows asked about one report. Shows nothing when nobody was asked anything.
const props = defineProps<{ subject: Subject; id: string; version?: number | string }>()
const emit = defineEmits<{ answered: [] }>()
const locale = useLocaleStore()
const trails = ref<Trail[]>([])
const asked = computed(() => trails.value.filter((t) => t.tasks.length))
async function load() {
  const id = props.id
  const found = await fetchTrail(props.subject, id).catch(() => null)
  if (found && id === props.id) trails.value = found
}
async function answered() { await load(); emit('answered') }
watch(() => [props.id, props.version], load, { immediate: true })
</script>

<template>
  <section v-if="asked.length" class="surface-card divide-y divide-slate-100" data-testid="flow-trail">
    <template v-for="t in asked" :key="t.run_id">
      <h2 class="px-4 py-3 text-sm font-extrabold text-brand-navy">{{ t.main ? (locale.locale === 'ar' ? 'الموافقات والمهام' : 'Approvals and tasks') : locale.locale === 'ar' ? t.flow_ar : t.flow_en }}</h2>
      <FlowQuestion v-for="task in t.tasks" :key="task.id" :task="task" @answered="answered" @stale="load" />
    </template>
  </section>
</template>
