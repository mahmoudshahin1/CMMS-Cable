<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { RouterLink, RouterView, useRoute, useRouter } from 'vue-router'
import { Boxes, CircleHelp, MonitorPlay, ChartColumnIncreasing, ClipboardCheck, ClipboardList, Factory, FileSpreadsheet, Gauge, Headphones, Inbox, Languages, LayoutDashboard, LogOut, Smartphone, Sparkles, Timer, UsersRound, ZapOff, type LucideIcon } from 'lucide-vue-next'
import { supabase } from '../api/supabase'
import { countOpenTickets } from '../api/support'
import { createLiveRefresh } from '../lib/liveRefresh'
import { useAuthStore } from '../stores/auth'
import { useDeptScopeStore } from '../stores/deptScope'
import { useLocaleStore } from '../stores/locale'
import { motionMode, toggleMotion } from '../lib/motion'
import { markTourDone, shouldAutoStart, startTour } from '../lib/tour'

const auth = useAuthStore()
const deptScope = useDeptScopeStore()
const locale = useLocaleStore()
const t = locale.t
const route = useRoute()
const router = useRouter()
const logoUrl = `${import.meta.env.BASE_URL}energya-logo.png`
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

onMounted(() => {
  setupSupportBadge()
  void maybeAutoStartTour()
})
watch(() => auth.isAdmin, () => setupSupportBadge())
onUnmounted(() => {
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
    { to: '/download', label: locale.locale === 'ar' ? 'تطبيق الموبايل' : 'Mobile App', icon: Smartphone },
    { to: '/support', label: t('nav.support'), icon: Headphones },
    ...(auth.isAdmin ? [
      { to: '/admin/reports', label: t('nav.adminReports'), icon: FileSpreadsheet },
      { to: '/admin/inbox', label: t('nav.adminInbox'), icon: Inbox, badge: openSupportCount.value },
      { to: '/admin/users', label: t('nav.adminUsers'), icon: UsersRound },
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
    <aside class="print:hidden relative z-20 w-full shrink-0 overflow-hidden bg-brand-navy text-white lg:sticky lg:top-0 lg:flex lg:h-screen lg:w-[272px] lg:flex-col lg:overflow-y-auto">
      <div class="pointer-events-none absolute -right-20 -top-16 h-56 w-56 rounded-full bg-brand/40 blur-3xl"></div>
      <div class="pointer-events-none absolute -left-16 bottom-24 h-56 w-56 rounded-full bg-accent/25 blur-3xl"></div>
      <div class="pointer-events-none absolute inset-x-0 top-0 h-[2px] cable-flow opacity-70"></div>

      <div class="relative flex items-center justify-between gap-3 border-b border-white/10 px-4 py-3 lg:block lg:px-5 lg:pb-6 lg:pt-6">
        <RouterLink to="/dashboard" class="block rounded-2xl bg-white px-4 py-3 shadow-brand transition duration-300 hover:-translate-y-0.5 hover:shadow-xl" aria-label="Energya Cables">
          <img :src="logoUrl" alt="Energya Cables" class="mx-auto h-12 w-full max-w-[205px] object-contain" />
        </RouterLink>
        <div class="hidden pt-4 lg:block">
          <p class="text-xs font-semibold uppercase tracking-[0.18em] text-accent-light">Cable Ops</p>
          <h1 class="mt-1 text-lg font-bold">{{ t('nav.operations') }}</h1>
          <p class="mt-1 text-xs text-white/50">{{ locale.locale === 'ar' ? 'متابعة المصنع والصيانة' : 'Factory and maintenance overview' }}</p>
        </div>
        <span class="inline-flex items-center gap-2 rounded-full border border-emerald-300/20 bg-emerald-300/10 px-2.5 py-1 text-[11px] text-emerald-100 lg:hidden"><i class="h-1.5 w-1.5 animate-pulse rounded-full bg-emerald-300"></i> {{ t('nav.live') }}</span>
      </div>

      <div class="relative px-3 pb-3 pt-3 lg:px-4 lg:pt-6">
        <p class="mb-2 hidden px-3 text-[10px] font-bold uppercase tracking-[0.2em] text-white/40 lg:block">{{ t('nav.workspace') }}</p>
        <nav class="flex gap-1.5 overflow-x-auto pb-1 lg:flex-col lg:gap-1 lg:overflow-visible" :aria-label="locale.locale === 'ar' ? 'التنقل الرئيسي' : 'Main navigation'">
          <RouterLink
            v-for="link in links" :key="link.to" :to="link.to"
            :data-tour="`nav-${link.to.slice(1).replace('/', '-')}`"
            class="group relative flex shrink-0 items-center gap-3 overflow-hidden rounded-xl px-3 py-2.5 text-sm text-white/65 transition duration-200 hover:bg-white/[0.08] hover:text-white lg:w-full"
            active-class="!text-white"
          >
            <span v-if="route.path === link.to || (link.to !== '/plant-floor' && route.path.startsWith(`${link.to}/`))" class="absolute inset-0 -z-10 rounded-xl bg-gradient-to-r from-accent to-accent-dark shadow-accent"></span>
            <component :is="link.icon" :size="18" :stroke-width="1.8" class="shrink-0 transition-transform duration-200 group-hover:scale-110" />
            <span class="whitespace-nowrap font-semibold">{{ link.label }}</span>
            <span v-if="link.badge && link.badge > 0" class="ms-auto inline-flex min-w-5 items-center justify-center rounded-full bg-red-500 px-1.5 py-0.5 text-[10px] font-extrabold text-white">{{ link.badge }}</span>
            <span v-else-if="route.path === link.to || (link.to !== '/plant-floor' && route.path.startsWith(`${link.to}/`))" class="ms-auto hidden h-1.5 w-1.5 animate-pulse rounded-full bg-white lg:block"></span>
          </RouterLink>
          <a :href="tvUrl" target="_blank" rel="noopener" class="group relative flex shrink-0 items-center gap-3 overflow-hidden rounded-xl px-3 py-2.5 text-sm text-white/65 transition duration-200 hover:bg-white/[0.08] hover:text-white lg:w-full" data-tv-link data-tour="nav-tv">
            <MonitorPlay :size="18" :stroke-width="1.8" class="shrink-0 transition-transform duration-200 group-hover:scale-110" />
            <span class="whitespace-nowrap font-semibold">{{ locale.t('tv.navLink') }}</span>
          </a>
        </nav>
      </div>

      <div class="relative hidden px-5 pb-5 pt-4 lg:mt-auto lg:block">
        <p class="px-1 text-[10px] text-white/35">Energya Cables · CMMS</p>
      </div>
    </aside>

    <div class="min-w-0 flex-1">
      <header class="print:hidden sticky top-0 z-10 flex min-h-[76px] items-center justify-between gap-4 border-b border-slate-200/80 bg-white/95 px-4 md:px-8">
        <div class="min-w-0"><div class="flex items-center gap-2 text-xs text-slate-400"><Gauge :size="14" class="text-brand" /><span>{{ t('nav.operations') }}</span><span>/</span><span class="truncate font-semibold text-slate-600">{{ activePage }}</span></div><p class="mt-1 hidden text-[11px] text-slate-400 sm:block">{{ today }}</p></div>
        <div class="flex shrink-0 items-center gap-2.5 md:gap-4">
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
          <div class="hidden items-center gap-2 rounded-full bg-emerald-50 px-3 py-1.5 text-xs font-semibold text-emerald-700 sm:flex"><i class="h-1.5 w-1.5 animate-pulse rounded-full bg-emerald-500"></i> {{ t('nav.connection') }}</div>
          <button class="grid h-9 w-9 place-items-center rounded-xl border border-slate-200 text-slate-600 transition hover:border-brand hover:bg-brand-50 hover:text-brand" data-tour="tour-replay" :title="locale.t('tour.replay')" :aria-label="locale.t('tour.replay')" @click="runTour"><CircleHelp :size="16" /></button>
          <button class="grid h-9 w-9 place-items-center rounded-xl border border-slate-200 text-slate-600 transition hover:border-brand hover:bg-brand-50" :class="motionMode === 'lite' ? 'text-slate-400' : 'text-accent'" :title="motionMode === 'lite' ? (locale.locale === 'ar' ? 'الحركة مخففة — اضغط لتفعيل الحركة الكاملة' : 'Reduced motion — click for full motion') : (locale.locale === 'ar' ? 'حركة كاملة — اضغط لتخفيف الحركة وتحسين الأداء' : 'Full motion — click to reduce motion and save resources')" :aria-pressed="motionMode === 'lite'" :aria-label="locale.locale === 'ar' ? 'تبديل وضع الحركة' : 'Toggle motion mode'" @click="toggleMotion"><component :is="motionMode === 'lite' ? ZapOff : Sparkles" :size="16" /></button>
          <button class="inline-flex h-9 items-center gap-1.5 rounded-xl border border-slate-200 px-2.5 text-xs font-bold text-slate-700 transition hover:border-brand hover:bg-brand-50" :aria-label="locale.locale === 'ar' ? 'Switch to English' : 'التبديل إلى العربية'" @click="locale.setLocale(locale.locale === 'ar' ? 'en' : 'ar')"><Languages :size="15"/><span>{{ locale.locale === 'ar' ? 'EN' : 'عربي' }}</span></button>
          <div class="flex items-center gap-2.5 border-s border-slate-200 ps-2.5 md:ps-4">
            <div class="hidden text-start sm:block"><p class="max-w-36 truncate text-xs font-bold text-slate-800">{{ auth.fullName || t('nav.user') }}</p><p class="mt-0.5 text-[10px] text-slate-500">{{ auth.roleLabel || auth.role || t('nav.noRole') }}</p></div>
            <span class="grid h-9 w-9 place-items-center rounded-xl bg-gradient-to-br from-brand to-accent text-xs font-extrabold text-white shadow-brand">{{ initials }}</span>
          </div>
          <button class="group inline-flex h-9 items-center gap-2 rounded-xl border border-slate-200 px-3 text-xs font-bold text-slate-600 transition hover:border-accent/40 hover:bg-accent-50 hover:text-accent-dark" @click="logout"><LogOut :size="15" class="transition-transform ltr:group-hover:translate-x-0.5 rtl:group-hover:-translate-x-0.5" /><span class="hidden sm:inline">{{ t('nav.logout') }}</span></button>
        </div>
      </header>
      <main class="mx-auto w-full max-w-[1680px] p-4 md:p-7 xl:p-9 print:max-w-none print:p-0">
        <RouterView v-slot="{ Component }"><Transition name="page" mode="out-in" appear><component :is="Component" :key="route.fullPath" /></Transition></RouterView>
      </main>
    </div>
  </div>
</template>
