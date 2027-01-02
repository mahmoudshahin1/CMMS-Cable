import { flushPromises, mount } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { beforeEach, describe, expect, it, vi } from 'vitest'

const rpc = vi.hoisted(() => vi.fn())
vi.mock('../../../api/supabase', () => ({ supabase: { rpc } }))
import type { Asked } from '../../../lib/flow/mine'
import { useLocaleStore } from '../../../stores/locale'
import FlowQuestion from '../FlowQuestion.vue'

const task: Asked = { id: 't1', kind: 'approval', title_ar: 'موافقة مدير المصنع', title_en: 'Approval of the plant manager', text_ar: '', text_en: '', status: 'waiting', answer: null, answers: ['yes', 'no'], note: null, note_required: false, by: null, at: null, asked_at: '2027-01-01T08:00:00Z', due_at: null, late: false, votes: [], mine: true }
beforeEach(() => { setActivePinia(createPinia()); useLocaleStore().locale = 'en'; rpc.mockReset().mockResolvedValue({ data: [], error: null }) })
const show = (patch: Partial<Asked> = {}) => mount(FlowQuestion, { props: { task: { ...task, ...patch } } })

describe('a question of a flow', () => {
  it('is answered with one press', async () => {
    const page = show()
    await page.get('[data-testid=answer-yes]').trigger('click')
    await flushPromises()
    expect(rpc).toHaveBeenCalledWith('rpc_flow_answer', { p_task_id: 't1', p_answer: 'yes', p_note: '' })
    expect(page.emitted('answered')).toHaveLength(1)
  })
  it('a refusal asks for its reason first', async () => {
    const page = show()
    await page.get('[data-testid=answer-no]').trigger('click')
    await page.get('[data-testid=answer-no]').trigger('click')
    expect(rpc).not.toHaveBeenCalled()
    await page.get('input').setValue('no parts')
    await page.get('[data-testid=answer-no]').trigger('click')
    await flushPromises()
    expect(rpc).toHaveBeenCalledWith('rpc_flow_answer', { p_task_id: 't1', p_answer: 'no', p_note: 'no parts' })
  })
  it('offers only what the drawing leads to, and nothing to somebody who is not asked', () => {
    expect(show({ answers: ['yes'] }).find('[data-testid=answer-no]').exists()).toBe(false)
    expect(show({ kind: 'task', answers: ['done'] }).find('[data-testid=answer-done]').exists()).toBe(true)
    expect(show({ mine: false }).find('button').exists()).toBe(false)
  })
  it('says who refused and why', () => expect(show({ status: 'answered', answer: 'no', by: 'Hany', at: '2027-01-01T09:00:00Z', note: 'no parts', mine: false }).text()).toMatch(/Refused · Hany.*no parts/))
})
