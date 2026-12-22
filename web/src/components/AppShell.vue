<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { RouterLink, RouterView, useRoute, useRouter } from 'vue-router'
import { Boxes, Building2, CircleHelp, MonitorPlay, ChartColumnIncreasing, ClipboardCheck, ClipboardList, Factory, FileSpreadsheet, Gauge, Headphones, Inbox, Languages, LayoutDashboard, LogOut, SlidersHorizontal, Smartphone, Timer, UsersRound, type LucideIcon } from 'lucide-vue-next'
import { supabase } from '../api/supabase'
import { countOpenTickets } from '../api/support'
import { createLiveRefresh } from '../lib/liveRefresh'
import { startDepartmentSync, stopDepartmentSync } from '../lib/departmentSync'
import IdleLogout from './IdleLogout.vue'
import { useAuthStore } from '../stores/auth'
import { useDeptScopeStore } from '../stores/deptScope'
import { useFactoryStore } from '../stores/factory'
import { useLocaleStore } from '../stores/locale'
import { markTourDone, shouldAutoStart, startTour } from '../lib/tour'

const auth = useAuthStore()
const deptScope = useDeptScopeStore()
const factory = useFactoryStore()
const locale = useLocaleStore()
const t = locale.t
const route = useRoute()
const router = useRouter()
const logoUrl = `${import.meta.env.BASE_URL}energya-logo-white.png`
const tvUrl = `${import.meta.env.BASE_URL}tv`
const openSupportCount = ref(0)

async function refreshOpenSupport() {
  if (!auth.isAdmin) { openSupportCount.value = 0; return }
  openSupportCount.value = await countOpenTickets()
}

const supportBadgeLive = createLiveRefresh(refreshOpenSupport)
let supportBadgeChannel: ReturnType<NonNullable<typeof supabase>['channel']> | null = null

function setupSupportBadge() {
  if (supabase && supportBadgeChannel) {
    void supabase.removeChannel(supportBadgeChannel)
    supportBadgeChannel = null
  }
  if (!auth.isAdmin) { openSupportCount.value = 0; return }
  void refreshOpenSupport()
  if (supabase) {
    supportBadgeChannel = supabase
      .channel('web-support-badge')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'support_tickets' }, () => supportBadgeLive.request())
      .subscribe()
  }
}

// Guided tour: once per user on first login (on the dashboard), and on demand.
function runTour() {
  void startTour(auth.role, locale.locale, () => markTourDone(auth.user?.id))
}
async function maybeAutoStartTour() {
  if (route.path !== '/dashboard' || !shouldAutoStart(auth.user?.id)) return
  // let the dashboard render its anchors (KPI row, reliability card) first
  await new Promise((resolve) => setTimeout(resolve, 900))
  if (route.path === '/dashboard') runTour()
}

// Real connection state for the header pill: the browser must be online and the
// realtime socket (kept open by the department sync channel) must be connected.
const connected = ref(true)
let connectionTimer: ReturnType<typeof setInterval> | undefined
function checkConnection() {
  const online = typeof navigator === 'undefined' || navigator.onLine
  const socketUp = supabase ? supabase.realtime.isConnected() : true
  connected.value = online && socketUp
}

onMounted(() => {
  setupSupportBadge()
  void startDepartmentSync()
  void maybeAutoStartTour()
  window.addEventListener('online', checkConnection)
  window.addEventListener('offline', checkConnection)
  // give the socket a moment to open before the first check
  connectionTimer = setInterval(checkConnection, 5000)
})
watch(() => auth.isAdmin, () => setupSupportBadge())
onUnmounted(() => {
  window.removeEventListener('online', checkConnection)
  window.removeEventListener('offline', checkConnection)
  if (connectionTimer) clearInterval(connectionTimer)
  stopDepartmentSync()
  supportBadgeLive.dispose()
  if (supabase && supportBadgeChannel) void supabase.removeChannel(supportBadgeChannel)
})

const links = computed((): { to: string; label: string; icon: LucideIcon; badge?: number }[] => {
  const isProdEng = auth.role.toUpperCase() === 'PRODUCTION_ENGINEER'
  if (isProdEng) {
    return [
      { to: '/dashboard', label: t('nav.dashboard'), icon: LayoutDashboard },
      { to: '/plant-floor', label: t('nav.plant'), icon: Factory },
      { to: '/work-orders', label: t('nav.workOrders'), icon: ClipboardList },
      { to: '/downtime', label: t('nav.downtime'), icon: Timer },
      { to: '/analytics', label: t('nav.analytics'), icon: ChartColumnIncreasing },
      { to: '/reports/machines', label: locale.locale === 'ar' ? 'تقرير الماكينات' : 'Machine report', icon: FileSpreadsheet },
      { to: '/internal-stops', label: locale.locale === 'ar' ? 'توقفات داخلية' : 'Internal stops', icon: Timer },
      { to: '/facility', label: locale.locale === 'ar' ? 'فورك ليفت وتكييف' : 'Forklift & AC', icon: Gauge },
      { to: '/download', label: locale.locale === 'ar' ? 'تطبيق الموبايل' : 'Mobile App', icon: Smartphone },
      { to: '/support', label: t('nav.support'), icon: Headphones },
    ]
  }
  return [
    { to: '/dashboard', label: t('nav.dashboard'), icon: LayoutDashboard },
    { to: '/plant-floor', label: t('nav.plant'), icon: Factory },
    { to: '/work-orders', label: t('nav.workOrders'), icon: ClipboardList },
    { to: '/pm', label: t('nav.pm'), icon: ClipboardCheck },
    { to: '/downtime', label: t('nav.downtime'), icon: Timer },
    { to: '/spare-parts', label: t('nav.parts'), icon: Boxes },
    { to: '/analytics', label: t('nav.analytics'), icon: ChartColumnIncreasing },
    { to: '/reports/machines', label: locale.locale === 'ar' ? 'تقرير الماكينات' : 'Machine report', icon: FileSpreadsheet },
    { to: '/internal-stops', label: locale.locale === 'ar' ? 'توقفات داخلية' : 'Internal stops', icon: Timer },
    { to: '/facility', label: locale.locale === 'ar' ? 'فورك ليفت وتكييف' : 'Forklift & AC', icon: Gauge },
    { to: '/download', label: locale.locale === 'ar' ? 'تطبيق الموبايل' : 'Mobile App', icon: Smartphone },
    { to: '/support', label: t('nav.support'), icon: Headphones },
    ...(auth.isAdmin ? [
      { to: '/admin/reports', label: t('nav.adminReports'), icon: FileSpreadsheet },
      { to: '/admin/inbox', label: t('nav.adminInbox'), icon: Inbox, badge: openSupportCount.value },
      { to: '/admin/users', label: t('nav.adminUsers'), icon: UsersRound },
      { to: '/admin/factory', label: t('factory.nav'), icon: SlidersHorizontal },
    ] : []),
  ]
})
const activePage = computed(() => [...links.value].reverse().find((link) => route.path.startsWith(link.to))?.label ?? t('nav.operations'))
const initials = computed(() => auth.fullName.split(/\s+/).filter(Boolean).slice(0, 2).map((part) => part[0]).join('') || 'EC')
const today = computed(() => new Intl.DateTimeFormat(locale.locale === 'ar' ? 'ar-EG' : 'en-GB', { weekday: 'long', day: 'numeric', month: 'long', timeZone: 'Africa/Cairo' }).format(new Date()))
async function logout() { await auth.signOut(); await router.replace('/login') }
</script>

<template>
  <div class="min-h-screen lg:flex" :dir="locale.direction" :lang="locale.locale">
    <aside class="print:hidden relative z-20 w-full shrink-0 bg-brand-navy text-white lg:sticky lg:top-0 lg:flex lg:h-screen lg:w-[272px] lg:flex-col lg:overflow-y-auto">
      <div class="flex items-center justify-between gap-3 border-b border-white/10 px-4 py-3 lg:block lg:px-5 lg:pb-5 lg:pt-6">
        <RouterLink to="/dashboard" class="block rounded-xl px-1 py-1 hover:opacity-90" aria-label="Energya Cables">
          <img :src="logoUrl" alt="Energya Cables" class="h-11 w-auto max-w-[205px] object-contain lg:h-14" />
        </RouterLink>
        <div class="hidden pt-4 lg:block">
          <p class="text-sm font-extrabold text-white" dir="ltr">Energya Cable Maintenance</p>
        </div>
        <span class="inline-flex items-center gap-2 rounded-full px-2.5 py-1 text-[11px] font-semibold lg:hidden" :class="connected ? 'bg-emerald-300/15 text-emerald-100' : 'bg-red-400/20 text-red-100'"><i class="h-1.5 w-1.5 rounded-full" :class="connected ? 'bg-emerald-300' : 'bg-red-300'"></i> {{ connected ? t('nav.live') : t('plant.disconnected') }}</span>
      </div>

      <div class="px-3 pb-3 pt-3 lg:px-4 lg:pt-4">
        <nav class="flex gap-1.5 overflow-x-auto pb-1 lg:flex-col lg:gap-1 lg:overflow-visible" :aria-label="locale.locale === 'ar' ? 'التنقل الرئيسي' : 'Main navigation'">
          <RouterLink
            v-for="link in links" :key="link.to" :to="link.to"
            :data-tour="`nav-${link.to.slice(1).replace('/', '-')}`"
            class="relative flex shrink-0 items-center gap-3 rounded-lg px-3 py-2.5 text-sm text-white/70 transition-colors hover:bg-white/[0.08] hover:text-white lg:w-full"
            :class="route.path === link.to || (link.to !== '/plant-floor' && route.path.startsWith(`${link.to}/`)) ? 'bg-white/[0.12] !text-white shadow-[inset_3px_0_0_#F04E37] rtl:shadow-[inset_-3px_0_0_#F04E37]' : ''"
            active-class="!text-white"
          >
            <component :is="link.icon" :size="18" :stroke-width="1.8" class="shrink-0" />
            <span class="whitespace-nowrap font-semibold">{{ link.label }}</span>
            <span v-if="link.badge && link.badge > 0" class="ms-auto inline-flex min-w-5 items-center justify-center rounded-full bg-red-500 px-1.5 py-0.5 text-[10px] font-extrabold text-white">{{ link.badge }}</span>
          </RouterLink>
          <a :href="tvUrl" target="_blank" rel="noopener" class="relative flex shrink-0 items-center gap-3 rounded-lg px-3 py-2.5 text-sm text-white/70 transition-colors hover:bg-white/[0.08] hover:text-white lg:w-full" data-tv-link data-tour="nav-tv">
            <MonitorPlay :size="18" :stroke-width="1.8" class="shrink-0" />
            <span class="whitespace-nowrap font-semibold">{{ locale.t('tv.navLink') }}</span>
          </a>
        </nav>
      </div>

      <div class="relative hidden px-5 pb-5 pt-4 lg:mt-auto lg:block">
        <p class="px-1 text-[10px] text-white/35">Energya Cable Maintenance</p>
      </div>
    </aside>

    <div class="min-w-0 flex-1">
      <header class="print:hidden sticky top-0 z-10 flex min-h-[76px] items-center justify-between gap-4 border-b border-slate-200/80 bg-white/95 px-4 md:px-8">
        <div class="hidden min-w-0 sm:block"><div class="flex items-center gap-2 text-xs text-slate-400"><Gauge :size="14" class="text-brand" /><span>{{ t('nav.operations') }}</span><span>/</span><span class="truncate font-semibold text-slate-600">{{ activePage }}</span></div><p class="mt-1 hidden text-[11px] text-slate-400 sm:block">{{ today }}</p></div>
        <div class="flex w-full flex-wrap items-center justify-end gap-2 py-2 sm:w-auto sm:shrink-0 sm:flex-nowrap sm:gap-2.5 sm:py-0 md:gap-4">
          <!-- Factory switcher: only for users the database lets see more than one factory -->
          <label v-if="factory.isMulti" class="inline-flex h-9 items-center gap-1.5 rounded-xl border border-slate-200 ps-2.5 text-xs font-bold text-slate-700 focus-within:border-brand" data-testid="factory-switcher">
            <Building2 :size="15" class="text-brand" />
            <span class="sr-only">{{ locale.locale === 'ar' ? 'المصنع' : 'Factory' }}</span>
            <select :value="factory.selected" class="h-full rounded-xl bg-transparent pe-2 text-xs font-bold outline-none" @change="factory.select(($event.target as HTMLSelectElement).value)">
              <option value="all">{{ locale.locale === 'ar' ? 'كل المصانع' : 'All factories' }}</option>
              <option v-for="f in factory.factories" :key="f.code" :value="f.code">{{ locale.locale === 'ar' ? f.name_ar : f.name_en }}</option>
            </select>
          </label>
          <span v-else-if="factory.factories.length === 1" class="hidden h-9 items-center gap-1.5 rounded-xl bg-slate-100 px-3 text-xs font-bold text-slate-600 md:inline-flex" data-testid="factory-badge">
            <Building2 :size="15" class="text-brand" />{{ locale.locale === 'ar' ? factory.factories[0].name_ar : factory.factories[0].name_en }}
          </span>
          <button
            v-if="deptScope.isScoped"
            type="button"
            role="switch"
            data-testid="dept-scope-toggle"
            :aria-checked="deptScope.showOther"
            class="inline-flex h-9 items-center gap-2 rounded-xl border px-3 text-xs font-bold transition"
            :class="deptScope.showOther ? 'border-brand bg-brand-50 text-brand-dark' : 'border-slate-200 text-slate-600 hover:border-brand hover:bg-brand-50'"
            @click="deptScope.toggleShowOther()"
          >
            <span class="h-2 w-2 rounded-full" :class="deptScope.showOther ? 'bg-brand' : 'bg-slate-300'"></span>
            <span>{{ t('deptScope.showOther') }}</span>
          </button>
          <div class="hidden items-center gap-2 rounded-full px-3 py-1.5 text-xs font-semibold sm:flex" :class="connected ? 'bg-emerald-50 text-emerald-700' : 'bg-red-50 text-red-700'" role="status" data-testid="connection-status"><i class="h-1.5 w-1.5 rounded-full" :class="connected ? 'bg-emerald-500' : 'bg-red-500'"></i> {{ connected ? t('nav.connection') : t('plant.disconnected') }}</div>
          <button class="grid h-9 w-9 place-items-center rounded-xl border border-slate-200 text-slate-600 transition hover:border-brand hover:bg-brand-50 hover:text-brand" data-tour="tour-replay" :title="locale.t('tour.replay')" :aria-label="locale.t('tour.replay')" @click="runTour"><CircleHelp :size="16" /></button>
          <button class="inline-flex h-9 items-center gap-1.5 rounded-xl border border-slate-200 px-2.5 text-xs font-bold text-slate-700 transition hover:border-brand hover:bg-brand-50" :aria-label="locale.locale === 'ar' ? 'Switch to English' : 'التبديل إلى العربية'" @click="locale.setLocale(locale.locale === 'ar' ? 'en' : 'ar')"><Languages :size="15"/><span>{{ locale.locale === 'ar' ? 'EN' : 'عربي' }}</span></button>
          <div class="flex items-center gap-2.5 border-s border-slate-200 ps-2.5 md:ps-4">
            <div class="hidden text-start sm:block"><p class="max-w-36 truncate text-xs font-bold text-slate-800">{{ auth.fullName || t('nav.user') }}</p><p class="mt-0.5 text-[10px] text-slate-500">{{ auth.roleLabel || auth.role || t('nav.noRole') }}</p></div>
            <span class="grid h-9 w-9 place-items-center rounded-xl bg-brand text-xs font-extrabold text-white">{{ initials }}</span>
          </div>
          <button class="group inline-flex h-9 items-center gap-2 rounded-xl border border-slate-200 px-3 text-xs font-bold text-slate-600 transition hover:border-accent/40 hover:bg-accent-50 hover:text-accent-dark" @click="logout"><LogOut :size="15" /><span class="hidden sm:inline">{{ t('nav.logout') }}</span></button>
        </div>
      </header>
      <main class="mx-auto w-full max-w-[1680px] p-4 md:p-7 xl:p-9 print:max-w-none print:p-0">
        <RouterView v-slot="{ Component }"><Transition name="page" mode="out-in" appear><component :is="Component" :key="route.fullPath" /></Transition></RouterView>
      </main>
      <IdleLogout />
    </div>
  </div>
</template>
