<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import {
  AlertTriangle,
  ArrowLeft,
  ArrowRight,
  Camera,
  CheckCircle2,
  Mic,
  Search,
  Send,
  Square,
  Trash2,
  Upload,
} from 'lucide-vue-next'
import { supabase } from '../api/supabase'
import StatusBadge from '../components/StatusBadge.vue'
import { useAuthStore } from '../stores/auth'
import { useDeptScopeStore } from '../stores/deptScope'
import { useFactoryStore } from '../stores/factory'
import { useLocaleStore } from '../stores/locale'
import { safeRandomUUID } from '../lib/uuid'
import {
  BREAKDOWN_TYPES,
  type BreakdownType,
  createWorkOrder,
  departmentLabel,
  priorityInfo,
  QUICK_FAULT_PRESETS,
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
  sub_category: string | null
}

type PendingPhoto = {
  id: string
  file: File
  previewUrl: string
}

const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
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
const pendingPresetConfirm = ref<string | null>(null)

const photos = ref<PendingPhoto[]>([])
const draggingPhotos = ref(false)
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

const canCreate = computed(() =>
  ['OPERATOR', 'PRODUCTION_SUPERVISOR', 'PRODUCTION_ENGINEER', 'SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER', 'PLANT_MANAGER', 'ADMIN'].includes(
    auth.role.toUpperCase(),
  ),
)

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

const presets = computed(() =>
  QUICK_FAULT_PRESETS.map((p) => ({
    key: p.key,
    label: locale.locale === 'ar' ? p.ar : p.en,
  })),
)

const formattedTimer = computed(() => {
  const mins = Math.floor(recordingSeconds.value / 60).toString().padStart(2, '0')
  const secs = (recordingSeconds.value % 60).toString().padStart(2, '0')
  return `${mins}:${secs}`
})

function selectMachineFromSearch(m: MachineRow) {
  selectedMachineId.value = m.id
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
      .select('id, code, name, department, status, sub_category')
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
    if (!selectedMachineId.value && creatableMachines.value.length) {
      selectedMachineId.value = creatableMachines.value[0]!.id
    }
  } catch (cause) {
    loadError.value = cause instanceof Error ? cause.message : t('workOrders.loadListError')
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

function selectPreset(label: string) {
  const current = title.value.trim()
  if (!current || current === label) {
    title.value = label
    pendingPresetConfirm.value = null
    return
  }
  pendingPresetConfirm.value = label
}

function confirmReplaceTitle() {
  if (pendingPresetConfirm.value) {
    title.value = pendingPresetConfirm.value
    pendingPresetConfirm.value = null
  }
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

function onDropPhotos(e: DragEvent) {
  draggingPhotos.value = false
  addPhotoFiles(e.dataTransfer?.files ?? null)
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
  if (!title.value.trim()) {
    submitError.value = t('workOrders.titleRequired')
    return
  }
  if (type.value === 'breakdown' && !breakdownType.value) {
    submitError.value = t('workOrders.breakdownTypeRequired')
    return
  }

  submitting.value = true
  try {
    submitStep.value = t('workOrders.creating')
    const woId = await createWorkOrder({
      title: title.value,
      description: description.value,
      machineId: selectedMachineId.value,
      type: type.value,
      priority: priority.value,
      failureCategories: [],
      breakdownType: type.value === 'breakdown' ? (breakdownType.value as BreakdownType) : null,
    })

    if (photos.value.length || voiceBlob.value) {
      submitStep.value = t('workOrders.uploadingEvidence')
      const uploads: Promise<unknown>[] = photos.value.map((p) => uploadWorkOrderPhoto(woId, p.file))
      if (voiceBlob.value) {
        uploads.push(uploadWorkOrderVoiceNote(woId, voiceBlob.value, voiceExt.value))
      }
      await Promise.all(uploads)
    }

    await router.push(`/work-orders/${woId}`)
  } catch (cause) {
    submitError.value = cause instanceof Error ? cause.message : String(cause)
  } finally {
    submitting.value = false
    submitStep.value = ''
  }
}
</script>

<template>
  <section :dir="locale.direction">
    <div class="mb-5 flex flex-wrap items-center justify-between gap-3">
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
        <h1 class="mt-2 text-2xl font-extrabold text-brand-navy">{{ t('workOrders.createPageTitle') }}</h1>
        <p class="text-sm text-slate-500">{{ t('workOrders.createPageSubtitle') }}</p>
      </div>
    </div>

    <p v-if="!canCreate" class="rounded-xl border border-amber-200 bg-amber-50 p-5 text-sm font-semibold text-amber-900">
      {{ t('workOrders.otherDeptReadOnly') }}
    </p>

    <p v-else-if="loadError" class="rounded-xl border border-red-200 bg-red-50 p-5 text-sm font-semibold text-red-800" role="alert">
      {{ loadError }}
    </p>

    <form v-else class="grid gap-6 lg:grid-cols-12" @submit.prevent="handleSubmit">
      <!-- Main column -->
      <div class="grid gap-6 lg:col-span-7">
        <!-- 1. Machine selector -->
        <section ref="machinePickerRef" class="panel p-5">
          <div class="mb-3 flex flex-wrap items-center justify-between gap-2">
            <h2 class="flex items-center gap-2 text-base font-extrabold text-brand-navy">
              <span class="flex h-6 w-6 items-center justify-center rounded-full bg-brand text-xs font-bold text-white">1</span>
              {{ t('workOrders.machine') }}
            </h2>
            <span class="text-xs text-slate-500">
              <template v-if="machineSearch.trim()">
                {{ filteredMachines.length }} / {{ creatableMachines.length }}
              </template>
              <template v-else>
                {{ creatableMachines.length }}
              </template>
              {{ t('analytics.machines') }}
            </span>
          </div>

          <div class="relative mb-3">
            <label class="relative block">
              <Search :size="15" class="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-slate-400" />
              <input
                v-model="machineSearch"
                type="search"
                class="form-control !min-h-10 !ps-9 !text-sm"
                :placeholder="t('workOrders.searchMachinePlaceholder')"
                @focus="machineDropdownOpen = true"
                @input="machineDropdownOpen = true"
                @keydown.escape="machineDropdownOpen = false"
              />
            </label>

            <div
              v-if="machineDropdownOpen && !loadingMachines"
              class="absolute z-30 mt-1 max-h-64 w-full overflow-y-auto rounded-xl border border-slate-200 bg-white shadow-lg"
            >
              <p v-if="!filteredMachines.length" class="p-3 text-center text-sm text-slate-500">
                {{ t('workOrders.noCreatableMachines') }}
              </p>
              <button
                v-for="m in filteredMachines"
                :key="m.id"
                type="button"
                class="flex w-full items-center justify-between gap-2 border-b border-slate-100 px-3 py-2.5 text-start text-sm transition last:border-b-0 hover:bg-brand-50"
                :class="m.id === selectedMachineId ? 'bg-brand-50/70 font-bold text-brand-navy' : 'text-slate-700'"
                @click="selectMachineFromSearch(m)"
              >
                <span class="min-w-0 truncate">
                  <span class="font-bold">{{ m.code }}</span> — {{ m.name }}
                  <span class="text-xs text-slate-500">
                    ({{ departmentLabel(m.department, locale.locale) }}{{ auth.isCoverDept(m.department) ? ` · ${t('workOrders.coverBadge')}` : '' }})
                  </span>
                </span>
                <StatusBadge :status="m.status" />
              </button>
            </div>
          </div>

          <p v-if="loadingMachines" class="py-4 text-sm text-slate-500">{{ t('common.loading') }}</p>
          <p v-else-if="!filteredMachines.length" class="rounded-lg border border-dashed p-4 text-center text-sm text-slate-500">
            {{ t('workOrders.noCreatableMachines') }}
          </p>
          <div v-else class="grid gap-2">
            <select
              v-model="selectedMachineId"
              required
              data-testid="create-wo-machine-select"
              class="form-control"
            >
              <option v-for="m in filteredMachines" :key="m.id" :value="m.id">
                {{ m.code }} — {{ m.name }} ({{ departmentLabel(m.department, locale.locale) }}{{ auth.isCoverDept(m.department) ? ` · ${t('workOrders.coverBadge')}` : '' }})
              </option>
            </select>
            <div v-if="selectedMachine" class="flex items-center justify-between rounded-lg bg-slate-50 px-3 py-2 text-xs">
              <span class="font-semibold text-slate-700">{{ selectedMachine.code }} · {{ departmentLabel(selectedMachine.department, locale.locale) }}</span>
              <StatusBadge :status="selectedMachine.status" />
            </div>
          </div>
        </section>

        <!-- 2. Type, priority & breakdown type (all dropdowns) -->
        <section class="panel p-5">
          <h2 class="mb-4 flex items-center gap-2 text-base font-extrabold text-brand-navy">
            <span class="flex h-6 w-6 items-center justify-center rounded-full bg-brand text-xs font-bold text-white">2</span>
            {{ t('workOrders.typeAndPriority') }}
          </h2>

          <div class="grid gap-4 sm:grid-cols-2">
            <label class="grid gap-1.5 text-xs font-bold text-slate-600">
              <span>{{ t('workOrders.type') }} <span class="text-red-600">*</span></span>
              <select v-model="type" required data-testid="create-wo-type-select" class="form-control">
                <option v-for="tp in workOrderTypes" :key="tp.value" :value="tp.value">
                  {{ typeLabel(tp.value, locale.locale) }}
                </option>
              </select>
            </label>

            <label class="grid gap-1.5 text-xs font-bold text-slate-600">
              <span>{{ t('workOrders.priority') }} <span class="text-red-600">*</span></span>
              <select v-model="priority" required data-testid="create-wo-priority-select" class="form-control">
                <option v-for="pr in workOrderPriorities" :key="pr.value" :value="pr.value">
                  {{ priorityInfo(pr.value, locale.locale).label }}
                </option>
              </select>
            </label>
          </div>

          <label v-if="type === 'breakdown'" class="mt-4 grid gap-1.5 border-t border-slate-100 pt-4 text-xs font-bold text-slate-700">
            <span>{{ t('workOrders.breakdownTypeLabel') }} <span class="text-red-600">*</span></span>
            <select v-model="breakdownType" required data-testid="create-wo-breakdown-type-select" class="form-control">
              <option value="" disabled>{{ t('workOrders.breakdownTypePlaceholder') }}</option>
              <option v-for="bt in BREAKDOWN_TYPES" :key="bt" :value="bt">
                {{ t(`workOrders.breakdownTypes.${bt}`) }}
              </option>
            </select>
          </label>
        </section>

        <!-- 3. Presets & description -->
        <section class="panel p-5">
          <h2 class="mb-4 flex items-center gap-2 text-base font-extrabold text-brand-navy">
            <span class="flex h-6 w-6 items-center justify-center rounded-full bg-brand text-xs font-bold text-white">3</span>
            {{ t('workOrders.issueDetails') }}
          </h2>

          <div class="mb-4">
            <p class="mb-2 text-xs font-bold text-slate-600">{{ t('workOrders.quickPresets') }}</p>
            <div class="flex flex-wrap gap-1.5">
              <button
                v-for="preset in presets"
                :key="preset.key"
                type="button"
                class="rounded-lg border px-2.5 py-1.5 text-xs font-semibold transition"
                :class="title.trim() === preset.label ? 'border-accent bg-accent-50 text-accent-dark' : 'border-slate-200 bg-slate-50 text-slate-700 hover:border-brand/40 hover:bg-brand-50/40'"
                @click="selectPreset(preset.label)"
              >
                {{ preset.label }}
              </button>
            </div>

            <div
              v-if="pendingPresetConfirm"
              class="mt-2.5 flex flex-wrap items-center justify-between gap-2 rounded-lg border border-amber-200 bg-amber-50 px-3 py-2 text-xs text-amber-900"
            >
              <span>{{ t('workOrders.replaceTitleConfirm').replace('{title}', pendingPresetConfirm) }}</span>
              <div class="flex gap-2">
                <button type="button" class="rounded bg-white px-2.5 py-1 font-bold text-slate-700 ring-1 ring-slate-300" @click="pendingPresetConfirm = null">
                  {{ t('workOrders.cancel') }}
                </button>
                <button type="button" class="rounded bg-brand px-2.5 py-1 font-bold text-white" @click="confirmReplaceTitle">
                  {{ t('workOrders.replaceBtn') }}
                </button>
              </div>
            </div>
          </div>

          <div class="grid gap-3">
            <label class="grid gap-1 text-sm font-semibold text-slate-700">
              <span>{{ t('workOrders.heading') }} <span class="text-red-600">*</span></span>
              <input
                v-model="title"
                required
                maxlength="160"
                class="form-control"
                :placeholder="t('workOrders.titlePlaceholder')"
              />
            </label>
            <label class="grid gap-1 text-sm font-semibold text-slate-700">
              {{ t('workOrders.descriptionLabel') }}
              <textarea
                v-model="description"
                rows="4"
                maxlength="2000"
                class="form-control"
                :placeholder="t('workOrders.descriptionPlaceholder')"
              />
            </label>
          </div>
        </section>
      </div>

      <!-- Evidence + summary column -->
      <div class="grid content-start gap-6 lg:col-span-5">
        <!-- 4. Photos -->
        <section class="panel p-5">
          <div class="mb-3 flex items-center justify-between">
            <h2 class="flex items-center gap-2 text-base font-extrabold text-brand-navy">
              <Camera :size="18" class="text-brand" />
              {{ t('workOrders.evidencePhotos') }}
            </h2>
            <span class="text-xs text-slate-400">{{ photos.length }}/6</span>
          </div>

          <div
            class="flex cursor-pointer flex-col items-center justify-center rounded-xl border-2 border-dashed p-5 text-center transition"
            :class="draggingPhotos ? 'border-brand bg-brand-50' : 'border-slate-300 bg-slate-50/70 hover:border-brand/60 hover:bg-slate-50'"
            @dragover.prevent="draggingPhotos = true"
            @dragleave.prevent="draggingPhotos = false"
            @drop.prevent="onDropPhotos"
            @click="fileInputRef?.click()"
          >
            <Upload :size="22" class="mb-2 text-brand" />
            <p class="text-xs font-bold text-slate-700">{{ t('workOrders.dropPhotosHint') }}</p>
            <p class="mt-1 text-[11px] text-slate-500">{{ t('workOrders.photoLimitHint') }}</p>
            <input
              ref="fileInputRef"
              type="file"
              accept="image/*"
              multiple
              class="hidden"
              @change="onPhotoInput"
            />
          </div>

          <div v-if="photos.length" class="mt-3 grid grid-cols-3 gap-2">
            <div v-for="p in photos" :key="p.id" class="group relative overflow-hidden rounded-lg border border-slate-200 bg-slate-100">
              <img :src="p.previewUrl" :alt="p.file.name" class="h-24 w-full object-cover" />
              <button
                type="button"
                :aria-label="t('common.delete')"
                class="absolute end-1 top-1 rounded-full bg-slate-900/75 p-1 text-white opacity-90 transition hover:bg-red-600"
                @click="removePhoto(p.id)"
              >
                <Trash2 :size="12" />
              </button>
            </div>
          </div>
        </section>

        <!-- 5. Voice note -->
        <section class="panel p-5">
          <h2 class="mb-3 flex items-center gap-2 text-base font-extrabold text-brand-navy">
            <Mic :size="18" class="text-brand" />
            {{ t('workOrders.voiceNote') }}
          </h2>

          <div class="rounded-xl border border-slate-200 bg-slate-50 p-4">
            <div v-if="isRecording" class="flex items-center justify-between gap-3">
              <div class="flex items-center gap-2">
                <span class="h-3 w-3 animate-pulse rounded-full bg-red-600"></span>
                <span class="font-mono text-sm font-extrabold text-red-700">{{ formattedTimer }}</span>
                <span class="text-xs text-slate-600">{{ t('workOrders.recordingNow') }}</span>
              </div>
              <button
                type="button"
                class="inline-flex items-center gap-1.5 rounded-lg bg-red-600 px-3 py-1.5 text-xs font-bold text-white hover:bg-red-700"
                @click="stopRecording"
              >
                <Square :size="12" />
                {{ t('workOrders.stopRecording') }}
              </button>
            </div>

            <div v-else-if="voicePreviewUrl" class="space-y-3">
              <audio :src="voicePreviewUrl" controls class="w-full" />
              <div class="flex justify-end">
                <button
                  type="button"
                  class="inline-flex items-center gap-1 rounded-lg border border-red-200 bg-white px-2.5 py-1 text-xs font-bold text-red-700 hover:bg-red-50"
                  @click="discardVoiceNote"
                >
                  <Trash2 :size="12" />
                  {{ t('workOrders.discardVoice') }}
                </button>
              </div>
            </div>

            <div v-else class="flex flex-wrap items-center gap-2">
              <button
                v-if="voiceSupported"
                type="button"
                class="inline-flex items-center gap-1.5 rounded-lg bg-brand px-3 py-2 text-xs font-bold text-white hover:bg-brand-dark"
                @click="startRecording"
              >
                <Mic :size="14" />
                {{ t('workOrders.startRecording') }}
              </button>
              <button
                type="button"
                class="inline-flex items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-3 py-2 text-xs font-bold text-slate-700 hover:bg-slate-100"
                @click="audioInputRef?.click()"
              >
                <Upload :size="14" />
                {{ t('workOrders.uploadAudioFile') }}
              </button>
              <input
                ref="audioInputRef"
                type="file"
                accept="audio/*"
                class="hidden"
                @change="onAudioFileSelected"
              />
            </div>

            <p v-if="voiceError" class="mt-2 text-xs text-red-700" role="alert">{{ voiceError }}</p>
          </div>
        </section>

        <!-- Summary & Submit -->
        <section class="panel border-brand/20 bg-brand-50/40 p-5">
          <h2 class="mb-3 flex items-center gap-2 text-base font-extrabold text-brand-navy">
            <CheckCircle2 :size="18" class="text-brand" />
            {{ t('workOrders.summaryCard') }}
          </h2>
          <dl class="space-y-2 text-xs">
            <div class="flex justify-between gap-2">
              <dt class="text-slate-500">{{ t('workOrders.machine') }}</dt>
              <dd class="font-bold text-slate-800">
                {{ selectedMachine ? `${selectedMachine.code} — ${selectedMachine.name}` : '—' }}
              </dd>
            </div>
            <div class="flex justify-between gap-2">
              <dt class="text-slate-500">{{ t('workOrders.type') }}</dt>
              <dd class="font-bold text-slate-800">{{ typeLabel(type, locale.locale) }}</dd>
            </div>
            <div class="flex justify-between gap-2">
              <dt class="text-slate-500">{{ t('workOrders.priority') }}</dt>
              <dd class="font-bold text-slate-800">{{ priorityInfo(priority, locale.locale).label }}</dd>
            </div>
            <div class="flex justify-between gap-2">
              <dt class="text-slate-500">{{ t('workOrders.evidencePhotos') }}</dt>
              <dd class="font-bold text-slate-800">{{ photos.length }}</dd>
            </div>
          </dl>

          <p v-if="submitError" class="mt-3 flex items-start gap-2 rounded-lg bg-red-50 p-3 text-xs font-semibold text-red-700" role="alert">
            <AlertTriangle :size="15" class="mt-0.5 shrink-0" />
            <span>{{ submitError }}</span>
          </p>

          <div class="mt-4 flex flex-wrap gap-2">
            <RouterLink to="/work-orders" class="flex-1 rounded-xl border border-slate-300 bg-white px-4 py-2.5 text-center text-sm font-bold text-slate-700 hover:bg-slate-50">
              {{ t('workOrders.cancel') }}
            </RouterLink>
            <button
              type="submit"
              data-testid="create-wo-submit"
              :disabled="submitting || !selectedMachineId"
              class="inline-flex flex-1 items-center justify-center gap-2 rounded-xl bg-brand px-4 py-2.5 text-sm font-extrabold text-white shadow-sm hover:bg-brand-dark disabled:opacity-50"
            >
              <Send :size="15" />
              {{ submitting ? (submitStep || t('workOrders.creating')) : t('workOrders.submitCreate') }}
            </button>
          </div>
        </section>
      </div>
    </form>
  </section>
</template>
