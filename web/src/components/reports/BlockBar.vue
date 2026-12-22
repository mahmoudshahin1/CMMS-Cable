<script setup lang="ts">
// One horizontal block of a ranking: its length is the share of the biggest row.
defineProps<{ share: number }>()
</script>

<template>
  <span class="rail" aria-hidden="true"><i v-if="share > 0" :style="{ width: `max(3px, ${Math.min(1, share) * 100}%)` }" /></span>
</template>

<style scoped>
.rail { display: block; padding: 7px 0 0; padding-inline-end: 7px; border-bottom: 1px solid #cbd5e1; }
i { position: relative; display: block; height: 16px; background: #0C4595; transition: width .45s cubic-bezier(.2,.75,.25,1); }
i::before, i::after { content: ''; position: absolute; }
i::before { inset: -7px 0 auto; height: 7px; background: #5C86BF; transform: skewX(-45deg); transform-origin: bottom; }
i::after { inset-block: 0; inset-inline-start: 100%; width: 7px; background: #082957; transform: skewY(-45deg); transform-origin: left; }
[dir='rtl'] i::before { transform: skewX(45deg); }
[dir='rtl'] i::after { transform: skewY(45deg); transform-origin: right; }
</style>
