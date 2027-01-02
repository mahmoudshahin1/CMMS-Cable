<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue'
import { Moon, Sun, SunMedium } from 'lucide-vue-next'
import { friendlyError } from '../../lib/adminUi'
import { logInternalStop, logShiftStop } from '../../lib/machineReports'
import { lastDayOf, minutesText, shiftAndDay, shiftHours, shiftName, shiftNow, SHIFTS, timesInShift, type Shift } from '../../lib/shifts'
import { safeRandomUUID } from '../../lib/uuid'
import { useConfigStore } from '../../stores/config'
import { useLocaleStore } from '../../stores/locale'

// A stop that stays on the machine: why, which shift, how long. The clock times only for whoever knows them.
const props = defineProps<{ machineId: string }>()
/** `saved` names the machine it was saved on; `busy` is for whoever offers another choice meanwhile. */
const emit = defineEmits<{ saved: [machineId: string]; busy: [value: boolean] }>()
const config = useConfigStore()
const locale = useLocaleStore()
const lang = computed(() => locale.locale)
const tx = (ar: string, en: string) => (lang.value === 'ar' ? ar : en)

const OTHER = '…'
const QUICK = [15, 30, 60, 120]
const ICONS = { shift1: Sun, shift2: SunMedium, shift3: Moon }
const picked = ref('')
const written = ref('')
// The shift is filled in from the time the page is opened, and changed only when it was another one.
// The page stays open for hours: the shift and the day follow the clock while nothing is filled in.
const now = ref(new Date())
const shift = ref<Shift>(shiftNow(config.shifts))
const day = ref(lastDayOf(shift.value, config.shifts))
const changing = ref(false)
const chosen = ref(false) // the shift or the day
const dayPicked = ref(false)
let carried = '' // the shift that was running when a stop was saved with a chosen shift
const tried = ref(false)
const hours = ref<number | ''>('')
const mins = ref<number | ''>('')
const exact = ref(false)
const from = ref('')
const to = ref('')
const saving = ref(false)
const error = ref('')
let command = safeRandomUUID()

const reason = computed(() => (picked.value === OTHER || !config.stopReasons.length ? written.value : picked.value).trim())
const times = computed(() => (exact.value && from.value && to.value ? timesInShift(day.value, shift.value, from.value, to.value, config.shifts) : null))
const minutes = computed(() => (exact.value ? (times.value ? (times.value.to.getTime() - times.value.from.getTime()) / 60_000 : 0) : (Number(hours.value) || 0) * 60 + (Number(mins.value) || 0)))
const latestDay = computed(() => lastDayOf(shift.value, config.shifts, now.value))
const running = computed(() => { const s = shiftNow(config.shifts, now.value); return `${s} ${lastDayOf(s, config.shifts, now.value)}` })
const isRunning = computed(() => `${shift.value} ${day.value}` === running.value)

function followClock() {
  now.value = new Date()
  const filled = picked.value || written.value || hours.value !== '' || mins.value !== '' || from.value || to.value
  if (filled || tried.value) return
  // A choice carried over from a saved stop ends with the shift it was made in.
  if (carried && carried !== running.value) { chosen.value = false; carried = '' }
  if (chosen.value) return
  shift.value = shiftNow(config.shifts, now.value)
  day.value = latestDay.value
}
let timer: number | undefined
onMounted(() => { timer = window.setInterval(followClock, 30_000) })
onUnmounted(() => window.clearInterval(timer))
watch(() => config.shifts, followClock)
watch(saving, (value) => emit('busy', value))

const shiftBox = ref<HTMLElement | null>(null)
async function changeShift() {
  changing.value = true
  await nextTick()
  shiftBox.value?.querySelector<HTMLElement>('[aria-checked="true"]')?.focus()
}
function choose() { chosen.value = true; carried = '' }
function pickDay() { choose(); dayPicked.value = true }
function chooseShift(s: Shift) {
  choose()
  now.value = new Date()
  shift.value = s
  // A day somebody picked stays, unless this shift has not begun on it yet.
  if (!dayPicked.value || !day.value || day.value > latestDay.value) { day.value = latestDay.value; dayPicked.value = false }
}
function setMinutes(m: number) { exact.value = false; hours.value = Math.floor(m / 60) || ''; mins.value = m % 60 || '' }
// A changed form is another stop; only the same one sent again keeps its name.
watch([() => props.machineId, reason, shift, day, minutes, from, exact], () => { command = safeRandomUUID(); error.value = '' })

async function save() {
  error.value = ''
  if (!props.machineId) { error.value = tx('اختار الماكينة', 'Choose a machine'); return }
  if (!reason.value) { error.value = tx('اختار السبب أو اكتبه', 'Choose the cause or write it'); return }
  if (!day.value) { error.value = tx('اختار اليوم', 'Choose the day'); return }
  if (exact.value && from.value && to.value && !times.value) { error.value = tx(`الوقت لازم يكون جوه ${shiftName(shift.value, 'ar')}، والنهاية بعد البداية`, `The times must be inside the ${shiftName(shift.value, 'en').toLowerCase()}, the end after the start`); return }
  if (minutes.value <= 0) { error.value = exact.value ? tx('اكتب من الساعة كام لحد كام', 'Type from when to when') : tx('اكتب المدة', 'Type how long it took'); return }
  if (minutes.value > 1440) { error.value = tx('المدة أطول من الوردية', 'That is longer than a shift'); return }
  saving.value = tried.value = true
  const savedOn = props.machineId
  try {
    const stop = { command, machineId: props.machineId, reason: reason.value }
    if (times.value) await logInternalStop({ ...stop, startedAt: times.value.from, endedAt: times.value.to })
    else await logShiftStop({ ...stop, day: day.value, shift: shift.value, minutes: minutes.value })
    picked.value = written.value = from.value = to.value = ''
    hours.value = mins.value = ''
    exact.value = false
    command = safeRandomUUID()
    tried.value = dayPicked.value = changing.value = false // the shift and the day stay, for the next stop of the same shift
    if (chosen.value) carried = running.value
    emit('saved', savedOn)
  } catch (e) { error.value = friendlyError(e, lang.value === 'ar') } finally { saving.value = false }
}
</script>

<template>
  <form class="surface-card grid gap-5 p-4 sm:p-5" data-testid="internal-stop-form" @submit.prevent="save">
    <fieldset class="contents" :disabled="saving">
    <div class="grid gap-3 sm:grid-cols-2">
      <label v-if="config.stopReasons.length" class="field">{{ tx('سبب التوقف', 'Why it stopped') }}
        <select v-model="picked" class="form-control" data-testid="internal-reason">
          <option value="" disabled>{{ tx('اختار السبب', 'Choose the cause') }}</option>
          <option v-for="r in config.stopReasons" :key="r" :value="r">{{ r }}</option>
          <option :value="OTHER">{{ tx('سبب تاني (اكتبه)', 'Another cause (write it)') }}</option>
        </select>
      </label>
      <label v-if="picked === OTHER || !config.stopReasons.length" class="field">{{ tx('اكتب السبب', 'Write the cause') }}
        <input v-model="written" class="form-control" maxlength="500" data-testid="internal-reason-text" />
      </label>
    </div>

    <div ref="shiftBox" class="field"><span id="stop-shift">{{ tx('الوردية', 'Shift') }}</span>
      <div v-if="!changing" class="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-lg border border-slate-200 bg-slate-50 px-3 py-2.5" data-testid="internal-shift-line">
        <component :is="ICONS[shift]" :size="20" class="text-brand" />
        <span class="text-sm text-brand-navy">{{ day ? shiftAndDay(shift, day, lang) : shiftName(shift, lang) }}</span>
        <span class="text-xs font-semibold text-slate-500"><bdi dir="ltr">{{ shiftHours(shift, config.shifts) }}</bdi></span>
        <button type="button" class="ms-auto text-xs font-bold text-brand hover:underline" data-testid="internal-change-shift" @click="changeShift">{{ tx('وردية أو يوم تاني', 'Another shift or day') }}</button>
      </div>
      <template v-else>
        <div class="grid grid-cols-3 gap-2" role="radiogroup" aria-labelledby="stop-shift">
          <button v-for="s in SHIFTS" :key="s" type="button" role="radio" class="pick-tile" :class="{ on: shift === s }" :aria-checked="shift === s" :data-testid="`internal-${s}`" @click="chooseShift(s)">
            <component :is="ICONS[s]" :size="20" /><span>{{ shiftName(s, lang) }}</span><small dir="ltr">{{ shiftHours(s, config.shifts) }}</small>
          </button>
        </div>
        <label class="flex flex-wrap items-center gap-2 font-semibold">{{ tx('يوم', 'Of') }}
          <input v-model="day" type="date" @input="pickDay" class="form-control !min-h-10 !w-auto !py-1.5" :max="latestDay" required data-testid="internal-day" />
          <span v-if="day" class="text-xs text-slate-500">{{ shiftAndDay(shift, day, lang) }}</span>
        </label>
      </template>
      <p v-if="!isRunning" class="text-xs font-semibold text-amber-700" data-testid="internal-not-running">{{ tx('دي مش الوردية الشغالة دلوقتي.', 'This is not the shift running now.') }}</p>
    </div>

    <div class="field"><span>{{ tx('وقفت قد إيه؟', 'How long?') }}<b v-if="minutes > 0" class="ms-2 text-brand-navy" data-testid="internal-length">{{ minutesText(minutes, lang) }}</b></span>
      <template v-if="!exact">
        <div class="flex flex-wrap items-center gap-2">
          <button v-for="m in QUICK" :key="m" type="button" class="chip" :class="{ 'is-on': minutes === m }" :aria-pressed="minutes === m" :data-testid="`internal-quick-${m}`" @click="setMinutes(m)">{{ minutesText(m, lang) }}</button>
        </div>
        <div class="flex flex-wrap items-center gap-2 font-semibold">{{ tx('أو اكتب', 'Or type') }}
          <input v-model="hours" type="number" min="0" max="24" step="1" inputmode="numeric" class="form-control !w-20 text-center" :aria-label="tx('ساعات', 'Hours')" data-testid="internal-hours" />{{ tx('ساعة', 'h') }}
          <input v-model="mins" type="number" min="0" max="1440" step="1" inputmode="numeric" class="form-control !w-20 text-center" :aria-label="tx('دقايق', 'Minutes')" data-testid="internal-minutes" />{{ tx('دقيقة', 'min') }}
        </div>
      </template>
      <div v-else class="grid grid-cols-2 gap-3">
        <label class="field">{{ tx('من الساعة', 'From') }}<input v-model="from" type="time" class="form-control" data-testid="internal-from" /></label>
        <label class="field">{{ tx('لحد الساعة', 'To') }}<input v-model="to" type="time" class="form-control" data-testid="internal-to" /></label>
      </div>
      <button type="button" class="justify-self-start text-xs font-bold text-brand hover:underline" data-testid="internal-exact" @click="exact = !exact">{{ exact ? tx('مش فاكر الساعة، هكتب المدة بس', 'I only know how long') : tx('عارف الساعة بالظبط؟ (اختياري)', 'Know the exact time? (optional)') }}</button>
    </div>

    </fieldset>
    <p v-if="error" class="rounded-lg bg-red-50 p-3 text-sm font-semibold text-red-700" role="alert">{{ error }}</p>
    <button class="btn-blue justify-center !py-3 !text-sm" :disabled="saving" data-testid="internal-save">{{ saving ? tx('جارٍ الحفظ…', 'Saving…') : tx('سجّل التوقف', 'Log the stop') }}</button>
  </form>
</template>

<style scoped>
.field { display: grid; min-width: 0; align-content: start; gap: .5rem; font-size: .8rem; font-weight: 700; color: #475569; }
</style>
