import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import CrmSetupAPI from 'dashboard/api/crmSetup';
import SetupAssistant from '../SetupAssistant.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  resolve: vi.fn(location => ({
    href: `/app/${location.name}/${location.params.agentId}`,
  })),
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: mocks.resolve }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: ref(1) }),
}));
vi.mock('dashboard/api/crmSetup', () => ({
  default: { assistant: vi.fn(), proposal: vi.fn(), apply: vi.fn() },
}));

const PROVIDERS = [
  { id: 'gemini', model: 'gemini-3.5-flash-lite' },
  { id: 'anthropic', model: 'claude-haiku-4-5' },
];

const PROPOSAL = {
  facts: ['Atende de segunda a sexta, das 9h às 18h.'],
  articles: [{ title: 'Entrega', content: 'Entregamos em toda a cidade.' }],
  agent: {
    name: 'Atendimento',
    instructions: 'Responda com educação.',
    handoff_message: 'Vou chamar uma pessoa do time.',
  },
};

const mountAssistant = (providers = PROVIDERS) =>
  mount(SetupAssistant, { props: { providers } });

const find = (wrapper, testId) => wrapper.find(`[data-testid="${testId}"]`);

const answer = async (wrapper, text) => {
  await find(wrapper, 'setup-assistant-input').find('textarea').setValue(text);
  await find(wrapper, 'setup-assistant-send').trigger('submit');
  await flushPromises();
};

const failure = data =>
  Object.assign(new Error('failed'), { response: { data } });

describe('Assistente da configuração inicial', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    window.open = vi.fn();
    CrmSetupAPI.assistant.mockResolvedValue({
      data: { reply: 'Qual o horário de atendimento?', ready: false },
    });
    CrmSetupAPI.proposal.mockResolvedValue({ data: PROPOSAL });
    CrmSetupAPI.apply.mockResolvedValue({
      data: { agent_id: 7, facts_count: 1, articles_count: 1 },
    });
  });

  it('asks the first question without calling the AI', () => {
    const wrapper = mountAssistant();

    expect(find(wrapper, 'setup-assistant-assistant').text()).toBe(
      'CRM_SETUP.ASSISTANT.FIRST_QUESTION'
    );
    expect(CrmSetupAPI.assistant).not.toHaveBeenCalled();
    expect(
      find(wrapper, 'setup-assistant-propose').attributes('disabled')
    ).toBeDefined();
  });

  it('sends the conversation with the chosen provider and shows the reply', async () => {
    const wrapper = mountAssistant();
    await find(wrapper, 'setup-assistant-provider').setValue('anthropic');

    await answer(wrapper, 'Uma padaria de bairro.');

    expect(CrmSetupAPI.assistant).toHaveBeenCalledWith(
      [
        { role: 'assistant', content: 'CRM_SETUP.ASSISTANT.FIRST_QUESTION' },
        { role: 'user', content: 'Uma padaria de bairro.' },
      ],
      'anthropic'
    );
    const replies = wrapper.findAll(
      '[data-testid="setup-assistant-assistant"]'
    );
    expect(replies.at(-1).text()).toBe('Qual o horário de atendimento?');
    expect(
      find(wrapper, 'setup-assistant-propose').attributes('disabled')
    ).toBeUndefined();
  });

  it('hides the provider choice when only one key exists', () => {
    const wrapper = mountAssistant([PROVIDERS[0]]);

    expect(find(wrapper, 'setup-assistant-provider').exists()).toBe(false);
  });

  it('keeps the answer and explains when the AI is blocked', async () => {
    CrmSetupAPI.assistant.mockRejectedValue(
      failure({ error: 'blocked', reason: 'over_budget' })
    );
    const wrapper = mountAssistant();

    await answer(wrapper, 'Uma padaria de bairro.');

    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_SETUP.ASSISTANT.ERRORS.OVER_BUDGET'
    );
    expect(
      wrapper.findAll('[data-testid="setup-assistant-user"]')
    ).toHaveLength(0);
    expect(
      find(wrapper, 'setup-assistant-input').find('textarea').element.value
    ).toBe('Uma padaria de bairro.');
  });

  it('reviews the proposal and creates the agent', async () => {
    const wrapper = mountAssistant();
    await answer(wrapper, 'Uma padaria de bairro.');

    await find(wrapper, 'setup-assistant-propose').trigger('click');
    await flushPromises();

    expect(CrmSetupAPI.proposal).toHaveBeenCalledWith(
      expect.arrayContaining([
        { role: 'user', content: 'Uma padaria de bairro.' },
      ]),
      'gemini'
    );
    expect(find(wrapper, 'setup-proposal').exists()).toBe(true);

    await find(wrapper, 'setup-proposal-create').trigger('click');
    await flushPromises();

    expect(CrmSetupAPI.apply).toHaveBeenCalledWith({
      ...PROPOSAL,
      provider: 'gemini',
    });
    expect(wrapper.emitted('created')).toHaveLength(1);
    expect(find(wrapper, 'setup-assistant-done').exists()).toBe(true);

    await find(wrapper, 'setup-assistant-open-agent').trigger('click');
    expect(mocks.resolve).toHaveBeenCalledWith({
      name: 'crm_ai_agents_edit',
      params: { accountId: 1, agentId: 7 },
    });
    expect(window.open).toHaveBeenCalledWith(
      '/app/crm_ai_agents_edit/7',
      '_blank',
      'noopener'
    );
  });

  it('stays on the review and shows the reason when creating fails', async () => {
    CrmSetupAPI.apply.mockRejectedValue(
      failure({ message: 'Nome é muito longo' })
    );
    const wrapper = mountAssistant();
    await answer(wrapper, 'Uma padaria de bairro.');
    await find(wrapper, 'setup-assistant-propose').trigger('click');
    await flushPromises();

    await find(wrapper, 'setup-proposal-create').trigger('click');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith('Nome é muito longo');
    expect(find(wrapper, 'setup-proposal').exists()).toBe(true);
    expect(wrapper.emitted('created')).toBeUndefined();
  });

  it('stops asking after the last allowed answer', async () => {
    const wrapper = mountAssistant();

    for (let turn = 0; turn < 12; turn += 1) {
      // eslint-disable-next-line no-await-in-loop
      await answer(wrapper, `Resposta ${turn}`);
    }

    expect(CrmSetupAPI.assistant).toHaveBeenCalledTimes(12);
    expect(find(wrapper, 'setup-assistant-input').exists()).toBe(false);
    expect(wrapper.text()).toContain('CRM_SETUP.ASSISTANT.TURNS_DONE');
  });
});
