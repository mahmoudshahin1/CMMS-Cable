<script setup lang="ts">
defineProps<{ error?: string; notice?: string }>()
</script>
<template>
  <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm font-semibold text-red-700" role="alert">{{ error }}</p>
  <p v-if="notice" class="rounded-lg bg-emerald-50 p-3 text-sm font-semibold text-emerald-800" role="status">{{ notice }}</p>
</template>
