<script setup lang="ts">
import { onMounted, onUnmounted, ref } from 'vue'
import { X } from 'lucide-vue-next'
import { useLocaleStore } from '../../stores/locale'

defineProps<{ title: string; wide?: boolean }>()
const emit = defineEmits<{ close: [] }>()
const locale = useLocaleStore()
const root = ref<HTMLElement | null>(null)
let before: Element | null = null
onMounted(() => { before = document.activeElement; root.value?.focus() })
onUnmounted(() => (before as HTMLElement | null)?.focus?.())
/** Tab stays inside the dialog. */
function tab(e: KeyboardEvent) {
  const all = [...root.value!.querySelectorAll<HTMLElement>('button, a[href], input, select, textarea, [tabindex="0"]')].filter((el) => !el.hasAttribute('disabled') && el.getClientRects().length)
  const edge = e.shiftKey ? all[0] : all.at(-1)
  if (document.activeElement !== edge && !(e.shiftKey && document.activeElement === root.value)) return
  e.preventDefault()
  ;(e.shiftKey ? all.at(-1) : all[0])?.focus()
}
</script>
<template>
  <Teleport to="body">
    <div class="flow-ui fixed inset-0 z-[110] grid place-items-center bg-slate-950/50 p-3" :dir="locale.direction" @click.self="emit('close')" @keydown.esc="emit('close')" @keydown.tab="tab">
      <section ref="root" role="dialog" aria-modal="true" tabindex="-1" :aria-label="title" class="flex max-h-[92vh] w-full flex-col overflow-hidden rounded-2xl bg-white outline-none" :class="wide ? 'max-w-3xl' : 'max-w-xl'">
        <header class="flex items-center justify-between gap-3 border-b border-slate-200 px-5 py-3"><h2 class="font-extrabold text-brand-navy">{{ title }}</h2><button type="button" class="flow-x" :aria-label="locale.locale === 'ar' ? 'إغلاق' : 'Close'" @click="emit('close')"><X :size="18" /></button></header>
        <div class="min-h-0 flex-1 space-y-4 overflow-y-auto p-5 text-sm text-slate-700"><slot /></div>
        <footer v-if="$slots.footer" class="flex flex-wrap justify-end gap-2 border-t border-slate-200 px-5 py-3"><slot name="footer" /></footer>
      </section>
    </div>
  </Teleport>
</template>
