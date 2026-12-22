<script setup lang="ts">
import { ref } from 'vue'
import { useRouter } from 'vue-router'
import { KeyRound, LogOut, ShieldAlert } from 'lucide-vue-next'
import { useAuthStore } from '../stores/auth'
import { useLocaleStore } from '../stores/locale'
import { useConfigStore } from '../stores/config'

const router = useRouter()
const auth = useAuthStore()
const locale = useLocaleStore()
const t = locale.t

const newPassword = ref('')
const confirmPassword = ref('')
const saving = ref(false)
const error = ref('')

async function handleSubmit() {
  error.value = ''
  if (newPassword.value.length < 8) {
    error.value = t('changePassword.minLength')
    return
  }
  if (newPassword.value !== confirmPassword.value) {
    error.value = t('changePassword.mismatch')
    return
  }
  saving.value = true
  try {
    await auth.completePasswordChange(newPassword.value)
    await router.replace(auth.webAccess ? useConfigStore().home : '/no-access')
  } catch (cause) {
    error.value = cause instanceof Error ? cause.message : t('changePassword.failed')
  } finally {
    saving.value = false
  }
}

async function handleSignOut() {
  await auth.signOut()
  await router.replace('/login')
}
</script>

<template>
  <main class="flex min-h-screen items-center justify-center bg-slate-100 p-4" :dir="locale.direction">
    <section class="w-full max-w-md rounded-xl border border-slate-200 bg-white p-7">
      <div class="mb-4 inline-flex h-12 w-12 items-center justify-center rounded-xl bg-amber-100 text-amber-700">
        <ShieldAlert :size="24" />
      </div>
      <h1 class="text-2xl font-extrabold text-brand-navy">{{ t('changePassword.title') }}</h1>
      <p class="mt-2 text-sm leading-6 text-slate-600">{{ t('changePassword.subtitle') }}</p>

      <form class="mt-6 space-y-4" @submit.prevent="handleSubmit">
        <label class="grid gap-1.5 text-sm font-bold text-slate-700">
          {{ t('changePassword.newLabel') }}
          <input
            v-model="newPassword"
            type="password"
            required
            minlength="8"
            autocomplete="new-password"
            dir="ltr"
            class="form-control"
            placeholder="••••••••"
          />
        </label>

        <label class="grid gap-1.5 text-sm font-bold text-slate-700">
          {{ t('changePassword.confirmLabel') }}
          <input
            v-model="confirmPassword"
            type="password"
            required
            minlength="8"
            autocomplete="new-password"
            dir="ltr"
            class="form-control"
            placeholder="••••••••"
          />
        </label>

        <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm font-semibold text-red-700" role="alert">
          {{ error }}
        </p>

        <button
          type="submit"
          :disabled="saving"
          class="flex w-full items-center justify-center gap-2 rounded-xl bg-brand px-4 py-3 text-sm font-extrabold text-white shadow-sm hover:bg-brand-dark disabled:opacity-50"
        >
          <KeyRound :size="16" />
          {{ saving ? t('changePassword.saving') : t('changePassword.submit') }}
        </button>
      </form>

      <button
        type="button"
        class="mt-4 inline-flex items-center gap-1.5 text-xs font-bold text-slate-500 hover:text-brand"
        @click="handleSignOut"
      >
        <LogOut :size="14" />
        {{ t('nav.logout') }}
      </button>
    </section>
  </main>
</template>
