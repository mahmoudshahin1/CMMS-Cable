<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { Plus, Trash2 } from 'lucide-vue-next'
import { supabase } from '../../api/supabase'
import { useSave } from '../../lib/adminUi'
import type { CommonFault } from '../../stores/config'
import Notices from './Notices.vue'
import Toggle from './Toggle.vue'

// The ready-made lists people choose from: common faults, reasons for internal stops, failure codes.
type Code = { code: string; name_ar: string; name_en: string; category: string; is_active: boolean }
const { busy, error, notice, run, tx } = useSave()
const faults = ref<CommonFault[]>([])
const reasons = ref<string[]>([])
const codes = ref<Code[]>([])
const newCode = ref<Code>({ code: '', name_ar: '', name_en: '', category: 'mechanical', is_active: true })
const KINDS = [['mechanical', 'ميكانيكا', 'Mechanical'], ['electrical', 'كهرباء', 'Electrical']] as const
const CATEGORIES = [...KINDS, ['hydraulic', 'هيدروليك', 'Hydraulic'], ['pneumatic', 'هواء', 'Pneumatic'], ['process', 'تشغيل', 'Process'], ['other', 'تاني', 'Other']] as const

async function load() {
  const [s, c] = await Promise.all([supabase!.from('app_settings').select('key, value').in('key', ['common_faults', 'internal_stop_reasons']), supabase!.from('failure_codes').select('*').order('category').order('code')])
  if (s.error) throw s.error
  if (c.error) throw c.error
  for (const row of s.data ?? []) { if (row.key === 'common_faults') faults.value = JSON.parse(row.value); else reasons.value = JSON.parse(row.value) }
  codes.value = (c.data ?? []) as Code[]
}
onMounted(() => run(load))
const saveSetting = (key: string, value: unknown) => supabase!.from('app_settings').upsert({ key, value: JSON.stringify(value) })
const saveFaults = () => run(() => saveSetting('common_faults', faults.value.map((f) => ({ ...f, ar: f.ar.trim(), en: f.en.trim() })).filter((f) => f.ar)), tx('اتحفظ', 'Saved'))
const saveReasons = () => run(() => saveSetting('internal_stop_reasons', reasons.value.map((r) => r.trim()).filter(Boolean)), tx('اتحفظ', 'Saved'))
const saveCode = (c: Code) => run(() => supabase!.from('failure_codes').update({ name_ar: c.name_ar.trim(), name_en: c.name_en.trim(), category: c.category, is_active: c.is_active }).eq('code', c.code), `${c.code}: ${tx('اتحفظ', 'saved')}`)
async function addCode() {
  if (await run(() => supabase!.from('failure_codes').insert({ ...newCode.value, code: newCode.value.code.trim().toUpperCase() }), tx('اتضاف', 'Added'))) { newCode.value = { ...newCode.value, code: '', name_ar: '', name_en: '' }; await run(load) }
}
async function removeCode(c: Code) {
  if (window.confirm(tx(`تمسح الكود ${c.code}؟`, `Delete ${c.code}?`)) && await run(() => supabase!.from('failure_codes').delete().eq('code', c.code), tx('اتمسح', 'Deleted'))) await run(load)
}
</script>

<template>
  <div class="space-y-5">
    <Notices :error="error" :notice="notice" />
    <div class="grid items-start gap-5 xl:grid-cols-2">
      <section class="surface-card p-5">
        <h2 class="font-extrabold text-brand-navy">{{ tx('الأعطال الشائعة', 'Common faults') }}</h2>
        <p class="mt-1 text-xs text-slate-500">{{ tx('بتظهر وقت تسجيل البلاغ على الويب والموبايل، بالترتيب ده.', 'Shown when reporting a breakdown, in this order.') }}</p>
        <ul class="mt-3 space-y-2">
          <li v-for="(f, i) in faults" :key="i" class="flex items-center gap-2">
            <select v-model="f.kind" class="form-control !min-h-10 !w-28 shrink-0 !py-1.5 !text-xs" :aria-label="tx('النوع', 'Type')"><option v-for="[v, ar, en] in KINDS" :key="v" :value="v">{{ tx(ar, en) }}</option></select>
            <input v-model="f.ar" class="form-control !min-h-10 !py-1.5 !text-sm" maxlength="120" :aria-label="tx('العطل بالعربي', 'Fault in Arabic')" />
            <input v-model="f.en" class="form-control hidden !min-h-10 !py-1.5 !text-sm sm:block" dir="ltr" maxlength="120" :aria-label="tx('العطل بالإنجليزي', 'Fault in English')" />
            <button type="button" class="grid h-9 w-9 shrink-0 place-items-center rounded-lg text-red-600 hover:bg-red-50" :aria-label="tx('شيل', 'Remove')" @click="faults.splice(i, 1)"><Trash2 :size="16" /></button>
          </li>
        </ul>
        <div class="mt-4 flex gap-2"><button type="button" class="btn-outline" @click="faults.push({ kind: 'mechanical', ar: '', en: '' })"><Plus :size="15" />{{ tx('عطل جديد', 'Add') }}</button><button type="button" class="btn-blue" :disabled="busy" @click="saveFaults">{{ tx('حفظ', 'Save') }}</button></div>
      </section>
      <section class="surface-card p-5">
        <h2 class="font-extrabold text-brand-navy">{{ tx('أسباب التوقف الداخلي', 'Internal stop reasons') }}</h2>
        <ul class="mt-3 space-y-2">
          <li v-for="(_, i) in reasons" :key="i" class="flex items-center gap-2"><input v-model="reasons[i]" class="form-control !min-h-10 !py-1.5 !text-sm" maxlength="120" :aria-label="tx('السبب', 'Reason')" /><button type="button" class="grid h-9 w-9 shrink-0 place-items-center rounded-lg text-red-600 hover:bg-red-50" :aria-label="tx('شيل', 'Remove')" @click="reasons.splice(i, 1)"><Trash2 :size="16" /></button></li>
        </ul>
        <div class="mt-4 flex gap-2"><button type="button" class="btn-outline" @click="reasons.push('')"><Plus :size="15" />{{ tx('سبب جديد', 'Add') }}</button><button type="button" class="btn-blue" :disabled="busy" @click="saveReasons">{{ tx('حفظ', 'Save') }}</button></div>
      </section>
    </div>
    <section class="surface-card p-5">
      <h2 class="font-extrabold text-brand-navy">{{ tx('أكواد الأعطال', 'Failure codes') }}</h2>
      <p class="mt-1 text-xs text-slate-500">{{ tx('الفني بيختار منها وقت ما يخلص. الكود المستخدم في بلاغ مينفعش يتمسح، اقفله بس.', 'The technician chooses one when finishing. A code used on an order can only be switched off.') }}</p>
      <form class="mt-3 grid gap-2 md:grid-cols-[9rem_1fr_1fr_9rem_auto]" @submit.prevent="addCode">
        <input v-model="newCode.code" required maxlength="30" class="form-control !min-h-10 !py-1.5 font-mono !text-sm uppercase" dir="ltr" placeholder="MECH-GEAR" :aria-label="tx('الكود', 'Code')" />
        <input v-model="newCode.name_ar" required maxlength="120" class="form-control !min-h-10 !py-1.5 !text-sm" :placeholder="tx('الاسم بالعربي', 'Arabic name')" /><input v-model="newCode.name_en" required maxlength="120" class="form-control !min-h-10 !py-1.5 !text-sm" dir="ltr" placeholder="English name" />
        <select v-model="newCode.category" class="form-control !min-h-10 !py-1.5 !text-sm" :aria-label="tx('النوع', 'Type')"><option v-for="[v, ar, en] in CATEGORIES" :key="v" :value="v">{{ tx(ar, en) }}</option></select>
        <button class="btn-blue justify-center" :disabled="busy"><Plus :size="15" />{{ tx('إضافة', 'Add') }}</button>
      </form>
      <ul class="mt-4 divide-y divide-slate-100">
        <li v-for="c in codes" :key="c.code" class="grid items-center gap-2 py-2 md:grid-cols-[9rem_1fr_1fr_9rem_7rem_auto]">
          <b class="font-mono text-xs text-brand-navy" dir="ltr">{{ c.code }}</b>
          <input v-model="c.name_ar" class="form-control !min-h-9 !py-1 !text-sm" maxlength="120" :aria-label="`${c.code} ar`" @change="saveCode(c)" /><input v-model="c.name_en" class="form-control !min-h-9 !py-1 !text-sm" dir="ltr" maxlength="120" :aria-label="`${c.code} en`" @change="saveCode(c)" />
          <select v-model="c.category" class="form-control !min-h-9 !py-1 !text-xs" :aria-label="`${c.code} ${tx('النوع', 'type')}`" @change="saveCode(c)"><option v-for="[v, ar, en] in CATEGORIES" :key="v" :value="v">{{ tx(ar, en) }}</option></select>
          <Toggle v-model="c.is_active" :label="c.is_active ? tx('شغال', 'On') : tx('مقفول', 'Off')" class="!py-0" @update:model-value="saveCode(c)" />
          <button type="button" class="grid h-9 w-9 place-items-center rounded-lg text-red-600 hover:bg-red-50" :aria-label="`${tx('امسح', 'Delete')} ${c.code}`" @click="removeCode(c)"><Trash2 :size="16" /></button>
        </li>
      </ul>
    </section>
  </div>
</template>
