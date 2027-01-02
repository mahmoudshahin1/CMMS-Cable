import { createRouter, createWebHistory } from 'vue-router'
import { useAuthStore } from '../stores/auth'
import LoginView from '../views/LoginView.vue'
import NoAccessView from '../views/NoAccessView.vue'
import ChangePasswordView from '../views/ChangePasswordView.vue'
import AppShell from '../components/AppShell.vue'
import { useConfigStore } from '../stores/config'

const router = createRouter({
  history: createWebHistory(import.meta.env.BASE_URL),
  routes: [
    { path: '/login', component: LoginView, meta: { public: true } },
    { path: '/no-access', component: NoAccessView, meta: { public: true, noWebAccess: true } },
    { path: '/change-password', component: ChangePasswordView, meta: { changePassword: true } },
    { path: '/tv', component: () => import('../views/TvView.vue'), meta: { tv: true } },
    { path: '/', redirect: () => useConfigStore().home },
    { path: '/', component: AppShell, children: [
      { path: 'dashboard', component: () => import('../views/DashboardView.vue'), meta: { orders: true } },
      { path: 'plant-floor', component: () => import('../views/LivePlantView.vue'), meta: { needs: 'page_plant' } },
      { path: 'machines/qr-print', component: () => import('../views/MachineQrPrintView.vue') },
      { path: 'machines/:id', component: () => import('../views/MachineDetailView.vue') },
      // The old downtime log never reached maintenance; reporting a breakdown is one page now.
      { path: 'downtime', redirect: (to) => ({ path: '/work-orders/new', query: to.query }) },
      { path: 'spare-parts', component: () => import('../views/SparePartsView.vue'), meta: { needs: 'page_parts' } },
      { path: 'work-orders', component: () => import('../views/WorkOrdersView.vue'), meta: { orders: true } },
      { path: 'work-orders/new', component: () => import('../views/CreateWorkOrderView.vue'), meta: { needs: 'order_create' } },
      { path: 'work-orders/:id', component: () => import('../views/WorkOrderDetailView.vue') },
      { path: 'my-answers', component: () => import('../views/MyAnswersView.vue') },
      { path: 'shift', component: () => import('../views/ShiftView.vue'), meta: { shift: true } },
      { path: 'pm', component: () => import('../views/PreventiveView.vue'), meta: { needs: 'page_pm' } },
      { path: 'analytics', component: () => import('../views/AnalyticsView.vue'), meta: { needs: 'page_analytics' } },
      { path: 'reports/machines', component: () => import('../views/MachineReportView.vue'), meta: { needs: 'page_report' } },
      { path: 'internal-stops', component: () => import('../views/InternalStopsView.vue'), meta: { needs: 'stop_log' } },
      { path: 'download', component: () => import('../views/DownloadView.vue') },
      { path: 'support', component: () => import('../views/SupportView.vue') },
      { path: 'requests', component: () => import('../views/RequestsView.vue'), meta: { needs: 'page_requests' } },
      { path: 'requests/:id', component: () => import('../views/RequestDetailView.vue'), meta: { needs: 'page_requests' } },
      { path: 'facility', redirect: '/requests' },
      { path: 'attendance', component: () => import('../views/AttendanceView.vue'), meta: { attendance: true } },
      // Everything the admin controls lives on one page, one address per section.
      { path: 'admin/:section?', component: () => import('../views/AdminView.vue'), props: true, meta: { adminOnly: true } },
    ] },
    { path: '/:pathMatch(.*)*', redirect: () => useConfigStore().home },
  ],
})

router.beforeEach(async (to) => {
  const auth = useAuthStore()
  await auth.initialize()
  const config = useConfigStore()

  if (to.path === '/login') {
    if (!auth.isAuthenticated) return true
    if (auth.mustChangePassword) return '/change-password'
    return auth.webAccess ? config.home : '/no-access'
  }

  if (!auth.isAuthenticated) return { path: '/login', query: { redirect: to.fullPath } }
  // First, for everybody: somebody without web access was sent from here to there for ever, and the page froze.
  if (auth.mustChangePassword) return to.path === '/change-password' ? true : '/change-password'
  if (to.path === '/change-password') return auth.webAccess ? config.home : '/no-access'
  if (!auth.webAccess && to.path !== '/no-access') return '/no-access'
  if (auth.webAccess && (to.path === '/no-access' || to.path === '/login')) return config.home
  if (to.matched.some((record) => record.meta.adminOnly) && !auth.isAdmin) return config.home
  // The admin decides who opens which page. If the settings cannot be read, the database still guards the data.
  if (config.data) {
    if (to.matched.some((record) => record.meta.orders) && !config.seesOrders) return config.home
    if (to.matched.some((record) => record.meta.shift) && !config.followsShift) return config.home
    if (to.matched.some((record) => record.meta.needs && !config.can(String(record.meta.needs)))) return config.home
    if (to.matched.some((record) => record.meta.attendance) && !config.showAttendance) return config.home
    if (to.matched.some((record) => record.meta.needs === 'page_requests') && !config.requestsOpen) return config.home
  }
  return true
})

export default router
