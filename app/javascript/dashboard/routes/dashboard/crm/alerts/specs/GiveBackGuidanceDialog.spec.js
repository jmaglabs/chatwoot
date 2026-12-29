import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import SupportCasesAPI from 'dashboard/api/supportCases';
import GiveBackGuidanceDialog from '../GiveBackGuidanceDialog.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { resolveHandoff: vi.fn() },
}));
vi.mock('dashboard/api/supportCases', () => ({
  default: { reply: vi.fn() },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'disableConfirmButton', 'isLoading', 'disableClose'],
    emits: ['confirm'],
    data: () => ({ shown: false }),
    methods: {
      open() {
        this.shown = true;
      },
      close() {
        this.shown = false;
      },
    },
    template:
      '<section v-if="shown" data-testid="dialog"><h2>{{ title }}</h2><slot name="description" /><slot /><slot name="footer" /><button data-testid="dialog-confirm" :disabled="disableConfirmButton" @click="$emit(\'confirm\')">ok</button></section>',
  },
}));

const mountDialog = async target => {
  const wrapper = mount(GiveBackGuidanceDialog);
  wrapper.vm.open(target);
  await flushPromises();
  return wrapper;
};

const write = async (wrapper, text) => {
  await wrapper.get('[data-testid="guidance-text"] textarea').setValue(text);
};

const confirm = async wrapper => {
  await wrapper.get('[data-testid="dialog-confirm"]').trigger('click');
  await flushPromises();
};

describe('Devolver para a IA com orientação', () => {
  beforeEach(() => vi.clearAllMocks());

  it('starts with what the AI could not answer, and the full summary on request', async () => {
    const wrapper = await mountDialog({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
      question: 'Quais são os benefícios da filiação?',
      summary: 'Associado novo.\nQuais são os benefícios da filiação?',
    });

    const block = wrapper.get('[data-testid="guidance-question"]');
    expect(block.text()).toContain('CRM_AI_AGENTS.PENDING_QUESTION.TITLE');
    expect(block.get('[data-testid="pending-question-text"]').text()).toBe(
      'Quais são os benefícios da filiação?'
    );
    const html = wrapper.html();
    expect(html.indexOf('guidance-question')).toBeLessThan(
      html.indexOf('guidance-text')
    );
    expect(wrapper.find('[data-testid="guidance-summary"]').exists()).toBe(
      false
    );

    const toggle = wrapper.get('[data-testid="guidance-summary-toggle"]');
    expect(toggle.text()).toBe('CRM_AI_AGENTS.PENDING_QUESTION.SHOW_SUMMARY');
    expect(toggle.attributes('aria-expanded')).toBe('false');
    await toggle.trigger('click');
    expect(wrapper.get('[data-testid="guidance-summary"]').text()).toBe(
      'Associado novo.\nQuais são os benefícios da filiação?'
    );
    expect(toggle.text()).toBe('CRM_AI_AGENTS.PENDING_QUESTION.HIDE_SUMMARY');
    expect(toggle.attributes('aria-expanded')).toBe('true');

    // Opening it again starts closed.
    wrapper.vm.open({
      kind: 'case',
      id: 7,
      conversationId: 50,
      summary: 'Pediu o prazo.',
    });
    await flushPromises();
    expect(wrapper.find('[data-testid="pending-question"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="guidance-summary"]').exists()).toBe(
      false
    );
    expect(
      wrapper.find('[data-testid="guidance-summary-toggle"]').exists()
    ).toBe(true);
  });

  it('shows no block without a question or a summary', async () => {
    const wrapper = await mountDialog({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
    });

    expect(wrapper.find('[data-testid="guidance-question"]').exists()).toBe(
      false
    );
  });

  it('needs at least 5 characters before giving back, with a short hint', async () => {
    const wrapper = await mountDialog({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
    });

    const submit = () =>
      wrapper.get('[data-testid="guidance-submit"]').attributes('disabled');
    expect(submit()).toBeDefined();
    const minHint = () => wrapper.find('[data-testid="guidance-min-hint"]');
    // Nothing written yet: no warning before the person starts.
    expect(minHint().exists()).toBe(false);
    await write(wrapper, '   ');
    expect(submit()).toBeDefined();
    await write(wrapper, '  ok  ');
    expect(submit()).toBeDefined();
    expect(minHint().text()).toBe('CRM_AI_AGENTS.GUIDANCE.MIN_HINT');
    expect(
      wrapper.get('[data-testid="dialog-confirm"]').attributes('disabled')
    ).toBeDefined();
    await write(wrapper, ' Certo ');
    expect(submit()).toBeUndefined();
    expect(minHint().exists()).toBe(false);
    await write(wrapper, 'Pode oferecer o plano anual.');
    expect(submit()).toBeUndefined();
    expect(
      wrapper.get('[data-testid="guidance-save-knowledge"] input').element
        .checked
    ).toBe(false);
  });

  it('gives the alert back to the AI with the guidance', async () => {
    CrmAiAgentsAPI.resolveHandoff.mockResolvedValue({
      data: { payload: { id: 11, ai_active: true, guidance: { note_id: 9 } } },
    });
    const wrapper = await mountDialog({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
    });

    expect(wrapper.get('[data-testid="guidance-hint"]').text()).toBe(
      'CRM_AI_AGENTS.GUIDANCE.HINT'
    );
    await write(wrapper, '  O plano anual custa R$ 120.  ');
    await confirm(wrapper);

    expect(CrmAiAgentsAPI.resolveHandoff).toHaveBeenCalledWith(11, {
      guidance: 'O plano anual custa R$ 120.',
      save_to_knowledge: false,
    });
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.GUIDANCE.DONE');
    expect(wrapper.emitted('done')[0]).toEqual([
      { kind: 'handoff', id: 11, conversationId: 42 },
    ]);
    expect(wrapper.find('[data-testid="dialog"]').exists()).toBe(false);
  });

  it('also sends it to the knowledge base when asked', async () => {
    CrmAiAgentsAPI.resolveHandoff.mockResolvedValue({
      data: {
        payload: {
          id: 11,
          ai_active: true,
          guidance: { knowledge: 'suggested' },
        },
      },
    });
    const wrapper = await mountDialog({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
    });

    await write(wrapper, 'Filiados têm 10% de desconto.');
    await wrapper
      .get('[data-testid="guidance-save-knowledge"] input')
      .setValue(true);
    await confirm(wrapper);

    expect(CrmAiAgentsAPI.resolveHandoff).toHaveBeenCalledWith(11, {
      guidance: 'Filiados têm 10% de desconto.',
      save_to_knowledge: true,
    });
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_AI_AGENTS.GUIDANCE.DONE CRM_AI_AGENTS.GUIDANCE.SUGGESTED'
    );
  });

  it('says the team keeps the conversation when the inbox has no AI', async () => {
    CrmAiAgentsAPI.resolveHandoff.mockResolvedValue({
      data: { payload: { id: 11, ai_active: false } },
    });
    const wrapper = await mountDialog({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
    });

    await write(wrapper, 'Pode oferecer o plano anual.');
    await confirm(wrapper);

    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_AI_AGENTS.GUIDANCE.DONE_NO_AI'
    );
  });

  it('answers a case with the guidance, once per click', async () => {
    SupportCasesAPI.reply.mockResolvedValue({
      data: { id: 7, guidance: { knowledge: 'suggested' } },
    });
    const wrapper = await mountDialog({
      kind: 'case',
      id: 7,
      conversationId: 50,
    });

    expect(wrapper.get('[data-testid="guidance-hint"]').text()).toBe(
      'CRM_AI_AGENTS.GUIDANCE.HINT_CASE'
    );
    await write(wrapper, 'A troca foi aprovada, envio em 2 dias úteis.');
    await wrapper
      .get('[data-testid="guidance-save-knowledge"] input')
      .setValue(true);
    await confirm(wrapper);

    const [id, params] = SupportCasesAPI.reply.mock.calls[0];
    expect(id).toBe(7);
    expect(params).toMatchObject({
      outcome: 'done',
      content: 'A troca foi aprovada, envio em 2 dias úteis.',
      guidance: true,
      save_to_knowledge: true,
    });
    expect(params.request_token).toBeTruthy();
    expect(CrmAiAgentsAPI.resolveHandoff).not.toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_AI_AGENTS.GUIDANCE.DONE_CASE CRM_AI_AGENTS.GUIDANCE.SUGGESTED'
    );
  });

  it('keeps the dialog open and shows the reason when it fails', async () => {
    CrmAiAgentsAPI.resolveHandoff.mockRejectedValue({
      response: { data: { message: 'Esta conversa já voltou para a IA.' } },
    });
    const wrapper = await mountDialog({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
    });

    await write(wrapper, 'Pode oferecer o plano anual.');
    await confirm(wrapper);

    expect(mocks.alert).toHaveBeenCalledWith(
      'Esta conversa já voltou para a IA.'
    );
    expect(wrapper.emitted('failed')).toHaveLength(1);
    expect(wrapper.find('[data-testid="dialog"]').exists()).toBe(true);
  });

  it('starts empty when opened again', async () => {
    const wrapper = await mountDialog({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
    });
    await write(wrapper, 'Texto antigo');
    await wrapper
      .get('[data-testid="guidance-save-knowledge"] input')
      .setValue(true);

    wrapper.vm.open({ kind: 'handoff', id: 12, conversationId: 43 });
    await flushPromises();

    expect(
      wrapper.get('[data-testid="guidance-text"] textarea').element.value
    ).toBe('');
    expect(
      wrapper.get('[data-testid="guidance-save-knowledge"] input').element
        .checked
    ).toBe(false);
  });
});
