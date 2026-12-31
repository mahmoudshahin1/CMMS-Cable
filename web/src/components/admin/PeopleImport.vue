<script setup lang="ts">
import { computed, ref } from 'vue'
import { Download, FileUp, X } from 'lucide-vue-next'
import { AdminUsersError, createUser, type AdminUser } from '../../api/adminUsers'
import { alreadyThere, firstPassword, PEOPLE_SHEET, readPeople, type ImportRow } from '../../lib/peopleImport'
import { downloadExcel } from '../../lib/stopReport'
import { useLocaleStore } from '../../stores/locale'

// Makes the accounts from the reviewed people file, one by one, and hands back their first passwords.
const props = defineProps<{ users: AdminUser[] }>()
const emit = defineEmits<{ created: [user: AdminUser] }>()
const locale = useLocaleStore()
const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)

const open = ref(false)
const rows = ref<ImportRow[]>([])
const fileError = ref('')
const running = ref(false)
const done = ref(0)
const made = ref<{ row: ImportRow; code: string; password: string }[]>([])
const failed = ref<{ row: ImportRow; why: string }[]>([])
const finished = ref(false)

const bad = computed(() => rows.value.filter((r) => r.problem))
// Counted when the file is chosen: the accounts made here must not move it.
const existing = ref(0)
const fresh = ref<ImportRow[]>([])
const PROBLEMS: Record<string, [string, string]> = {
  name: ['من غير اسم', 'no name'], role: ['من غير دور', 'no role'], code: ['الكود 4 أرقام', 'the code is 4 digits'], email: ['إيميل غلط', 'wrong e-mail'],
  phone: ['موبايل غلط', 'wrong mobile'], shift: ['الوردية 1 أو 2 أو 3', 'the shift is 1, 2 or 3'], twice: ['متكرر في الملف', 'twice in the file'],
}

function start() { open.value = true; rows.value = []; fresh.value = []; made.value = []; failed.value = []; done.value = 0; finished.value = false; fileError.value = '' }
function close() { if (!running.value) open.value = false }

async function pick(event: Event) {
  const input = event.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  if (!file) return
  fileError.value = ''; rows.value = []; fresh.value = []; made.value = []; failed.value = []; finished.value = false
  try {
    const XLSX = await import('xlsx')
    const book = XLSX.read(await file.arrayBuffer())
    const sheet = book.Sheets[PEOPLE_SHEET] ?? book.Sheets[book.SheetNames[0]!]
    const read = sheet ? readPeople(XLSX.utils.sheet_to_json<unknown[]>(sheet, { header: 1, raw: false, defval: '' })) : null
    if (!read) { fileError.value = tx('ده مش ملف الناس: مفيش أعمدة الاسم والكود و role.', 'This is not the people file: no name, code and role columns.'); return }
    rows.value = read
    fresh.value = read.filter((r) => !r.problem && !alreadyThere(r, props.users))
    existing.value = read.filter((r) => !r.problem).length - fresh.value.length
  } catch {
    fileError.value = tx('الملف مش مقروء. احفظه Excel (.xlsx) وجرّب تاني.', 'The file could not be read. Save it as .xlsx and try again.')
  }
}

const downloadPasswords = () => downloadExcel([{
  name: tx('الباسوردات', 'Passwords'),
  rows: [[tx('القسم', 'Department'), tx('الوظيفة', 'Job'), tx('الوردية', 'Shift'), tx('الاسم', 'Name'), tx('الكود', 'Code'), tx('أول باسورد', 'First password')],
    ...made.value.map((m) => [m.row.departmentName, m.row.job, m.row.shift, m.row.name, m.code, m.password])],
}], 'first-passwords.xlsx', true)

const holdPage = (event: BeforeUnloadEvent) => { event.preventDefault() }

async function create() {
  if (running.value || !fresh.value.length) return
  running.value = true
  window.addEventListener('beforeunload', holdPage)
  let unreachable = 0
  try {
    for (const row of fresh.value) {
      const password = firstPassword()
      try {
        const user = await createUser({
          full_name: row.name, role: row.role, password, department: row.department || null, specialty: row.specialty || null,
          employee_code: row.code || null, shift: row.shift ? Number(row.shift) : null, phone: row.phone || null,
          contact_email: row.contactEmail || null, ...(row.email ? { email: row.email } : {}),
        })
        made.value.push({ row, code: user.employee_code ?? row.code, password })
        emit('created', user)
        unreachable = 0
      } catch (cause) {
        failed.value.push({ row, why: cause instanceof Error ? cause.message : String(cause) })
        // With the server gone there is no point in trying the rest.
        unreachable = cause instanceof AdminUsersError && cause.code === 'NETWORK' ? unreachable + 1 : 0
        if (unreachable >= 3) break
      }
      done.value++
    }
  } finally {
    running.value = false
    finished.value = true
    window.removeEventListener('beforeunload', holdPage)
    // The passwords are not kept anywhere else, so the file comes down by itself.
    if (made.value.length) await downloadPasswords()
  }
}
</script>

<template>
  <button type="button" class="btn-outline" data-testid="people-import" @click="start"><FileUp :size="14" />{{ tx('من ملف الناس', 'From the people file') }}</button>
  <Teleport to="body">
    <div v-if="open" class="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/50 p-4" :dir="locale.direction" @click.self="close">
      <section role="dialog" aria-modal="true" :aria-label="tx('حسابات من ملف الناس', 'Accounts from the people file')" class="flex max-h-[90vh] w-full max-w-2xl flex-col overflow-hidden rounded-2xl bg-white">
        <div class="flex items-center justify-between gap-3 border-b border-slate-200 px-5 py-3">
          <b class="text-brand-navy">{{ tx('حسابات من ملف الناس', 'Accounts from the people file') }}</b>
          <button type="button" class="grid h-9 w-9 place-items-center rounded-lg hover:bg-slate-100" :disabled="running" :aria-label="tx('إغلاق', 'Close')" @click="close"><X :size="16" /></button>
        </div>
        <div class="space-y-3 overflow-auto p-5 text-sm">
          <p class="leading-7 text-slate-600">{{ tx('اختار ملف People-1.6.0.xlsx بعد ما تراجعه. كل شخص جديد بياخد باسورد أول لوحده ويغيّره في أول دخول. اللي ليه حساب بالكود أو الإيميل ده مش بيتغير.', 'Choose the reviewed People-1.6.0.xlsx. Each new person gets their own first password and changes it at first sign-in. Accounts that already have the code or e-mail are left as they are.') }}</p>
          <label v-if="!running && !finished" class="block font-bold">{{ tx('الملف', 'File') }}<input type="file" accept=".xlsx" class="form-control mt-1" data-testid="people-file" @change="pick" /></label>
          <p v-if="fileError" role="alert" class="rounded-lg bg-red-50 p-3 font-semibold text-red-800">{{ fileError }}</p>
          <template v-if="rows.length">
            <p class="font-bold" data-testid="people-summary">{{ tx(`${fresh.length} حساب جديد، ${existing} موجودين، ${bad.length} سطر فيه مشكلة`, `${fresh.length} new, ${existing} already there, ${bad.length} lines with a problem`) }}</p>
            <ul v-if="bad.length" class="max-h-32 overflow-auto rounded-lg bg-amber-50 p-3 text-amber-900">
              <li v-for="r in bad" :key="r.line">{{ tx('سطر', 'Line') }} {{ r.line }}، {{ r.name || '—' }}: {{ PROBLEMS[r.problem]![locale.locale === 'ar' ? 0 : 1] }}</li>
            </ul>
            <ul v-if="!finished && fresh.length" class="max-h-48 divide-y divide-slate-100 overflow-auto rounded-lg border border-slate-200 px-3">
              <li v-for="r in fresh" :key="r.line" class="flex flex-wrap gap-x-3 py-1.5"><b>{{ r.name }}</b><span class="text-slate-500">{{ r.job }} · {{ r.departmentName }} · <bdi>{{ r.code || tx('كود تلقائي', 'code by itself') }}</bdi></span></li>
            </ul>
          </template>
          <p v-if="running" role="status" class="font-bold text-brand">{{ tx(`بيتعمل ${done + 1} من ${fresh.length}. متقفلش الصفحة.`, `Making ${done + 1} of ${fresh.length}. Keep this page open.`) }}</p>
          <p v-if="finished" role="status" class="rounded-lg bg-emerald-50 p-3 font-bold text-emerald-900">{{ tx(`اتعمل ${made.length} حساب. ملف الباسوردات نزل على الجهاز؛ وزّعه وبعدين امسحه.`, `${made.length} accounts made. The password file was downloaded; hand it out, then delete it.`) }}</p>
          <ul v-if="failed.length" role="alert" class="max-h-32 overflow-auto rounded-lg bg-red-50 p-3 text-red-800">
            <li v-for="f in failed" :key="f.row.line">{{ tx('سطر', 'Line') }} {{ f.row.line }}، {{ f.row.name }}: {{ f.why }}</li>
          </ul>
        </div>
        <div class="flex flex-wrap justify-end gap-2 border-t border-slate-200 px-5 py-3">
          <button v-if="finished && made.length" type="button" class="btn-outline" @click="downloadPasswords"><Download :size="15" />{{ tx('نزّل ملف الباسوردات تاني', 'Download the passwords again') }}</button>
          <button v-if="!finished" type="button" class="btn-blue" :disabled="running || !fresh.length" data-testid="people-create" @click="create">{{ tx(`اعمل ${fresh.length} حساب`, `Make ${fresh.length} accounts`) }}</button>
        </div>
      </section>
    </div>
  </Teleport>
</template>
