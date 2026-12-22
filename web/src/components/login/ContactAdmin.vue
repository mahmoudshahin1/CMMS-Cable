<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { CircleCheckBig, Copy, Mail, MessageCircle, Send, X } from 'lucide-vue-next'
import { ADMIN_EMAIL_FALLBACK, fetchContact, sendToAdmin, type ContactTopic } from '../../api/support'
import { useSave } from '../../lib/adminUi'
import { safeRandomUUID } from '../../lib/uuid'
import Notices from '../admin/Notices.vue'

// Writing to the system admin from the sign-in page. The message lands in the admin's
// inbox inside the system; WhatsApp and e-mail stay as other ways to say the same thing.
const props = defineProps<{ login: string; topic: ContactTopic }>()
const emit = defineEmits<{ close: [] }>()
const { busy, error, run, tx } = useSave()

const START: Record<ContactTopic, [string, string]> = {
  locked: ['حسابي اتقفل بعد محاولات دخول غلط، ومحتاج أفتحه.', 'My account was locked after wrong sign-in attempts and I need it opened.'],
  password: ['نسيت كلمة السر، ومحتاج واحدة جديدة.', 'I forgot my password and need a new one.'],
  other: ['', ''],
}
const name = ref('')
const login = ref(props.login.trim())
const phone = ref('')
const message = ref(tx(...START[props.topic]))
const sent = ref(false)
const copied = ref(false)
const email = ref(ADMIN_EMAIL_FALLBACK)
const whatsapp = ref('')
// The same id on every try: a message sent twice on a weak connection arrives once.
const id = safeRandomUUID()
onMounted(async () => { const c = await fetchContact(); email.value = c.email; whatsapp.value = c.whatsapp })

const text = computed(() => [message.value.trim(), '', `${tx('الاسم', 'Name')}: ${name.value.trim()}`, `${tx('الكود أو الإيميل', 'Code or e-mail')}: ${login.value.trim()}`].join('\n'))
const whatsappUrl = computed(() => `https://wa.me/${whatsapp.value}?text=${encodeURIComponent(text.value)}`)
const mailUrl = computed(() => `mailto:${email.value}?subject=${encodeURIComponent('Energya Cable Maintenance')}&body=${encodeURIComponent(text.value)}`)
async function send() { sent.value = await run(() => sendToAdmin({ id, name: name.value, login: login.value, phone: phone.value, message: message.value, topic: props.topic })) }
async function copy() {
  try {
    if (navigator.clipboard?.writeText) await navigator.clipboard.writeText(email.value)
    else {
      // The factory server is plain HTTP, where the clipboard needs the old way.
      const box = Object.assign(document.createElement('textarea'), { value: email.value })
      document.body.appendChild(box)
      box.select()
      document.execCommand('copy')
      box.remove()
    }
    copied.value = true
  } catch { /* the address is on the page to copy by hand */ }
}
</script>

<template>
  <div class="fixed inset-0 z-50 grid place-items-center overflow-y-auto bg-slate-950/50 p-4" @click.self="emit('close')" @keydown.esc="emit('close')">
    <div role="dialog" aria-modal="true" aria-labelledby="contact-title" class="rise-in w-full max-w-md rounded-2xl bg-white p-5 shadow-2xl sm:p-6" data-testid="contact-admin">
      <div class="flex items-start justify-between gap-3"><h2 id="contact-title" class="text-lg font-extrabold text-slate-900">{{ tx('رسالة لمدير النظام', 'Message to the system admin') }}</h2><button type="button" class="rounded-lg p-1 text-slate-500 hover:bg-slate-100" :aria-label="tx('قفل', 'Close')" @click="emit('close')"><X :size="19" /></button></div>

      <div v-if="sent" class="py-6 text-center" role="status"><CircleCheckBig :size="44" class="mx-auto text-emerald-600" /><p class="mt-3 text-base font-extrabold text-slate-900">{{ tx('الرسالة وصلت لمدير النظام', 'The admin has your message') }}</p><p class="mt-1 text-sm text-slate-600">{{ phone.trim() ? tx('هيكلمك على رقمك.', 'You will be contacted on your number.') : tx('جرّب تدخل بعد شوية، أو كلّمه لو مستعجل.', 'Try signing in later, or call if it is urgent.') }}</p><button type="button" class="mt-5 w-full rounded-xl bg-brand px-4 py-3 text-sm font-bold text-white hover:bg-brand-dark" @click="emit('close')">{{ tx('تمام', 'OK') }}</button></div>

      <form v-else class="mt-4 space-y-3" @submit.prevent="send">
        <label class="lbl">{{ tx('اسمك', 'Your name') }}<input v-model="name" required minlength="2" maxlength="80" autocomplete="name" autofocus class="form-control mt-1 !min-h-11 !py-2" /></label>
        <div class="grid grid-cols-2 gap-3"><label class="lbl">{{ tx('كودك أو إيميلك', 'Your code or e-mail') }}<input v-model="login" maxlength="120" class="form-control mt-1 !min-h-11 !py-2" dir="ltr" /></label><label class="lbl">{{ tx('موبايلك', 'Your phone') }}<input v-model="phone" type="tel" inputmode="tel" maxlength="20" autocomplete="tel" class="form-control mt-1 !min-h-11 !py-2" dir="ltr" /></label></div>
        <label class="lbl">{{ tx('طلبك', 'Your request') }}<textarea v-model="message" required minlength="3" maxlength="1000" rows="3" class="form-control mt-1 !min-h-0"></textarea></label>
        <Notices :error="error" />
        <button class="inline-flex w-full items-center justify-center gap-2 rounded-xl bg-brand px-4 py-3 text-sm font-extrabold text-white transition hover:bg-brand-dark disabled:opacity-60" :disabled="busy"><Send :size="16" />{{ busy ? tx('بيبعت…', 'Sending…') : tx('ابعت', 'Send') }}</button>
      </form>

      <div v-if="!sent" class="mt-4 border-t border-slate-100 pt-3"><p class="mb-2 text-xs font-bold text-slate-500">{{ tx('أو كلّمه من هنا', 'Or reach the admin here') }}</p>
        <div class="flex flex-wrap gap-2"><a v-if="whatsapp" :href="whatsappUrl" target="_blank" rel="noopener" class="alt !border-emerald-300 !text-emerald-800"><MessageCircle :size="15" />{{ tx('واتساب', 'WhatsApp') }}</a><a :href="mailUrl" class="alt"><Mail :size="15" />{{ tx('إيميل', 'E-mail') }}</a><button type="button" class="alt" @click="copy"><Copy :size="15" />{{ copied ? tx('اتنسخ', 'Copied') : tx('انسخ الإيميل', 'Copy e-mail') }}</button></div><p class="mt-2 select-all text-xs text-slate-500" dir="ltr">{{ email }}</p></div>
    </div>
  </div>
</template>

<style scoped>
.lbl { display: block; font-size: .8rem; font-weight: 700; color: #475569; }
.alt { display: inline-flex; flex: 1 1 0; align-items: center; justify-content: center; gap: .4rem; white-space: nowrap; border: 1px solid #e2e8f0; border-radius: .75rem; padding: .6rem .75rem; font-size: .8rem; font-weight: 700; color: #334155; }
.alt:hover { background: #f8fafc; }
</style>
