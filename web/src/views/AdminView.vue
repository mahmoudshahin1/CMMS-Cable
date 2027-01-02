<script setup lang="ts">
import { computed, defineAsyncComponent, watch, type Component } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { LayoutGrid } from 'lucide-vue-next'
import AdminOverview from '../components/admin/AdminOverview.vue'
import { ADMIN_GROUPS, ADMIN_SECTIONS } from '../lib/adminSections'
import { useLocaleStore } from '../stores/locale'

// The one page the admin runs everything from.
const props = defineProps<{ section?: string }>()
const route = useRoute()
const router = useRouter()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const PANELS: Record<string, Component> = {
  users: defineAsyncComponent(() => import('./AdminUsersView.vue')), permissions: defineAsyncComponent(() => import('../components/admin/PermissionsPanel.vue')), teams: defineAsyncComponent(() => import('../components/admin/TeamsPanel.vue')),
  factory: defineAsyncComponent(() => import('./AdminFactoryView.vue')), pm: defineAsyncComponent(() => import('./PreventiveView.vue')), parts: defineAsyncComponent(() => import('./SparePartsView.vue')),
  orders: defineAsyncComponent(() => import('../components/admin/OrdersPanel.vue')), flows: defineAsyncComponent(() => import('../components/flow/FlowStudio.vue')), lists: defineAsyncComponent(() => import('../components/admin/ListsPanel.vue')),
  'request-kinds': defineAsyncComponent(() => import('../components/admin/FlowsPanel.vue')), attendance: defineAsyncComponent(() => import('../components/admin/AttendancePanel.vue')), whatsapp: defineAsyncComponent(() => import('../components/admin/WhatsAppPanel.vue')), mail: defineAsyncComponent(() => import('../components/admin/MailPanel.vue')),
  reports: defineAsyncComponent(() => import('./AdminReportsView.vue')), settings: defineAsyncComponent(() => import('../components/admin/SettingsPanel.vue')), inbox: defineAsyncComponent(() => import('./AdminInboxView.vue')), log: defineAsyncComponent(() => import('../components/admin/LogPanel.vue')),
}
const current = computed(() => ADMIN_SECTIONS.find((s) => s.key === props.section))
// The path of a report used to be a page of its own.
watch(() => props.section, (key) => { if (key && !PANELS[key]) void router.replace(key === 'order-flow' ? '/admin/flows' : '/admin') }, { immediate: true })
/** An open drawing takes the whole page. */
const drawing = computed(() => current.value?.key === 'flows' && Boolean(route.query.flow))
</script>

<template>
  <div :class="{ 'gap-6 xl:grid xl:grid-cols-[15rem_minmax(0,1fr)]': !drawing }">
    <nav v-if="!drawing" class="mb-5 print:hidden xl:mb-0" :aria-label="tx('أقسام صفحة الأدمن', 'Admin sections')">
      <!-- On a small screen: one list to jump from. -->
      <label class="block xl:hidden"><span class="sr-only">{{ tx('روح لـ', 'Go to') }}</span>
        <select class="form-control !font-bold" :value="section ?? ''" @change="router.push(`/admin/${($event.target as HTMLSelectElement).value}`)"><option value="">{{ tx('صفحة الأدمن', 'Admin home') }}</option><optgroup v-for="g in ADMIN_GROUPS" :key="g.en" :label="tx(g.ar, g.en)"><option v-for="s in g.sections" :key="s.key" :value="s.key">{{ tx(s.ar, s.en) }}</option></optgroup></select></label>
      <div class="sticky top-24 hidden max-h-[calc(100vh-7rem)] overflow-y-auto [scrollbar-width:none] xl:block">
        <RouterLink to="/admin" class="admin-link" :class="{ 'is-on': !current }"><LayoutGrid :size="17" />{{ tx('كل حاجة', 'Everything') }}</RouterLink>
        <div v-for="g in ADMIN_GROUPS" :key="g.en" class="mt-4"><p class="px-3 pb-1 text-xs font-extrabold text-slate-500">{{ tx(g.ar, g.en) }}</p>
          <RouterLink v-for="s in g.sections" :key="s.key" :to="`/admin/${s.key}`" class="admin-link" :class="{ 'is-on': s.key === current?.key }" :aria-current="s.key === current?.key ? 'page' : undefined"><component :is="s.icon" :size="17" class="shrink-0" />{{ tx(s.ar, s.en) }}</RouterLink></div>
      </div>
    </nav>
    <div class="min-w-0">
      <AdminOverview v-if="!current" />
      <template v-else>
        <header v-if="!drawing && !['users', 'factory', 'pm', 'parts', 'reports', 'inbox'].includes(current.key)" class="page-head"><div><h1>{{ tx(current.ar, current.en) }}</h1><p class="sub">{{ tx(current.hintAr, current.hintEn) }}</p></div></header>
        <component :is="PANELS[current.key]" :key="route.path" />
      </template>
    </div>
  </div>
</template>

<style scoped>
.admin-link { display: flex; align-items: center; gap: .6rem; border-radius: .6rem; padding: .5rem .75rem; font-size: .85rem; font-weight: 700; color: #475569; transition: background-color .15s ease, color .15s ease; }
.admin-link:hover { background: #fff; color: #0C4595; }
.admin-link.is-on { background: #0C4595; color: #fff; }
</style>
