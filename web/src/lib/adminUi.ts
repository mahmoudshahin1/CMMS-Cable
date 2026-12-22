import { ref } from 'vue'
import { useLocaleStore } from '../stores/locale'

// The database answers with short codes; people read these instead.
const MESSAGES: [RegExp, string, string][] = [
  [/password_change_required|PASSWORD_CHANGE/, 'لازم تغيّر كلمة السر الأول', 'Change your password first'],
  [/reason_required/, 'اكتب السبب', 'Write a reason'],
  [/note_required/, 'اكتب ملاحظة الأول', 'Write a note first'],
  [/photo_required/, 'لازم صورة قبل ما تقفل التصليح', 'Add a photo before finishing the repair'],
  [/test_run_required/, 'لازم الإنتاج يأكد تجربة التشغيل قبل القفل', 'Production must confirm the test run before closing'],
  [/pending_parts_off/, 'خطوة انتظار قطع الغيار مقفولة من الأدمن', 'Waiting for parts is switched off by the admin'],
  [/step_in_use/, 'في طلبات واقفة على خطوة شلتها. حرّكها الأول أو سيب الخطوة', 'Requests are waiting on a step you removed. Move them first or keep the step'],
  [/flow_has_no_steps/, 'المسار محتاج خطوة واحدة على الأقل لكل الطلبات', 'The path needs at least one step for every request'],
  [/route_step_missing/, 'خطوات (جوه / بره) محتاجة قبلها خطوة بتسأل: جوه ولا بره؟', 'Inside/outside steps need an earlier step that asks which one'],
  [/route_required/, 'اختار جوه ولا بره', 'Choose inside or outside'],
  [/not served by your workshop/, 'القسم ده مش تبع ورشتك', 'Your workshop does not serve this department'],
  [/department_required/, 'اختار القسم', 'Choose a department'],
  [/department_in_use/, 'القسم فيه ماكينات أو ناس. انقلهم الأول', 'The department has machines or people. Move them first'],
  [/role_in_use/, 'في ناس على الدور ده. غيّر دورهم الأول', 'People have this role. Change their role first'],
  [/built_in_role/, 'ده دور أساسي في السيستم ومينفعش يتمسح', 'This role is built in and cannot be deleted'],
  [/technician_required/, 'اختار الفني', 'Choose the technician'],
  [/VALIDATION: times/, 'راجع الأوقات: النهاية لازم بعد البداية ومش في المستقبل', 'Check the times: the end must be after the start and not in the future'],
  [/future_present/, 'مينفعش تسجل حضور ليوم لسه مجاش', 'You cannot record presence for a day that has not come'],
  [/mail_server_missing/, 'اكتب بيانات سيرفر الإيميل الأول', 'Fill in the mail server first'],
  [/VALIDATION: (mail_server|email)/, 'راجع الإيميل وبيانات السيرفر', 'Check the e-mail address and server details'],
  [/VALIDATION: login_lock/, 'المحاولات من 3 لـ 20، والدقايق من 1 لـ 1440', 'Tries 3 to 20, minutes 1 to 1440'],
  [/VALIDATION: shifts/, 'اكتب مواعيد الورديات صح', 'Check the shift times'],
  [/first_step/, 'دي أول خطوة، مفيش خطوة قبلها', 'This is the first step'],
  [/the request has moved on|40001|CONFLICT/, 'حد غيّر الطلب قبلك. اتحدّث، جرّب تاني', 'Someone changed it before you. It was refreshed, try again'],
  [/FORBIDDEN|42501|permission denied|row-level security/, 'الصلاحية بتاعتك متسمحش بكده', 'You do not have permission for this'],
  [/duplicate key|23505/, 'الكود ده موجود قبل كده', 'This code already exists'],
  [/foreign key|23503/, 'مينفعش يتمسح لأنه مستخدم في حاجة تانية', 'It cannot be deleted because something uses it'],
  [/violates check constraint|23514/, 'في بيان مش مظبوط، راجعه', 'One of the values is not valid'],
  [/Failed to fetch|NetworkError/, 'مفيش اتصال بالسيرفر', 'No connection to the server'],
]

export function friendlyError(cause: unknown, ar: boolean): string {
  const e = cause as { message?: string; code?: string } | null
  const text = `${e?.message ?? cause ?? ''} ${e?.code ?? ''}`
  const named = text.match(/(FLOW_APPROVAL_REQUIRED|FIELD_REQUIRED|FIELD_INVALID): (.+?)(?: P0001|$)/)
  if (named) {
    const [, kind, name] = named
    if (kind === 'FLOW_APPROVAL_REQUIRED') return ar ? `لازم الأول: ${name}` : `First needed: ${name}`
    return kind === 'FIELD_REQUIRED' ? (ar ? `كمّل: ${name}` : `Fill in: ${name}`) : ar ? `راجع: ${name}` : `Check: ${name}`
  }
  const hit = MESSAGES.find(([pattern]) => pattern.test(text))
  return hit ? hit[ar ? 1 : 2] : (e?.message ?? String(cause))
}

/** One save at a time, with its error or its confirmation. */
export function useSave() {
  const locale = useLocaleStore()
  const busy = ref(false)
  const error = ref('')
  const notice = ref('')
  async function run(work: () => PromiseLike<unknown>, done = ''): Promise<boolean> {
    if (busy.value) return false
    busy.value = true
    error.value = ''
    notice.value = ''
    try {
      const result = (await work()) as { error?: unknown } | undefined
      if (result?.error) throw result.error
      notice.value = done
      if (done) window.setTimeout(() => { if (notice.value === done) notice.value = '' }, 4000)
      return true
    } catch (cause) {
      error.value = friendlyError(cause, locale.locale === 'ar')
      return false
    } finally {
      busy.value = false
    }
  }
  return { busy, error, notice, run, tx: (ar: string, en: string) => (locale.locale === 'ar' ? ar : en) }
}
