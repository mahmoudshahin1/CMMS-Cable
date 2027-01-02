import { createPinia, setActivePinia } from 'pinia'
import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('../../api/supabase', () => ({ supabase: null, liveChannel: vi.fn() }))
import { useAuthStore } from '../../stores/auth'
import router from '..'

// Somebody who works with the phone app only, with the first password the admin gave.
describe('a person without web access', () => {
  beforeEach(() => setActivePinia(createPinia()))

  it('changes the first password and then is shown the phone app', async () => {
    const auth = useAuthStore()
    vi.spyOn(auth, 'initialize').mockResolvedValue(undefined)
    Object.defineProperty(auth, 'isAuthenticated', { get: () => true })
    auth.webAccess = false
    auth.mustChangePassword = true
    await router.push('/dashboard')
    expect(router.currentRoute.value.path).toBe('/change-password')
    await router.push('/no-access')
    expect(router.currentRoute.value.path).toBe('/change-password')
    auth.mustChangePassword = false
    await router.push('/dashboard')
    expect(router.currentRoute.value.path).toBe('/no-access')
  })
})
