import { supabase } from './supabase'
import { EMPLOYEE_LOGIN_DOMAIN } from '../lib/loginId'

/**
 * Signs in with the employee code. The server finds the account behind the code and checks the password itself,
 * so neither side ever shows whose e-mail it is. A server from before 1.5 has no such door:
 * there a code is the start of the internal address.
 */
export async function signInWithCode(code: string, password: string) {
  const { data, error } = await supabase!.functions.invoke('code-login', { body: { code, password } })
  if (!error && data?.access_token) return supabase!.auth.setSession(data)
  const response = (error as { context?: unknown } | null)?.context
  const answer = response instanceof Response ? await response.clone().json().catch(() => null) as { error_code?: string; msg?: string } | null : null
  if (answer?.error_code) throw new Error(answer.msg || 'Invalid login credentials')
  return supabase!.auth.signInWithPassword({ email: `${code.toLowerCase()}@${EMPLOYEE_LOGIN_DOMAIN}`, password })
}
