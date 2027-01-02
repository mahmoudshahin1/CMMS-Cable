<script setup lang="ts">
import { computed, ref } from 'vue'
import { Search, X } from 'lucide-vue-next'
import type { Option } from '../../lib/flow/words'

// People by name: the chosen ones as chips, and a search that adds to them.
const model = defineModel<string[]>({ required: true })
const props = defineProps<{ options: Option[]; tx: (ar: string, en: string) => string }>()
const query = ref('')
const found = computed(() => { const q = query.value.trim().toLowerCase(); return q ? props.options.filter((p) => !model.value.includes(p.value) && p.label.toLowerCase().includes(q)).slice(0, 8) : [] })
const nameOf = (id: string) => props.options.find((p) => p.value === id)?.label ?? props.tx('حساب واقف', 'switched off')
function pick(id: string) { model.value = [...model.value, id]; query.value = '' }
</script>
<template>
  <div class="space-y-2">
    <div v-if="model.length" class="flex flex-wrap gap-1.5"><button v-for="p in model" :key="p" type="button" class="chip is-on !px-3 !py-1" :aria-label="`${tx('شيل', 'Remove')} ${nameOf(p)}`" @click="model = model.filter((x) => x !== p)">{{ nameOf(p) }}<X :size="13" /></button></div>
    <label class="relative block"><Search :size="15" class="absolute start-3 top-3 text-slate-400" /><span class="sr-only">{{ tx('دوّر بالاسم', 'Search by name') }}</span><input v-model="query" type="search" class="form-control !min-h-10 !bg-white !py-1.5 !ps-9 !text-sm" :placeholder="tx('دوّر بالاسم', 'Search by name')" @keydown.enter.prevent="found[0] && pick(found[0].value)" /></label>
    <ul v-if="found.length" class="divide-y divide-slate-100 rounded-lg border border-slate-200 bg-white"><li v-for="p in found" :key="p.value"><button type="button" class="w-full px-3 py-2 text-start text-sm font-semibold hover:bg-slate-50" @click="pick(p.value)">{{ p.label }}</button></li></ul>
  </div>
</template>
