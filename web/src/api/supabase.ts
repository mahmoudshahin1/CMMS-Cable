import { createClient, type RealtimeChannel } from '@supabase/supabase-js'
import { safeRandomUUID } from '../lib/uuid'

// 'origin' = the API is served by the same host as this page (factory proxy),
// so one build works on the LAN address and on a public address.
const url = import.meta.env.VITE_SUPABASE_URL === 'origin'
  ? window.location.origin
  : import.meta.env.VITE_SUPABASE_URL
const anonKey = import.meta.env.VITE_SUPABASE_ANON_KEY

export const supabase = url && anonKey ? createClient(url, anonKey) : null
export const supabaseConfigError = !supabase
  ? 'Server connection is not configured: add VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY when building the web app. — إعدادات الاتصال بالسيرفر غير موجودة: أضف VITE_SUPABASE_URL و VITE_SUPABASE_ANON_KEY عند بناء الويب.'
  : null

/**
 * A realtime channel with its own topic. Opening a page again before its old channel has closed
 * would otherwise return that old, already subscribed channel, and adding listeners to it throws.
 */
export function liveChannel(name: string): RealtimeChannel {
  if (!supabase) throw new Error('Supabase is not configured')
  return supabase.channel(`${name}-${safeRandomUUID()}`)
}
