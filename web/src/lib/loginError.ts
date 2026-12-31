// Why signing in did not work, from what the sign-in service answered.
// A locked account answers "LOGIN_LOCKED:<minutes left>:<tries allowed> ..."
// (public.password_verification_attempt in the database).

export type LoginLock = { minutes: number; tries: number }

export function readLock(message: string): LoginLock | null {
  const hit = message.match(/^LOGIN_LOCKED:(\d+):(\d+)/)
  return hit ? { minutes: Number(hit[1]), tries: Number(hit[2]) } : null
}

export function loginErrorText(cause: unknown, ar: boolean): string {
  const text = cause instanceof Error ? cause.message : String(cause ?? '')
  const wait = text.match(/^DEVICE_WAIT:(\d+)/)
  if (wait) return ar ? `محاولات دخول غلط كتير على الجهاز ده. استنى ${wait[1]} دقيقة.` : `Too many wrong tries on this device. Wait ${wait[1]} min.`
  const lock = readLock(text)
  if (lock) return ar ? `الحساب مقفول. هيفتح لوحده بعد ${lock.minutes} دقيقة.` : `The account is locked. It opens by itself in ${lock.minutes} min.`
  if (/invalid login credentials/i.test(text))
    return ar ? 'كود الموظف أو كلمة السر غلط. لو اتكررت كذا مرة الحساب هيتقفل.' : 'Wrong code or password. Too many wrong tries lock the account.'
  if (/banned/i.test(text)) return ar ? 'الحساب ده موقوف. تواصل مع مدير النظام.' : 'This account is switched off. Contact the system admin.'
  if (/failed to fetch|networkerror|load failed/i.test(text)) return ar ? 'مفيش اتصال بالسيرفر. جرّب تاني.' : 'No connection to the server. Try again.'
  return text || (ar ? 'تعذر تسجيل الدخول.' : 'Could not sign in.')
}
