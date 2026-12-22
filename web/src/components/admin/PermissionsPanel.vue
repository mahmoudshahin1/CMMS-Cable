<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { Check, Trash2 } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import { useAuthStore } from '../../stores/auth'
import { useConfigStore } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'
import Notices from './Notices.vue'

// Who may do what: one row per action, one column per role. A press saves at once.
type Role = { code: string; name_ar: string; name_en: string; acts_as: string | null }
type Action = { code: string; grp: string; name_ar: string; name_en: string }
const auth = useAuthStore()
const config = useConfigStore()
const locale = useLocaleStore()
const { busy, error, notice, run, tx } = useSave()
const roles = ref<Role[]>([])
const actions = ref<Action[]>([])
const allowed = ref(new Set<string>())
const key = (role: string, action: string) => `${role}|${action}`
const name = (x: { name_ar: string; name_en: string }) => (locale.locale === 'ar' ? x.name_ar : x.name_en || x.name_ar)
const groups = computed(() => [
  { code: 'orders', label: tx('البلاغات', 'Orders') }, { code: 'manage', label: tx('الإدارة', 'Management') }, { code: 'pages', label: tx('الصفحات اللي بتظهر', 'Pages shown') },
].map((g) => ({ ...g, actions: actions.value.filter((a) => a.grp === g.code) })))
// Two old codes mean the same thing as newer ones; show them only if somebody still has them.
const used = ref(new Set<string>())
const columns = computed(() => roles.value.filter((r) => r.code !== 'ADMIN' && (!['SUPERVISOR', 'TECHNICIAN'].includes(r.code) || used.value.has(r.code))))

async function load() {
  const db = supabase!
  const [r, a, p, u] = await Promise.all([
    db.from('factory_roles').select('code, name_ar, name_en, acts_as').order('created_at'), db.from('permission_actions').select('*').order('sort'),
    db.from('role_permissions').select('role_code, action').limit(1000), db.from('user_profiles').select('role'),
  ])
  for (const x of [r, a, p, u]) if (x.error) throw x.error
  roles.value = r.data as Role[]
  actions.value = a.data as Action[]
  allowed.value = new Set((p.data ?? []).map((x) => key(x.role_code, x.action)))
  used.value = new Set((u.data ?? []).map((x) => String(x.role).toUpperCase()))
}
async function flip(role: Role, action: Action) {
  const k = key(role.code, action.code)
  const on = allowed.value.has(k)
  const ok = await run(() => on
    ? supabase!.from('role_permissions').delete().eq('role_code', role.code).eq('action', action.code)
    : supabase!.from('role_permissions').insert({ role_code: role.code, action: action.code }),
  `${name(role)}: ${name(action)} ${on ? tx('اتقفلت', 'off') : tx('اتفتحت', 'on')}`)
  if (!ok) return
  const next = new Set(allowed.value)
  if (on) next.delete(k); else next.add(k)
  allowed.value = next
  if (auth.user) void config.load(auth.user.id)
}
async function removeRole(role: Role) {
  if (!window.confirm(tx(`تمسح دور "${role.name_ar}"؟`, `Delete the role "${role.name_en}"?`))) return
  if (await run(() => supabase!.from('factory_roles').delete().eq('code', role.code), tx('اتمسح', 'Deleted'))) await load()
}
onMounted(() => run(load))
</script>

<template>
  <div class="space-y-4">
    <p class="text-sm leading-6 text-slate-600">{{ tx('اضغط على أي خانة تفتحها أو تقفلها، وبتشتغل على طول على الويب والموبايل. مدير النظام مسموحله بكل حاجة دايماً. مشرف ومهندس الإنتاج بيعملوا ده في أقسامهم بس.', 'Press a cell to allow or stop it; it takes effect at once on web and phone. The system admin may always do everything. Production supervisors and engineers do these in their own departments only.') }}</p>
    <Notices :error="error" :notice="notice" />
    <div class="surface-card table-scroll max-h-[72vh] overflow-auto">
      <table class="w-full min-w-[820px] border-separate border-spacing-0 text-sm">
        <thead><tr>
          <th class="sticky start-0 top-0 z-20 bg-slate-50 px-4 py-3 text-start text-xs font-bold text-slate-600">{{ tx('يقدر يعمل إيه', 'May do') }}</th>
          <th v-for="r in columns" :key="r.code" class="sticky top-0 z-10 bg-slate-50 px-2 py-3 text-xs font-bold text-brand-navy"><span class="block">{{ name(r) }}</span>
            <button v-if="r.acts_as" type="button" class="mt-1 text-red-600" :aria-label="tx(`امسح دور ${r.name_ar}`, `Delete role ${r.name_en}`)" @click="removeRole(r)"><Trash2 :size="14" class="inline" /></button></th>
        </tr></thead>
        <tbody v-for="g in groups" :key="g.code">
          <tr><th :colspan="columns.length + 1" class="border-t border-slate-200 bg-white px-4 pb-1.5 pt-4 text-start text-xs font-extrabold text-slate-500">{{ g.label }}</th></tr>
          <tr v-for="a in g.actions" :key="a.code">
            <th scope="row" class="sticky start-0 z-10 border-t border-slate-100 bg-white px-4 py-2 text-start font-semibold text-slate-800">{{ name(a) }}</th>
            <td v-for="r in columns" :key="r.code" class="border-t border-slate-100 p-1 text-center">
              <button type="button" role="checkbox" :aria-checked="allowed.has(key(r.code, a.code))" :aria-label="`${name(r)}: ${name(a)}`" :disabled="busy" class="mx-auto grid h-9 w-9 place-items-center rounded-lg border transition-colors" :class="allowed.has(key(r.code, a.code)) ? 'border-brand bg-brand text-white' : 'border-slate-300 bg-white hover:border-brand'" @click="flip(r, a)"><Check v-if="allowed.has(key(r.code, a.code))" :size="17" /></button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
  </div>
</template>
