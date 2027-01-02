<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, useId } from 'vue'
import { ChevronDown, Search } from 'lucide-vue-next'
import { useLocaleStore } from '../../stores/locale'
import { searchable, wordsOf, type Option } from '../../lib/stopChoices'

// One choice of the report: a button that opens its list, with a search in it. Any number of lines can be ticked.
const props = defineProps<{ title: string; options: readonly Option[]; modelValue: readonly string[]; name: string }>()
const emit = defineEmits<{ 'update:modelValue': [value: string[]] }>()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const id = useId()
const open = ref(false)
const query = ref('')
const root = ref<HTMLElement>()
const button = ref<HTMLButtonElement>()
const field = ref<HTMLInputElement>()
const list = ref<HTMLElement>()
/** The list is wider than its button: at the far side of the page it opens the other way. */
const flipped = ref(false)
const shown = computed(() => { const words = wordsOf(query.value); return props.options.filter((o) => { const text = searchable(o.label); return words.every((w) => text.includes(w)) }) })
const chosen = computed(() => props.options.filter((o) => props.modelValue.includes(o.value)).map((o) => o.label))
const summary = computed(() => (!chosen.value.length ? tx('الكل', 'All') : chosen.value.length === 1 ? chosen.value[0]! : tx(`${chosen.value.length} مختارين`, `${chosen.value.length} picked`)))

async function toggle() {
  open.value = !open.value
  query.value = ''
  flipped.value = false
  await nextTick()
  const box = list.value?.getBoundingClientRect()
  if (box) flipped.value = box.left < 8 || box.right > document.documentElement.clientWidth - 8
  if (open.value) (field.value ?? root.value?.querySelector<HTMLElement>('input'))?.focus()
}
function close(back = false) {
  open.value = false
  if (back) button.value?.focus()
}
function tick(value: string) {
  emit('update:modelValue', props.modelValue.includes(value) ? props.modelValue.filter((v) => v !== value) : [...props.modelValue, value])
}
const outside = (e: Event) => { if (open.value && !root.value?.contains(e.target as Node)) close() }
onMounted(() => { document.addEventListener('pointerdown', outside); document.addEventListener('focusin', outside) })
onBeforeUnmount(() => { document.removeEventListener('pointerdown', outside); document.removeEventListener('focusin', outside) })
</script>

<template>
  <div ref="root" class="picker" @keydown.esc.stop="close(true)">
    <span :id="`${id}-t`" class="title">{{ title }}</span>
    <button :id="`${id}-b`" ref="button" type="button" class="form-control face" :class="{ on: modelValue.length }" :aria-expanded="open" :aria-controls="`${id}-l`" :aria-labelledby="`${id}-t ${id}-b`" :data-testid="`choice-${name}`" @click="toggle">
      <span class="truncate" dir="auto">{{ summary }}</span><ChevronDown :size="16" class="shrink-0 text-slate-400" aria-hidden="true" />
    </button>
    <div v-if="open" :id="`${id}-l`" ref="list" class="list" :class="{ flipped }" role="group" :aria-labelledby="`${id}-t`">
      <label v-if="options.length > 6" class="find"><Search :size="15" class="shrink-0 text-slate-400" aria-hidden="true" /><input ref="field" v-model="query" type="search" autocomplete="off" :placeholder="tx('ابحث', 'Search')" :aria-label="tx(`ابحث في ${title}`, `Search ${title}`)" :data-testid="`find-${name}`" /></label>
      <div class="lines">
        <label v-for="o in shown" :key="o.value" class="line" :class="{ none: !o.count }"><input type="checkbox" :checked="modelValue.includes(o.value)" :data-testid="`pick-${name}-${o.value}`" @change="tick(o.value)" /><span dir="auto">{{ o.label }}</span><b>{{ o.count }}</b></label>
        <p v-if="!shown.length" class="p-3 text-center text-sm text-slate-500">{{ tx('مفيش حاجة بالاسم ده.', 'Nothing by that name.') }}</p>
      </div>
      <div class="foot">
        <button type="button" class="chip" :disabled="!modelValue.length" @click="emit('update:modelValue', [])">{{ tx('الكل', 'All') }}</button>
        <button type="button" class="btn-blue" @click="close(true)">{{ tx('تمام', 'Done') }}</button>
      </div>
    </div>
  </div>
</template>

<style scoped>
.picker { position: relative; display: grid; min-width: 0; gap: .3rem; align-content: end; }
.title { font-size: .75rem; font-weight: 700; color: #475569; }
.face { display: flex; min-height: 44px; align-items: center; justify-content: space-between; gap: .5rem; padding-block: .45rem; text-align: start; cursor: pointer; }
.face.on { border-color: #0C4595; background: #f5f8fd; font-weight: 800; color: #082957; }
.list { position: absolute; z-index: 30; top: calc(100% + .3rem); inset-inline-start: 0; width: max(100%, min(20rem, calc(100vw - 3rem))); border: 1px solid #cbd5e1; border-radius: .8rem; background: #fff; box-shadow: 0 12px 30px rgb(8 41 87 / .18); }
.list.flipped { inset-inline: auto 0; }
.find { display: flex; align-items: center; gap: .5rem; border-bottom: 1px solid #e2e8f0; padding: .6rem .8rem; }
.find input { width: 100%; min-height: 28px; background: none; font-size: 1rem; outline: 0; }
.find:focus-within { box-shadow: inset 0 -2px #0C4595; }
.lines { max-height: 16rem; overflow-y: auto; overscroll-behavior: contain; padding: .25rem 0; }
.line { display: grid; grid-template-columns: auto minmax(0, 1fr) auto; align-items: center; gap: .65rem; min-height: 42px; cursor: pointer; padding: .3rem .8rem; font-size: .85rem; font-weight: 600; color: #0a2540; overflow-wrap: anywhere; }
.line:hover, .line:focus-within { background: #f5f8fd; }
.line input { width: 1.1rem; height: 1.1rem; accent-color: #0C4595; }
.line b { font-size: .78rem; font-variant-numeric: tabular-nums; color: #64748b; }
.line.none span { color: #64748b; font-weight: 500; }
.foot { display: flex; justify-content: space-between; border-top: 1px solid #e2e8f0; padding: .5rem .8rem; }
.chip:disabled { opacity: .5; cursor: default; }
</style>
