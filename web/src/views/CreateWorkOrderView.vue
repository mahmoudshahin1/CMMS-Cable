<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import {
  AlertTriangle,
  ArrowLeft,
  ArrowRight,
  Camera,
  Check,
  ChevronDown,
  Mic,
  Search,
  Send,
  Settings2,
  Square,
  TimerReset,
  Trash2,
  Upload,
  Wrench,
  Zap,
} from 'lucide-vue-next'
import { supabase } from '../api/supabase'
import InternalStopForm from '../components/reports/InternalStopForm.vue'
import StatusBadge from '../components/StatusBadge.vue'
import { useAuthStore } from '../stores/auth'
import { useDeptScopeStore } from '../stores/deptScope'
import { useFactoryStore } from '../stores/factory'
import { useConfigStore } from '../stores/config'
import { useLocaleStore } from '../stores/locale'
import { friendlyError } from '../lib/adminUi'
import { noteSavedStop } from '../lib/savedStop'
import { safeRandomUUID } from '../lib/uuid'
import {
  type BreakdownType,
  createWorkOrder,
  departmentLabel,
  priorityInfo,
  typeLabel,
  uploadWorkOrderPhoto,
  uploadWorkOrderVoiceNote,
  workOrderPriorities,
  workOrderTypes,
} from '../lib/workOrders'

type MachineRow = {
  id: string
  code: string
  name: string
  department: string
  status: string
  sub_category?: string | null
}

type PendingPhoto = {
  id: string
  file: File
  previewUrl: string
}

const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const config = useConfigStore()
const deptScope = useDeptScopeStore()
const factory = useFactoryStore()
const locale = useLocaleStore()
const t = locale.t

const machines = ref<MachineRow[]>([])
const loadingMachines = ref(true)
const loadError = ref('')
const machineSearch = ref('')
const machineDropdownOpen = ref(false)
const machinePickerRef = ref<HTMLElement | null>(null)
const selectedMachineId = ref('')

const type = ref<'breakdown' | 'preventive' | 'corrective' | 'inspection'>('breakdown')
const priority = ref<string>('high')
const breakdownType = ref<BreakdownType | ''>('')
const title = ref('')
const description = ref('')

const photos = ref<PendingPhoto[]>([])
const fileInputRef = ref<HTMLInputElement | null>(null)
const audioInputRef = ref<HTMLInputElement | null>(null)

// Voice note state
const isRecording = ref(false)
const recordingSeconds = ref(0)
const voiceSupported = typeof window !== 'undefined' && typeof MediaRecorder !== 'undefined' && Boolean(navigator.mediaDevices?.getUserMedia)
const voiceBlob = ref<Blob | null>(null)
const voiceExt = ref('webm')
const voicePreviewUrl = ref('')
const voiceError = ref('')
let mediaRecorder: MediaRecorder | null = null
let mediaStream: MediaStream | null = null
let recordTimer: number | null = null
let audioChunks: BlobPart[] = []

const submitting = ref(false)
const submitStep = ref('')
const submitError = ref('')

const canCreate = computed(() => config.can('order_create'))

// A fault goes to maintenance; a stop of the work itself stays on the machine.
const mayLogStop = computed(() => config.internalStops !== 'off' && config.can('stop_log'))
const chosen = ref<'fault' | 'stop' | ''>('')
const reportKind = computed(() => (mayLogStop.value ? chosen.value : 'fault'))
const reportKinds = [
  { key: 'fault', icon: Wrench, ar: 'عطل صيانة', en: 'Maintenance fault', arNote: 'ميكانيكا أو كهرباء، ويوصل للصيانة', enNote: 'Mechanical or electrical; maintenance gets it' },
  { key: 'stop', icon: TimerReset, ar: 'توقف داخلي', en: 'Internal stop', arNote: 'تغيير مقاس أو راحة أو غيره، ويتسجل على الماكينة بس', enNote: 'Size change, break or other; kept on the machine only' },
] as const
/** The steps after the machine, one further on when there is a choice to make first. */
const step = (n: number) => (mayLogStop.value ? n + 1 : n)
const stopBusy = ref(false)
function stopSaved(machineId: string) {
  noteSavedStop()
  void router.push({ path: `/machines/${encodeURIComponent(machineId)}`, query: { stops: 'internal' } })
}

const creatableMachines = computed(() =>
  machines.value.filter((m) => deptScope.canActOnDept(m.department) && factory.matchesDept(m.department)),
)

const filteredMachines = computed(() => {
  const q = machineSearch.value.trim().toLowerCase()
  if (!q) return creatableMachines.value
  return creatableMachines.value.filter((m) =>
    [m.code, m.name, m.department, departmentLabel(m.department, locale.locale), m.sub_category]
      .some((v) => v?.toLowerCase().includes(q)),
  )
})

const selectedMachine = computed(() =>
  creatableMachines.value.find((m) => m.id === selectedMachineId.value) ?? null,
)

const tx = (ar: string, en: string) => (locale.locale === 'ar' ? ar : en)
const breakdownTypes: { key: BreakdownType; icon: typeof Zap }[] = [
  { key: 'mechanical', icon: Settings2 },
  { key: 'electrical', icon: Zap },
]
// Only the common faults that fit the chosen type, so the list stays short.
const presets = computed(() => config.commonFaults
  .filter((p) => !breakdownType.value || breakdownType.value === 'mechanical_electrical' || p.kind === breakdownType.value)
  .map((p) => tx(p.ar, p.en || p.ar)))

const formattedTimer = computed(() => {
  const mins = Math.floor(recordingSeconds.value / 60).toString().padStart(2, '0')
  const secs = (recordingSeconds.value % 60).toString().padStart(2, '0')
  return `${mins}:${secs}`
})

function selectMachineFromSearch(m: MachineRow) {
  selectedMachineId.value = m.id
  machineSearch.value = ''
  machineDropdownOpen.value = false
}

function handleDocumentClick(e: MouseEvent) {
  if (machinePickerRef.value && !machinePickerRef.value.contains(e.target as Node)) {
    machineDropdownOpen.value = false
  }
}

onMounted(async () => {
  document.addEventListener('click', handleDocumentClick)
  if (!supabase) {
    loadError.value = t('workOrders.supabaseMissing')
    loadingMachines.value = false
    return
  }
  try {
    const { data, error } = await supabase
      .from('v_machine_status_live')
      // Every column: `sub_category` is not in this view on every installation, and naming a missing one fails the page.
      .select('*')
      .order('code')
    if (error) throw error
    machines.value = (data ?? []) as MachineRow[]
    const queryMachine = typeof route.query.machine === 'string' ? route.query.machine.trim() : ''
    if (queryMachine) {
      const match = creatableMachines.value.find(
        (m) => m.id === queryMachine || m.code.toLowerCase() === queryMachine.toLowerCase(),
      )
      if (match) selectedMachineId.value = match.id
    }
    // Never guess the machine: a report on the wrong one is worse than one more click.
    if (!selectedMachineId.value && creatableMachines.value.length === 1) {
      selectedMachineId.value = creatableMachines.value[0]!.id
    }
  } catch (cause) {
    loadError.value = friendlyError(cause, locale.locale === 'ar')
  } finally {
    loadingMachines.value = false
  }
})

onUnmounted(() => {
  document.removeEventListener('click', handleDocumentClick)
  stopRecordingCleanup()
  for (const p of photos.value) URL.revokeObjectURL(p.previewUrl)
  if (voicePreviewUrl.value) URL.revokeObjectURL(voicePreviewUrl.value)
})

function selectPreset(e: Event) {
  const select = e.target as HTMLSelectElement
  if (select.value) title.value = select.value
  select.value = ''
}

function addPhotoFiles(fileList: FileList | null) {
  if (!fileList) return
  for (const file of Array.from(fileList)) {
    if (!file.type.startsWith('image/')) continue
    if (photos.value.length >= 6) break
    photos.value.push({
      id: safeRandomUUID(),
      file,
      previewUrl: URL.createObjectURL(file),
    })
  }
}

function onPhotoInput(e: Event) {
  const input = e.target as HTMLInputElement
  addPhotoFiles(input.files)
  input.value = ''
}

function removePhoto(id: string) {
  const target = photos.value.find((p) => p.id === id)
  if (target) URL.revokeObjectURL(target.previewUrl)
  photos.value = photos.value.filter((p) => p.id !== id)
}

function stopRecordingCleanup() {
  if (recordTimer !== null) {
    window.clearInterval(recordTimer)
    recordTimer = null
  }
  if (mediaStream) {
    for (const track of mediaStream.getTracks()) track.stop()
    mediaStream = null
  }
  mediaRecorder = null
  isRecording.value = false
}

async function startRecording() {
  voiceError.value = ''
  if (!voiceSupported) {
    voiceError.value = t('workOrders.voiceNotSupported')
    return
  }
  try {
    discardVoiceNote()
    mediaStream = await navigator.mediaDevices.getUserMedia({ audio: true })
    // The choice may have changed while the browser was asking for the microphone.
    if (reportKind.value !== 'fault') { stopRecordingCleanup(); return }
    const mime = MediaRecorder.isTypeSupported('audio/webm;codecs=opus')
      ? 'audio/webm;codecs=opus'
      : MediaRecorder.isTypeSupported('audio/webm')
        ? 'audio/webm'
        : 'audio/mp4'
    mediaRecorder = new MediaRecorder(mediaStream, { mimeType: mime })
    audioChunks = []
    mediaRecorder.ondataavailable = (ev) => {
      if (ev.data.size > 0) audioChunks.push(ev.data)
    }
    mediaRecorder.onstop = () => {
      const ext = mime.includes('mp4') ? 'm4a' : 'webm'
      const blob = new Blob(audioChunks, { type: mime })
      voiceBlob.value = blob
      voiceExt.value = ext
      voicePreviewUrl.value = URL.createObjectURL(blob)
      stopRecordingCleanup()
    }
    mediaRecorder.start(250)
    isRecording.value = true
    recordingSeconds.value = 0
    recordTimer = window.setInterval(() => {
      recordingSeconds.value += 1
      if (recordingSeconds.value >= 120) stopRecording()
    }, 1000)
  } catch (cause) {
    stopRecordingCleanup()
    voiceError.value = cause instanceof Error ? cause.message : t('workOrders.voiceMicDenied')
  }
}

// The button that stops the recording goes away with the fault's own steps.
watch(reportKind, (kind) => { if (kind !== 'fault' && isRecording.value) stopRecording() })

function stopRecording() {
  if (mediaRecorder && mediaRecorder.state !== 'inactive') {
    mediaRecorder.stop()
  } else {
    stopRecordingCleanup()
  }
}

function onAudioFileSelected(e: Event) {
  const input = e.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  if (!file) return
  discardVoiceNote()
  voiceError.value = ''
  voiceBlob.value = file
  voiceExt.value = file.name.split('.').pop()?.toLowerCase() || 'webm'
  voicePreviewUrl.value = URL.createObjectURL(file)
}

function discardVoiceNote() {
  if (voicePreviewUrl.value) URL.revokeObjectURL(voicePreviewUrl.value)
  voicePreviewUrl.value = ''
  voiceBlob.value = null
}

// The report, its photos and its voice note go one by one. Whatever went is not sent again.
const reportId = safeRandomUUID()
const command = safeRandomUUID()
let reported = false
const sent = new Set<string>()
async function handleSubmit() {
  submitError.value = ''
  if (!canCreate.value) {
    submitError.value = t('workOrders.otherDeptReadOnly')
    return
  }
  if (!selectedMachineId.value) {
    submitError.value = t('workOrders.machineRequired')
    return
  }
  if (type.value === 'breakdown' && !breakdownType.value) {
    submitError.value = t('workOrders.breakdownTypeRequired')
    return
  }
  // A breakdown needs no text: it is titled after the machine and the trade, as on the phone.
  let reportTitle = title.value
  if (!reportTitle.trim() && type.value === 'breakdown' && selectedMachine.value) {
    reportTitle = `${selectedMachine.value.code}: ${t(`workOrders.breakdownTypes.${breakdownType.value}`)}`
  }
  if (!reportTitle.trim()) {
    submitError.value = t('workOrders.titleRequired')
    return
  }

  submitting.value = true
  try {
    submitStep.value = t('workOrders.creating')
    const woId = reportId
    if (!reported) await createWorkOrder({
      id: reportId,
      command,
      title: reportTitle,
      description: description.value,
      machineId: selectedMachineId.value,
      type: type.value,
      priority: priority.value,
      failureCategories: [],
      breakdownType: type.value === 'breakdown' ? (breakdownType.value as BreakdownType) : null,
    })

    reported = true

    if (photos.value.length || voiceBlob.value) {
      submitStep.value = t('workOrders.uploadingEvidence')
      const once = async (key: string, upload: () => Promise<unknown>) => { if (!sent.has(key)) { await upload(); sent.add(key) } }
      const blob = voiceBlob.value
      await Promise.all([...photos.value.map((p) => once(p.id, () => uploadWorkOrderPhoto(woId, p.file))), ...(blob ? [once('voice', () => uploadWorkOrderVoiceNote(woId, blob, voiceExt.value))] : [])])
    }

    await router.push(`/work-orders/${woId}`)
  } catch (cause) {
    const why = friendlyError(cause, locale.locale === 'ar')
    submitError.value = reported ? tx(`البلاغ اتسجل، بس الصور أو الصوت لسه: ${why}. دوس تاني عشان تكمّل.`, `The report was made, but its photos or voice were not sent: ${why}. Press again to finish.`) : why
  } finally {
    submitting.value = false
    submitStep.value = ''
  }
}
</script>

<template>
  <section :dir="locale.direction">
    <div class="mx-auto mb-4 max-w-3xl">
      <div>
        <RouterLink
          to="/work-orders"
          class="group inline-flex items-center gap-2 rounded-lg px-2 py-1 text-sm font-semibold text-brand-dark transition hover:bg-brand-50"
        >
          <component
            :is="locale.direction === 'rtl' ? ArrowRight : ArrowLeft"
            :size="16"
          />
          {{ t('workOrders.back') }}
        </RouterLink>
        <h1 class="mt-2 text-2xl font-extrabold text-brand-navy">{{ mayLogStop ? tx('بلّغ عن عطل أو توقف', 'Report a fault or a stop') : t('nav.reportBreakdown') }}</h1>
        <p class="text-sm text-slate-500">{{ mayLogStop ? tx('اختار الماكينة، وبعدين عطل للصيانة ولا توقف داخلي.', 'Choose the machine, then a fault for maintenance or an internal stop.') : tx('اختار الماكينة ونوع العطل وابعت. البلاغ بيوصل للصيانة على طول.', 'Choose the machine and the breakdown type, then send. Maintenance gets it right away.') }}</p>
      </div>
    </div>

    <p v-if="!canCreate" class="rounded-xl border border-amber-200 bg-amber-50 p-5 text-sm font-semibold text-amber-900">
      {{ t('workOrders.otherDeptReadOnly') }}
    </p>

    <p v-else-if="loadError" class="rounded-xl border border-red-200 bg-red-50 p-5 text-sm font-semibold text-red-800" role="alert">
      {{ loadError }}
    </p>

    <div v-else class="mx-auto grid max-w-3xl gap-4">
      <!-- 1. Machine -->
      <section ref="machinePickerRef" class="panel p-4 sm:p-5">
        <h2 class="step"><i>1</i>{{ t('workOrders.machine') }}</h2>
        <button v-if="selectedMachine && !machineDropdownOpen" type="button" class="picked" :disabled="stopBusy || submitting" data-testid="picked-machine" @click="machineDropdownOpen = true">
          <Check :size="18" class="shrink-0 text-emerald-600" />
          <span class="min-w-0 flex-1 text-start"><b class="block truncate"><bdi>{{ selectedMachine.code }} — {{ selectedMachine.name }}</bdi></b><small class="text-slate-500">{{ departmentLabel(selectedMachine.department, locale.locale) }}{{ auth.isCoverDept(selectedMachine.department) ? ` · ${t('workOrders.coverBadge')}` : '' }}</small></span>
          <StatusBadge :status="selectedMachine.status" />
          <span class="text-xs font-bold text-brand">{{ tx('تغيير', 'Change') }}</span>
        </button>
        <div v-else class="relative">
          <Search :size="16" class="pointer-events-none absolute start-3 top-4 text-slate-400" />
          <input
            v-model="machineSearch"
            type="search"
            class="form-control !ps-10"
            data-testid="create-wo-machine-search"
            :placeholder="t('workOrders.searchMachinePlaceholder')"
            :aria-label="t('workOrders.searchMachinePlaceholder')"
            @focus="machineDropdownOpen = true"
            @input="machineDropdownOpen = true"
            @keydown.escape="machineDropdownOpen = false"
          />
          <p v-if="loadingMachines" class="pt-3 text-sm text-slate-500">{{ t('common.loading') }}</p>
          <div v-else-if="machineDropdownOpen" class="absolute z-30 mt-1 max-h-72 w-full overflow-y-auto rounded-xl border border-slate-200 bg-white shadow-lg">
            <p v-if="!filteredMachines.length" class="p-4 text-center text-sm text-slate-500">{{ t('workOrders.noCreatableMachines') }}</p>
            <button v-for="m in filteredMachines" :key="m.id" type="button" class="option" :class="{ on: m.id === selectedMachineId }" :data-testid="`machine-option-${m.code}`" @click="selectMachineFromSearch(m)">
              <span class="min-w-0 truncate"><b>{{ m.code }}</b> — {{ m.name }} <small class="text-slate-500">({{ departmentLabel(m.department, locale.locale) }})</small></span>
              <StatusBadge :status="m.status" />
            </button>
          </div>
        </div>
      </section>

      <!-- 2. A fault for maintenance, or a stop of the work itself -->
      <section v-if="mayLogStop" class="panel p-4 sm:p-5">
        <h2 id="report-kind" class="step"><i>2</i>{{ tx('بتبلّغ عن إيه؟', 'What are you reporting?') }}</h2>
        <div class="grid grid-cols-2 gap-2 sm:gap-3" role="radiogroup" aria-labelledby="report-kind">
          <button v-for="k in reportKinds" :key="k.key" type="button" role="radio" class="pick-tile" :disabled="stopBusy || submitting" :class="{ on: reportKind === k.key }" :aria-checked="reportKind === k.key" :data-testid="`report-kind-${k.key}`" @click="chosen = k.key">
            <component :is="k.icon" :size="26" /><span class="text-base">{{ tx(k.ar, k.en) }}</span><small>{{ tx(k.arNote, k.enNote) }}</small>
          </button>
        </div>
      </section>

      <InternalStopForm v-if="reportKind === 'stop'" :machine-id="selectedMachineId" @saved="stopSaved" @busy="stopBusy = $event" />

      <form v-else-if="reportKind === 'fault'" class="grid gap-4" @submit.prevent="handleSubmit">
      <!-- What failed -->
      <section class="panel p-4 sm:p-5">
        <h2 class="step"><i>{{ step(2) }}</i>{{ tx('العطل إيه؟', 'What failed?') }}</h2>
        <div v-if="type === 'breakdown'" class="mb-4 grid grid-cols-2 gap-2" role="radiogroup" :aria-label="t('workOrders.breakdownTypeLabel')">
          <button v-for="bt in breakdownTypes" :key="bt.key" type="button" role="radio" class="pick-tile" :class="{ on: breakdownType === bt.key }" :aria-checked="breakdownType === bt.key" :data-testid="`breakdown-type-${bt.key}`" @click="breakdownType = bt.key">
            <component :is="bt.icon" :size="22" /><span>{{ t(`workOrders.breakdownTypes.${bt.key}`) }}</span>
          </button>
        </div>
        <div class="grid gap-3 sm:grid-cols-[1fr_14rem]">
          <label class="field order-2 sm:order-1">{{ type === 'breakdown' ? tx('وصف العطل في سطر (اختياري)', 'The problem in one line (optional)') : tx('وصف العطل في سطر', 'The problem in one line') }}
            <input v-model="title" maxlength="160" class="form-control" data-testid="create-wo-title" :placeholder="t('workOrders.titlePlaceholder')" />
          </label>
          <label class="field order-1 sm:order-2">{{ tx('أو اختار عطل شائع', 'Or pick a common fault') }}
            <select class="form-control" data-testid="create-wo-preset" @change="selectPreset">
              <option value="">{{ tx('اختار…', 'Choose…') }}</option>
              <option v-for="p in presets" :key="p" :value="p">{{ p }}</option>
            </select>
          </label>
        </div>
      </section>

      <!-- Everything optional -->
      <section class="panel p-4 sm:p-5">
        <h2 class="step"><i>{{ step(3) }}</i>{{ tx('صورة أو تسجيل صوت', 'Photo or voice note') }} <small class="font-semibold text-slate-500">({{ tx('اختياري', 'optional') }})</small></h2>
        <div class="flex flex-wrap items-center gap-2">
          <button type="button" class="btn-outline" :disabled="photos.length >= 6" @click="fileInputRef?.click()"><Camera :size="15" />{{ t('workOrders.evidencePhotos') }}<b v-if="photos.length">{{ photos.length }}/6</b></button>
          <input ref="fileInputRef" type="file" accept="image/*" multiple class="hidden" @change="onPhotoInput" />
          <button v-if="isRecording" type="button" class="btn-danger" @click="stopRecording"><Square :size="13" />{{ t('workOrders.stopRecording') }} <span class="font-mono">{{ formattedTimer }}</span></button>
          <template v-else-if="!voicePreviewUrl">
            <button v-if="voiceSupported" type="button" class="btn-outline" @click="startRecording"><Mic :size="15" />{{ t('workOrders.startRecording') }}</button>
            <button v-else type="button" class="btn-outline" @click="audioInputRef?.click()"><Upload :size="15" />{{ t('workOrders.uploadAudioFile') }}</button>
          </template>
          <input ref="audioInputRef" type="file" accept="audio/*" class="hidden" @change="onAudioFileSelected" />
        </div>
        <div v-if="photos.length" class="mt-3 flex flex-wrap gap-2">
          <div v-for="p in photos" :key="p.id" class="relative overflow-hidden rounded-lg border border-slate-200">
            <img :src="p.previewUrl" :alt="p.file.name" class="h-20 w-20 object-cover" />
            <button type="button" :aria-label="t('common.delete')" class="absolute end-1 top-1 rounded-full bg-slate-900/75 p-1 text-white hover:bg-red-600" @click="removePhoto(p.id)"><Trash2 :size="12" /></button>
          </div>
        </div>
        <div v-if="voicePreviewUrl" class="mt-3 flex items-center gap-2">
          <audio :src="voicePreviewUrl" controls class="h-10 min-w-0 flex-1" />
          <button type="button" class="btn-danger" :aria-label="t('workOrders.discardVoice')" @click="discardVoiceNote"><Trash2 :size="14" /></button>
        </div>
        <p v-if="voiceError" class="mt-2 text-xs text-red-700" role="alert">{{ voiceError }}</p>

        <details class="group mt-4 border-t border-slate-100 pt-3" :open="type !== 'breakdown'">
          <summary class="flex cursor-pointer list-none items-center gap-2 text-sm font-bold text-brand"><ChevronDown :size="16" class="transition-transform group-open:rotate-180" />{{ tx('تفاصيل أكتر', 'More details') }}</summary>
          <div class="mt-3 grid gap-3 sm:grid-cols-2">
            <label class="field">{{ t('workOrders.priority') }}
              <select v-model="priority" class="form-control" data-testid="create-wo-priority-select"><option v-for="pr in workOrderPriorities" :key="pr.value" :value="pr.value">{{ priorityInfo(pr.value, locale.locale).label }}</option></select>
            </label>
            <label class="field">{{ t('workOrders.type') }}
              <select v-model="type" class="form-control" data-testid="create-wo-type-select"><option v-for="tp in workOrderTypes" :key="tp.value" :value="tp.value">{{ typeLabel(tp.value, locale.locale) }}</option></select>
            </label>
            <label class="field sm:col-span-2">{{ t('workOrders.descriptionLabel') }}
              <textarea v-model="description" rows="3" maxlength="2000" class="form-control" :placeholder="t('workOrders.descriptionPlaceholder')" />
            </label>
          </div>
        </details>
      </section>

      <p v-if="submitError" class="flex items-start gap-2 rounded-lg bg-red-50 p-3 text-sm font-semibold text-red-700" role="alert"><AlertTriangle :size="16" class="mt-0.5 shrink-0" />{{ submitError }}</p>
      <button type="submit" data-testid="create-wo-submit" :disabled="submitting" class="btn-primary w-full justify-center !py-3.5 !text-base">
        <Send :size="17" />{{ submitting ? (submitStep || t('workOrders.creating')) : tx('إرسال البلاغ للصيانة', 'Send to maintenance') }}
      </button>
      </form>
    </div>
  </section>
</template>

<style scoped>
.step { display: flex; align-items: center; gap: .5rem; margin-bottom: .75rem; font-weight: 800; color: #082957; }
.step i { display: grid; height: 1.5rem; width: 1.5rem; place-items: center; border-radius: 9999px; background: #0C4595; font-size: .75rem; font-style: normal; color: #fff; }
.field { display: grid; min-width: 0; align-content: start; gap: .35rem; font-size: .8rem; font-weight: 700; color: #475569; }
.picked { display: flex; width: 100%; align-items: center; gap: .75rem; border: 1px solid #cbd5e1; border-radius: .8rem; padding: .65rem .9rem; font-size: .9rem; color: #082957; transition: border-color .15s ease; }
.picked:hover { border-color: #0C4595; }
.option { display: flex; width: 100%; align-items: center; justify-content: space-between; gap: .5rem; border-bottom: 1px solid #f1f5f9; padding: .65rem .85rem; text-align: start; font-size: .875rem; color: #334155; }
.option:hover, .option.on { background: #eef4fc; }
</style>
