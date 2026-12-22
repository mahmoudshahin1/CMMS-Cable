<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { Hammer, Plus, Trash2, X } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { fetchDepartments, fetchRoles, type FactoryDepartment, type FactoryRole } from '../../api/adminUsers'
import { fetchWorkshops, type Workshop } from '../../api/requests'
import { useSave } from '../../lib/adminUi'
import { useFactoryStore } from '../../stores/factory'
import { useLocaleStore } from '../../stores/locale'
import Notices from './Notices.vue'

// Who looks after each department: its engineer (approves), its supervisors, its workshop;
// and who works in each workshop. Everything saves as it is chosen.
type Person = { id: string; full_name: string; role: string; department: string | null; extra_departments: string[] | null; employee_code: string | null }
const locale = useLocaleStore()
const factory = useFactoryStore()
const { busy, error, notice, run, tx } = useSave()
const people = ref<Person[]>([])
const roles = ref<FactoryRole[]>([])
const departments = ref<FactoryDepartment[]>([])
const workshops = ref<Workshop[]>([])
const engineers = ref<{ department: string; user_id: string }[]>([])
const served = ref<{ department: string; workshop_id: string }[]>([])
const members = ref<{ workshop_id: string; user_id: string }[]>([])
const machines = ref<{ id: string; code: string; department: string }[]>([])
const assigned = ref<{ user_id: string; machine_id: string }[]>([])
const newShop = ref({ kind: 'section' as Workshop['kind'], name_ar: '' })
const supervisor = ref('')

const ar = computed(() => locale.locale === 'ar')
const name = (x: { name_ar: string; name_en: string }) => (ar.value ? x.name_ar : x.name_en || x.name_ar)
const roleName = (code: string) => { const r = roles.value.find((x) => x.code === code.toUpperCase()); return r ? name(r) : code }
const person = (id: string) => people.value.find((p) => p.id === id)
const label = (p: Person) => `${p.full_name}${p.employee_code ? ` (${p.employee_code})` : ''} · ${roleName(p.role)}`
const covers = (p: Person, dept: string) => p.department === dept || (p.extra_departments ?? []).includes(dept)
const isSupervisor = (p: Person) => (roles.value.find((r) => r.code === p.role.toUpperCase())?.acts_as ?? p.role.toUpperCase()) === 'PRODUCTION_SUPERVISOR'
const supervisorsOf = (dept: string) => people.value.filter((p) => isSupervisor(p) && covers(p, dept))
const visible = computed(() => departments.value.filter((d) => factory.selected === 'all' || !d.factory_code || d.factory_code === factory.selected))
const sections = computed(() => workshops.value.filter((w) => w.kind === 'section'))
const chosen = computed(() => person(supervisor.value))
const chosenMachines = computed(() => machines.value.filter((m) => chosen.value && covers(chosen.value, m.department)))

async function load() {
  const db = supabase!
  const [p, e, s, m, mc, as, r, d, w] = await Promise.all([
    db.from('user_profiles').select('id, full_name, role, department, extra_departments, employee_code').eq('is_active', true).order('full_name').limit(1000),
    db.from('department_engineers').select('*'), db.from('workshop_departments').select('*'), db.from('workshop_members').select('*'),
    db.from('machines').select('id, code, department').order('code'), db.from('user_machine_assignments').select('user_id, machine_id'), fetchRoles(), fetchDepartments(), fetchWorkshops(),
  ])
  for (const x of [p, e, s, m, mc, as]) if (x.error) throw x.error
  people.value = p.data as Person[]
  engineers.value = e.data ?? []
  served.value = s.data ?? []
  members.value = m.data ?? []
  machines.value = mc.data ?? []
  assigned.value = as.data ?? []
  roles.value = r
  departments.value = d
  workshops.value = w
}
onMounted(() => run(load))
const saved = () => tx('اتحفظ', 'Saved')
async function change(work: () => PromiseLike<unknown>) { if (await run(work, saved())) { const text = notice.value; await run(load); notice.value = text } }
function choose(event: Event, work: (value: string) => PromiseLike<unknown>) {
  const el = event.target as HTMLSelectElement
  const value = el.value
  el.value = ''
  if (value) void change(() => work(value))
}
const setWorkshop = (dept: string, id: string) => change(() => id ? supabase!.from('workshop_departments').upsert({ department: dept, workshop_id: id }) : supabase!.from('workshop_departments').delete().eq('department', dept))
async function addShop() {
  const row = { ...newShop.value, name_ar: newShop.value.name_ar.trim() }
  await change(() => supabase!.from('workshops').insert(row))
  if (!error.value) newShop.value.name_ar = ''
}
function removeShop(w: Workshop) {
  if (window.confirm(tx(`تمسح "${w.name_ar}"؟`, `Delete "${w.name_en || w.name_ar}"?`))) void change(() => supabase!.from('workshops').delete().eq('id', w.id))
}
const hasMachine = (id: string) => assigned.value.some((a) => a.user_id === supervisor.value && a.machine_id === id)
const flipMachine = (id: string) => change(() => hasMachine(id)
  ? supabase!.from('user_machine_assignments').delete().eq('user_id', supervisor.value).eq('machine_id', id)
  : supabase!.from('user_machine_assignments').insert({ user_id: supervisor.value, machine_id: id, kind: 'shift' }))
</script>

<template>
  <div class="space-y-6">
    <Notices :error="error" :notice="notice" />
    <section>
      <h2 class="mb-1 font-extrabold text-brand-navy">{{ tx('كل قسم ومين ماسكه', 'Each department and who looks after it') }}</h2>
      <p class="mb-3 text-xs text-slate-500">{{ tx('المهندس هنا هو اللي بيوافق على طلبات القسم. الورشة الواحدة ممكن تمسك أكتر من قسم.', 'The engineer here approves the department’s requests. One workshop may serve several departments.') }}</p>
      <div class="grid gap-3 md:grid-cols-2 2xl:grid-cols-3">
        <article v-for="d in visible" :key="d.code" class="surface-card space-y-3 p-4" :data-testid="`team-${d.code}`">
          <h3 class="font-extrabold text-brand-navy">{{ name(d) }}<small v-if="factory.isMulti" class="ms-2 text-xs font-semibold text-slate-400">{{ factory.factoryName(d.factory_code ?? 'power', ar ? 'ar' : 'en') }}</small></h3>
          <div class="text-xs font-bold text-slate-500">{{ tx('مهندس القسم', 'Engineer') }}
            <div class="mt-1.5 flex flex-wrap gap-1.5">
              <span v-for="e in engineers.filter((x) => x.department === d.code)" :key="e.user_id" class="inline-flex items-center gap-1.5 rounded-full bg-brand-50 py-1 pe-1.5 ps-3 text-xs font-bold text-brand-navy">{{ person(e.user_id)?.full_name ?? '—' }}<button type="button" class="grid h-5 w-5 place-items-center rounded-full hover:bg-white" :disabled="busy" :aria-label="tx('شيل', 'Remove')" @click="change(() => supabase!.from('department_engineers').delete().eq('department', d.code).eq('user_id', e.user_id))"><X :size="13" /></button></span>
              <select class="form-control !min-h-8 !w-auto max-w-full !py-1 !text-xs" :disabled="busy" :aria-label="`${tx('ضيف مهندس لقسم', 'Add an engineer to')} ${name(d)}`" @change="choose($event, (id) => supabase!.from('department_engineers').insert({ department: d.code, user_id: id }))"><option value="">{{ tx('+ مهندس', '+ Engineer') }}</option><option v-for="p in people.filter((x) => !engineers.some((e) => e.department === d.code && e.user_id === x.id))" :key="p.id" :value="p.id">{{ label(p) }}</option></select>
            </div></div>
          <label class="block text-xs font-bold text-slate-500">{{ tx('ورشة القسم', 'Workshop') }}<select class="form-control mt-1.5 !min-h-9 !py-1.5 !text-sm" :disabled="busy" :value="served.find((x) => x.department === d.code)?.workshop_id ?? ''" @change="setWorkshop(d.code, ($event.target as HTMLSelectElement).value)"><option value="">{{ tx('من غير ورشة', 'None') }}</option><option v-for="w in sections" :key="w.id" :value="w.id">{{ name(w) }}</option></select></label>
          <p class="text-xs leading-5 text-slate-600"><b class="text-slate-500">{{ tx('المشرفين', 'Supervisors') }}:</b> {{ supervisorsOf(d.code).map((p) => p.full_name).join('، ') || tx('مفيش', 'none') }}</p>
        </article>
      </div>
    </section>

    <section>
      <h2 class="mb-3 font-extrabold text-brand-navy">{{ tx('الورش والفنيين', 'Workshops and their people') }}</h2>
      <form class="surface-card mb-3 flex flex-wrap items-end gap-2 p-3" @submit.prevent="addShop">
        <select v-model="newShop.kind" class="form-control !min-h-10 !w-auto !py-1.5 !text-sm" :aria-label="tx('النوع', 'Type')"><option value="section">{{ tx('ورشة أقسام (زي الـ Die Shop)', 'Department workshop') }}</option><option value="making">{{ tx('ورشة تصنيع', 'Making workshop') }}</option></select>
        <input v-model="newShop.name_ar" required minlength="2" maxlength="80" class="form-control !min-h-10 min-w-0 flex-1 !py-1.5 !text-sm" :placeholder="tx('اسم الورشة', 'Workshop name')" /><button class="btn-blue" :disabled="busy"><Plus :size="15" />{{ tx('ورشة جديدة', 'Add workshop') }}</button>
      </form>
      <div class="grid gap-3 md:grid-cols-2">
        <article v-for="w in workshops" :key="w.id" class="surface-card space-y-3 p-4">
          <div class="flex items-start justify-between gap-2"><h3 class="flex items-center gap-2 font-extrabold text-brand-navy"><Hammer :size="17" class="text-brand" /><input :value="ar ? w.name_ar : w.name_en || w.name_ar" class="min-w-0 rounded border border-transparent bg-transparent px-1 hover:border-slate-300 focus:border-brand" maxlength="80" :aria-label="tx('اسم الورشة', 'Workshop name')" @change="change(() => supabase!.from('workshops').update({ [ar ? 'name_ar' : 'name_en']: ($event.target as HTMLInputElement).value.trim() }).eq('id', w.id))" /></h3><button type="button" class="text-red-600" :aria-label="`${tx('امسح', 'Delete')} ${w.name_ar}`" @click="removeShop(w)"><Trash2 :size="16" /></button></div>
          <p class="text-xs text-slate-600">{{ w.kind === 'making' ? tx('ورشة تصنيع: بتستقبل الطلبات وتنفذها', 'Making workshop: receives and makes the requests') : `${tx('ماسكة', 'Serves')}: ${departments.filter((d) => served.some((x) => x.department === d.code && x.workshop_id === w.id)).map(name).join('، ') || tx('ولا قسم لسه', 'no department yet')}` }}</p>
          <div class="flex flex-wrap gap-1.5">
            <span v-for="m in members.filter((x) => x.workshop_id === w.id)" :key="m.user_id" class="inline-flex items-center gap-1.5 rounded-full bg-slate-100 py-1 pe-1.5 ps-3 text-xs font-bold text-slate-700">{{ person(m.user_id)?.full_name ?? '—' }}<button type="button" class="grid h-5 w-5 place-items-center rounded-full hover:bg-white" :disabled="busy" :aria-label="tx('شيل', 'Remove')" @click="change(() => supabase!.from('workshop_members').delete().eq('workshop_id', w.id).eq('user_id', m.user_id))"><X :size="13" /></button></span>
            <select class="form-control !min-h-8 !w-auto max-w-full !py-1 !text-xs" :disabled="busy" :aria-label="`${tx('ضيف فني لورشة', 'Add a person to')} ${w.name_ar}`" @change="choose($event, (id) => supabase!.from('workshop_members').insert({ workshop_id: w.id, user_id: id }))"><option value="">{{ tx('+ فني', '+ Person') }}</option><option v-for="p in people.filter((x) => !members.some((m) => m.workshop_id === w.id && m.user_id === x.id))" :key="p.id" :value="p.id">{{ label(p) }}</option></select>
          </div>
        </article>
      </div>
    </section>

    <section class="surface-card space-y-3 p-4">
      <h2 class="font-extrabold text-brand-navy">{{ tx('ماكينات كل مشرف', 'Machines of each supervisor') }}</h2>
      <p class="text-xs text-slate-500">{{ tx('لو اخترت ماكينات، المشرف بيشوفها هي بس في الموبايل. لو مفيش، بيشوف كل ماكينات قسمه.', 'If some are chosen, the phone shows the supervisor only those; otherwise the whole department.') }}</p>
      <select v-model="supervisor" class="form-control !min-h-10 max-w-md !py-1.5 !text-sm" :aria-label="tx('المشرف', 'Supervisor')"><option value="">{{ tx('اختار المشرف', 'Choose a supervisor') }}</option><option v-for="p in people.filter((x) => x.department)" :key="p.id" :value="p.id">{{ label(p) }}</option></select>
      <div v-if="chosen" class="flex flex-wrap gap-1.5"><button v-for="m in chosenMachines" :key="m.id" type="button" class="chip" :class="{ 'is-on': hasMachine(m.id) }" :aria-pressed="hasMachine(m.id)" :disabled="busy" dir="ltr" @click="flipMachine(m.id)">{{ m.code }}</button></div>
    </section>
  </div>
</template>
