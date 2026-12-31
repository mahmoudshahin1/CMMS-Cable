// Stops one browser from trying code after code: after TRIES wrong passwords in WINDOW,
// whoever's they were, it waits. The server locks each account on its own.
// The same numbers as mobile/lib/features/auth/data/device_login_guard.dart.
export const TRIES = 10
export const WINDOW = 10 * 60_000
const KEY = 'cmms.wrong-sign-ins'

let memory: number[] = []

function recent(now: number): number[] {
  let all = memory
  try {
    const stored: unknown = JSON.parse(localStorage.getItem(KEY) ?? 'null')
    if (Array.isArray(stored)) all = stored.filter((x): x is number => typeof x === 'number')
  } catch { /* a browser that keeps nothing */ }
  return all.filter((at) => at <= now && now - at < WINDOW).sort((a, b) => a - b)
}

/** Minutes still to wait, or 0 when this device may try. */
export function minutesLeft(now = Date.now()): number {
  const list = recent(now)
  return list.length < TRIES ? 0 : Math.ceil((list[list.length - TRIES]! + WINDOW - now) / 60_000)
}

export function wrongPassword(now = Date.now()): void {
  memory = [...recent(now), now]
  try { localStorage.setItem(KEY, JSON.stringify(memory)) } catch { /* kept in memory */ }
}
