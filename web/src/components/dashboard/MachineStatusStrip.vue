<script setup lang="ts">
import { computed } from 'vue'
import { RouterLink } from 'vue-router'
import { Factory } from 'lucide-vue-next'
import { statusBuckets } from '../../lib/dashboard'
import { useLocaleStore } from '../../stores/locale'

const props = defineProps<{
  machines: readonly { status: string }[]
}>()

const locale = useLocaleStore()
const t = (key: string) => locale.t(`dashboard.${key}`)

const buckets = computed(() => statusBuckets(props.machines))
const pct = (count: number) =>
  buckets.value.total > 0 ? `${Math.round((count / buckets.value.total) * 100)}%` : '0%'
</script>

<template>
  <section class="chart-card rise-in min-w-0">
    <div class="mb-3 flex flex-wrap items-center justify-between gap-2">
      <h2 class="flex items-center gap-2 font-extrabold text-brand-navy">
        <Factory :size="17" class="text-brand" />
        <span>{{ t('machineStripTitle') }}</span>
      </h2>
      <span class="text-xs font-semibold text-slate-500">
        {{ buckets.total }} {{ t('machinesWord') }}
      </span>
    </div>

    <div class="flex h-4 w-full overflow-hidden rounded-full bg-slate-100">
      <RouterLink
        v-if="buckets.running > 0"
        to="/plant-floor?status=running"
        class="h-full bg-emerald-500 transition-all duration-500 hover:brightness-110"
        :style="{ width: pct(buckets.running) }"
        :title="`${t('running')}: ${buckets.running}`"
      />
      <RouterLink
        v-if="buckets.maintenance > 0"
        to="/plant-floor?status=underRepair"
        class="h-full bg-amber-500 transition-all duration-500 hover:brightness-110"
        :style="{ width: pct(buckets.maintenance) }"
        :title="`${t('underMaintenance')}: ${buckets.maintenance}`"
      />
      <RouterLink
        v-if="buckets.stopped > 0"
        to="/plant-floor?status=down"
        class="h-full bg-red-500 transition-all duration-500 hover:brightness-110"
        :style="{ width: pct(buckets.stopped) }"
        :title="`${t('stopped')}: ${buckets.stopped}`"
      />
    </div>

    <div class="mt-3 flex flex-wrap gap-3 text-xs font-bold">
      <RouterLink
        to="/plant-floor?status=running"
        class="inline-flex items-center gap-1.5 rounded-lg bg-emerald-50 px-2.5 py-1 text-emerald-800 hover:bg-emerald-100"
      >
        <span class="h-2.5 w-2.5 rounded-full bg-emerald-500"></span>
        <span>{{ t('running') }}: {{ buckets.running }}</span>
      </RouterLink>
      <RouterLink
        to="/plant-floor?status=underRepair"
        class="inline-flex items-center gap-1.5 rounded-lg bg-amber-50 px-2.5 py-1 text-amber-800 hover:bg-amber-100"
      >
        <span class="h-2.5 w-2.5 rounded-full bg-amber-500"></span>
        <span>{{ t('underMaintenance') }}: {{ buckets.maintenance }}</span>
      </RouterLink>
      <RouterLink
        to="/plant-floor?status=down"
        class="inline-flex items-center gap-1.5 rounded-lg bg-red-50 px-2.5 py-1 text-red-800 hover:bg-red-100"
      >
        <span class="h-2.5 w-2.5 rounded-full bg-red-500"></span>
        <span>{{ t('stopped') }}: {{ buckets.stopped }}</span>
      </RouterLink>
    </div>
  </section>
</template>
