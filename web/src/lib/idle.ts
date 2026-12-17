// Shared state for the inactivity sign-out (see components/IdleLogout.vue).
// The last-activity time lives in localStorage so every open tab shares it,
// and a browser reopened long after the last use signs out at once.
export const IDLE_SETTING_KEY = 'idle_timeout_minutes'
export const IDLE_DEFAULT_MINUTES = 60
export const LAST_ACTIVITY_KEY = 'cmms-last-activity'

let memoryLastActivity = 0

export function markActivity(at = Date.now()) {
  memoryLastActivity = at
  try { window.localStorage.setItem(LAST_ACTIVITY_KEY, String(at)) } catch { /* storage blocked: memory still works */ }
}

export function readLastActivity(): number {
  let stored = 0
  try { stored = Number(window.localStorage.getItem(LAST_ACTIVITY_KEY)) || 0 } catch { /* ignore */ }
  const latest = Math.max(stored, memoryLastActivity)
  if (latest === 0) { markActivity(); return memoryLastActivity } // nothing recorded yet: start counting now
  return latest
}
