import { createRouter, createWebHistory } from 'vue-router'
import { useAuthStore } from '../stores/auth'
import LoginView from '../views/LoginView.vue'
import NoAccessView from '../views/NoAccessView.vue'
import ChangePasswordView from '../views/ChangePasswordView.vue'
import AppShell from '../components/AppShell.vue'
import { FEATURES } from '../lib/features'
import { canLogInternalStops } from '../lib/roles'

export const HOME_PATH = '/dashboard'

const router = createRouter({
  history: createWebHistory(import.meta.env.BASE_URL),
  routes: [
    { path: '/login', component: LoginView, meta: { public: true } },
    { path: '/no-access', component: NoAccessView, meta: { public: true, noWebAccess: true } },
    { path: '/change-password', component: ChangePasswordView, meta: { changePassword: true } },
    { path: '/tv', component: () => import('../views/TvView.vue'), meta: { tv: true } },
    { path: '/', redirect: HOME_PATH },
    { path: '/', component: AppShell, children: [
      { path: 'dashboard', component: () => import('../views/DashboardView.vue') },
      { path: 'plant-floor', component: () => import('../views/LivePlantView.vue') },
      { path: 'machines/qr-print', component: () => import('../views/MachineQrPrintView.vue') },
      { path: 'machines/:id', component: () => import('../views/MachineDetailView.vue') },
      // The old downtime log never reached maintenance; reporting a breakdown is one page now.
      { path: 'downtime', redirect: (to) => ({ path: '/work-orders/new', query: to.query }) },
      { path: 'spare-parts', component: () => import('../views/SparePartsView.vue') },
      { path: 'work-orders', component: () => import('../views/WorkOrdersView.vue') },
      { path: 'work-orders/new', component: () => import('../views/CreateWorkOrderView.vue') },
      { path: 'work-orders/:id', component: () => import('../views/WorkOrderDetailView.vue') },
      { path: 'pm', component: () => import('../views/PmTemplatesView.vue') },
      { path: 'analytics', component: () => import('../views/AnalyticsView.vue') },
      { path: 'reports/machines', component: () => import('../views/MachineReportView.vue') },
      { path: 'internal-stops', component: () => import('../views/InternalStopsView.vue'), meta: { productionOnly: true } },
      FEATURES.facility
        ? { path: 'facility', component: () => import('../views/FacilityRequestsView.vue') }
        : { path: 'facility', component: () => import('../views/ComingSoonView.vue'), props: { titleAr: 'فورك ليفت وتكييف', titleEn: 'Forklift & AC' } },
      { path: 'download', component: () => import('../views/DownloadView.vue') },
      { path: 'support', component: () => import('../views/SupportView.vue') },
      { path: 'admin/reports', component: () => import('../views/AdminReportsView.vue'), meta: { adminOnly: true } },
      { path: 'admin/inbox', component: () => import('../views/AdminInboxView.vue'), meta: { adminOnly: true } },
      { path: 'admin/users', component: () => import('../views/AdminUsersView.vue'), meta: { adminOnly: true } },
      { path: 'admin/factory', component: () => import('../views/AdminFactoryView.vue'), meta: { adminOnly: true } },
    ] },
    { path: '/:pathMatch(.*)*', redirect: HOME_PATH },
  ],
})

router.beforeEach(async (to) => {
  const auth = useAuthStore()
  await auth.initialize()

  if (to.path === '/login') {
    if (!auth.isAuthenticated) return true
    if (auth.mustChangePassword) return '/change-password'
    return auth.webAccess ? HOME_PATH : '/no-access'
  }

  if (!auth.isAuthenticated) return { path: '/login', query: { redirect: to.fullPath } }
  if (auth.mustChangePassword && to.path !== '/change-password') return '/change-password'
  if (!auth.mustChangePassword && to.path === '/change-password') return auth.webAccess ? HOME_PATH : '/no-access'
  if (!auth.webAccess && to.path !== '/no-access') return '/no-access'
  if (auth.webAccess && (to.path === '/no-access' || to.path === '/login')) return HOME_PATH
  if (to.matched.some((record) => record.meta.adminOnly) && !auth.isAdmin) return HOME_PATH
  // Internal stops belong to production; maintenance never records them.
  if (to.matched.some((record) => record.meta.productionOnly) && !canLogInternalStops(auth.role)) return HOME_PATH
  return true
})

export default router
