<script setup lang="ts">
import { AlertTriangle, CalendarCheck2, CheckCircle2, ClipboardList } from 'lucide-vue-next'
import StatTile from '../StatTile.vue'
import type { DashboardKpis } from '../../lib/dashboard'
import { useLocaleStore } from '../../stores/locale'

defineProps<{
  kpis: DashboardKpis
}>()

const locale = useLocaleStore()
const t = (key: string) => locale.t(`dashboard.${key}`)
const num = (v: number) => Number(v ?? 0).toLocaleString(locale.locale === 'ar' ? 'ar-EG' : 'en-US')
</script>

<template>
  <div class="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4">
    <StatTile
      :label="t('kpiOpen')"
      :value="num(kpis.open_count)"
      :hint="t('kpiOpenHint')"
      tone="brand"
      :icon="ClipboardList"
    />
    <StatTile
      :label="t('kpiOverdue')"
      :value="num(kpis.overdue_count)"
      :hint="t('kpiOverdueHint')"
      :tone="kpis.overdue_count > 0 ? 'red' : 'emerald'"
      :icon="AlertTriangle"
    />
    <StatTile
      :label="t('kpiPmThisWeek')"
      :value="num(kpis.pm_this_week)"
      :hint="t('kpiPmThisWeekHint')"
      tone="amber"
      :icon="CalendarCheck2"
    />
    <StatTile
      :label="t('kpiCompletedMonth')"
      :value="num(kpis.completed_this_month)"
      :hint="t('kpiCompletedMonthHint')"
      tone="emerald"
      :icon="CheckCircle2"
    />
  </div>
</template>
