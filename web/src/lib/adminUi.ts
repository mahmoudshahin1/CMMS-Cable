import { ref } from 'vue'
import { useLocaleStore } from '../stores/locale'
import { minutesText } from './shifts'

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
  [/VALIDATION: pm_name/, 'اكتب اسم الخطة', 'Type the plan name'],
  [/VALIDATION: pm_every/, 'حدد كل قد إيه', 'Say how often'],
  [/VALIDATION: pm_(department|machines)/, 'اختار القسم والماكينات', 'Choose the department and machines'],
  [/VALIDATION: pm_technician/, 'الفني ده مش متاح، اختار غيره', 'Choose another technician'],
  [/VALIDATION: pm_item/, 'راجع البنود: اسم لكل بند، وأقل وأكبر رقم', 'Check the list: a name for each check, and limits for numbers'],
  [/VALIDATION: pm_date/, 'اختار يوم من النهارده وطالع', 'Choose today or later'],
  [/VALIDATION: phone/, 'رقم الموبايل مش مظبوط', 'The phone number is not valid'],
  [/VALIDATION: contact_name/, 'اكتب اسمك', 'Type your name'],
  [/VALIDATION: contact_message/, 'اكتب طلبك', 'Type your request'],
  [/VALIDATION: whatsapp_missing/, 'اكتب بيانات الواتساب واحفظها الأول', 'Save the WhatsApp details first'],
  [/VALIDATION: whatsapp/, 'راجع بيانات الواتساب', 'Check the WhatsApp details'],
  [/TOO_MANY/, 'بعت رسايل كتير. استنى ساعة أو ابعت إيميل', 'Too many messages. Wait an hour or send an e-mail'],
  [/pm_checklist_incomplete/, 'كمّل بنود الفحص الأول', 'Finish the checklist first'],
  [/incomplete_specialty_tracks/, 'الفني التاني لسه مخلصش شغله', 'The other technician has not finished yet'],
  [/failure_code_required/, 'اختار كود العطل', 'Choose the failure code'],
  [/root_cause_required/, 'اكتب سبب العطل', 'Write the root cause'],
  [/actions_taken_required/, 'اكتب اللي اتعمل', 'Write what was done'],
  [/assignee_not_active/, 'الفني ده حسابه موقوف', 'This technician is switched off'],
  [/reviewer_must_differ/, 'اللي صلّح مينفعش يراجع شغله. لازم حد تاني', 'Whoever repaired it cannot review it'],
  [/step_too_early/, 'لسه مجاش دور الموافقة دي', 'It is not time for this approval yet'],
  [/department_mismatch/, 'القسم ده مش تبعك', 'This is not your department'],
  [/start the repair first/, 'ابدأ التصليح الأول', 'Start the repair first'],
  [/STOCK_LOCKED/, 'الكمية بتتغير بالوارد والصرف والجرد بس', 'Quantities only change by receiving, giving out and counting'],
  [/VALIDATION: stock_quantity/, 'اكتب كمية صحيحة', 'Type a valid quantity'],
  [/VALIDATION: return_quantity/, 'الكمية أكبر من اللي اتصرف', 'More than was taken'],
  [/VALIDATION: stock_rows/, 'في صفوف فيها غلط في الملف', 'Some rows in the file have mistakes'],
  [/VALIDATION: part_name/, 'اكتب الكود والاسم', 'Type the code and the name'],
  [/VALIDATION: login_lock/, 'المحاولات من 3 لـ 20، والدقايق من 1 لـ 1440', 'Tries 3 to 20, minutes 1 to 1440'],
  [/VALIDATION: shift_full 0\b/, 'مفيش وقت فاضي في الوردية دي. لو التوقف كان في الوردية اللي قبلها، اختارها', 'No time is left in this shift. If the stop was in the shift before, choose that one'],
  [/VALIDATION: shift_not_started/, 'الوردية دي لسه مبدأتش', 'This shift has not started yet'],
  [/VALIDATION: shift_day/, 'راجع اليوم', 'Check the day'],
  [/VALIDATION: minutes/, 'اكتب المدة', 'Type how long it took'],
  [/VALIDATION: reason/, 'اختار السبب أو اكتبه', 'Choose the cause or write it'],
  [/VALIDATION: (invalid time range|end time is in the future)/, 'راجع الأوقات: النهاية لازم بعد البداية ومش في المستقبل', 'Check the times: the end must be after the start and not in the future'],
  [/VALIDATION: shifts/, 'اكتب مواعيد الورديات صح', 'Check the shift times'],
  [/flow_changed_elsewhere/, 'حد تاني عدّل الفلو ده بعد ما فتحته', 'Somebody else changed this flow after you opened it'],
  [/flow_has_problems/, 'الفلو لسه فيه حاجات ناقصة. كمّلها الأول', 'The flow is not complete yet. Finish it first'],
  [/flow_same/, 'مفيش فرق عن النسخة الشغالة', 'Nothing differs from the running version'],
  [/flow_not_on_trial/, 'ابدأ التجربة الأول', 'Start the trial first'],
  [/trial_machine/, 'جهّز ماكينة التجربة الأول', 'Set up the trial machine first'],
  [/flow_name/, 'اكتب اسم الفلو', 'Type the name of the flow'],
  [/flow_unreadable/, 'الرسمة فيها حاجة مش مفهومة. ارجع خطوة', 'The drawing cannot be read. Undo the last change'],
  [/flow_built_in/, 'ده فلو أساسي. عدّله بس مينفعش يقف أو يتمسح', 'This flow is built in. Edit it; it cannot be switched off or deleted'],
  [/flow_used/, 'الفلو ده مشيت عليه بلاغات. وقّفه بدل ما تمسحه', 'Reports went through this flow. Switch it off instead'],
  [/set_in_flow/, 'ده بيتظبط من الفلوهات', 'This is set in Flows'],
  [/role_in_flow/, 'الدور ده مستخدم في فلو. شيله من الفلو الأول', 'A flow uses this role. Take it out of the flow first'],
  [/already_answered/, 'حد رد عليها قبلك', 'Somebody has answered it already'],
  [/this step is not yours/, 'الخطوة دي مش عليك', 'This step is not yours'],
  [/first_step/, 'دي أول خطوة، مفيش خطوة قبلها', 'This is the first step'],
  [/the request has moved on|40001|CONFLICT/, 'حد غيّر الطلب قبلك. اتحدّث، جرّب تاني', 'Someone changed it before you. It was refreshed, try again'],
  [/FORBIDDEN|42501|permission denied|row-level security/, 'الصلاحية بتاعتك متسمحش بكده', 'You do not have permission for this'],
  [/duplicate key|23505/, 'الكود ده موجود قبل كده', 'This code already exists'],
  [/foreign key|23503/, 'مينفعش يتمسح لأنه مستخدم في حاجة تانية', 'It cannot be deleted because something uses it'],
  [/violates check constraint|23514/, 'في بيان مش مظبوط، راجعه', 'One of the values is not valid'],
  [/NOT_A_SOUND/, 'ده مش ملف صوت', 'This is not a sound file'],
  [/FILE_TOO_BIG|exceeded the maximum allowed size/, 'الملف كبير. أكبر حجم 10 ميجا', 'The file is too big. 10 MB at most'],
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
  const left = text.match(/STOCK_NOT_ENOUGH: ([\d.]+)/)
  if (left) return ar ? `الموجود في المخزن ${left[1]} بس` : `Only ${left[1]} in the store`
  const free = Number(text.match(/shift_full (\d+)/)?.[1] ?? 0)
  if (free) return ar ? `الوردية دي فاضل فيها ${minutesText(free, 'ar')} ورا بعض بس. راجع المدة، أو اختار الوردية اللي قبلها لو كان فيها، أو قسمها على توقفين` : `This shift has only ${minutesText(free, 'en')} in a row left. Check the length, choose the shift before if it was then, or log it as two stops`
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
