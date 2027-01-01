import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiAgentStoreAPI from 'dashboard/api/crmAiAgentStore';
import AiAgentStorePage from '../pages/AiAgentStorePage.vue';

withFullI18n('pt_BR');
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ alert: vi.fn(), push: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({ useRouter: () => ({ push: mocks.push }) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmAiAgentStore', () => ({
  default: {
    get: vi.fn(),
    hire: vi.fn(),
    interview: vi.fn(),
    proposal: vi.fn(),
    createAgent: vi.fn(),
    ask: vi.fn(),
  },
}));
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { template: '<nav />' },
}));
vi.mock('../components/AiSetupWarning.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title'],
    template: '<div><h1>{{ title }}</h1><slot /></div>',
  },
}));

const template = (key, area, agent = null) => ({
  key,
  area,
  name: `Nome ${key}`,
  tagline: `Faz ${key}`,
  skills: [`Habilidade ${key}`],
  note: `Nota ${key}`,
  example: `Exemplo ${key}`,
  agent,
});

const store = ({ hired = null, providers } = {}) => ({
  data: {
    templates: [
      template('writer', 'marketing', hired),
      template('seller', 'sales'),
    ],
    assistant_providers: providers || [{ id: 'openai', model: 'gpt-6-luna' }],
  },
});

const hiredAgent = { id: 3, name: 'Redator', enabled: false };

const mountPage = async () => {
  const wrapper = mount(AiAgentStorePage, {
    global: { stubs: { Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

const write = async (wrapper, text) => {
  await find(wrapper, 'store-chat-input').find('textarea').setValue(text);
  await wrapper.find('form').trigger('submit');
  await flushPromises();
};

describe('AI agent store', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAgentStoreAPI.get.mockResolvedValue(store());
    CrmAiAgentsAPI.get.mockResolvedValue({ data: { payload: [] } });
  });

  it('lists the ready agents by area, with skills and cost', async () => {
    const wrapper = await mountPage();

    expect(wrapper.text()).toContain('Marketing');
    expect(wrapper.text()).toContain('Vendas');
    expect(find(wrapper, 'store-card-writer').text()).toContain(
      'Habilidade writer'
    );
    expect(find(wrapper, 'store-count').text()).toContain('0');
    expect(find(wrapper, 'store-need-key').exists()).toBe(false);
  });

  it('hires an agent, which arrives turned off', async () => {
    CrmAiAgentStoreAPI.hire.mockResolvedValue(store({ hired: hiredAgent }));
    const wrapper = await mountPage();

    await find(wrapper, 'store-hire').trigger('click');
    await flushPromises();

    expect(CrmAiAgentStoreAPI.hire).toHaveBeenCalledWith('writer');
    const card = find(wrapper, 'store-card-writer');
    expect(card.text()).toContain('No seu time');
    expect(card.text()).toContain('Desligado');
    await find(wrapper, 'store-configure').trigger('click');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_ai_agents_edit',
      params: { agentId: 3 },
    });
  });

  it('shows why an agent could not be hired', async () => {
    CrmAiAgentStoreAPI.hire.mockRejectedValue({
      response: { data: { message: 'Limite de agentes' } },
    });
    const wrapper = await mountPage();

    await find(wrapper, 'store-hire').trigger('click');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith('Limite de agentes');
  });

  it('asks for a key before hiring or creating', async () => {
    CrmAiAgentStoreAPI.get.mockResolvedValue(store({ providers: [] }));
    const wrapper = await mountPage();

    expect(find(wrapper, 'store-need-key').text()).toContain('key de IA');
    expect(find(wrapper, 'store-hire').attributes('disabled')).toBeDefined();
    expect(find(wrapper, 'store-create').attributes('disabled')).toBeDefined();
  });

  it('asks a hired agent for work and keeps the text after a failure', async () => {
    CrmAiAgentStoreAPI.get.mockResolvedValue(store({ hired: hiredAgent }));
    CrmAiAgentStoreAPI.ask
      .mockResolvedValueOnce({ data: { reply: 'Aqui está o texto.' } })
      .mockRejectedValueOnce({ response: { data: { reason: 'over_budget' } } });
    const wrapper = await mountPage();

    await find(wrapper, 'store-ask').trigger('click');
    await find(wrapper, 'agent-work-example').trigger('click');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(CrmAiAgentStoreAPI.ask).toHaveBeenCalledWith(3, [
      { role: 'user', content: 'Exemplo writer' },
    ]);
    expect(find(wrapper, 'store-chat-assistant').text()).toBe(
      'Aqui está o texto.'
    );

    await write(wrapper, 'Mais curto');

    expect(wrapper.findAll('[data-testid="store-chat-user"]')).toHaveLength(1);
    expect(wrapper.find('textarea').element.value).toBe('Mais curto');
    expect(mocks.alert).toHaveBeenCalled();

    await find(wrapper, 'store-back').trigger('click');
    expect(find(wrapper, 'store-count').exists()).toBe(true);
  });

  it('lists the other agents of the team, which can also be asked', async () => {
    CrmAiAgentStoreAPI.get.mockResolvedValue(store({ hired: hiredAgent }));
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: {
        payload: [
          { id: 3, name: 'Redator' },
          { id: 9, name: 'Luna' },
        ],
      },
    });
    const wrapper = await mountPage();

    const others = wrapper.findAll('[data-testid="store-other"]');
    expect(others).toHaveLength(1);
    await others[0].find('[data-testid="store-ask"]').trigger('click');

    expect(find(wrapper, 'agent-work').text()).toContain('Luna');
  });

  it('creates an agent from the interview, only after the review', async () => {
    CrmAiAgentStoreAPI.interview.mockResolvedValue({
      data: { reply: 'E o tom?', ready: true },
    });
    CrmAiAgentStoreAPI.proposal.mockResolvedValue({
      data: {
        name: 'Agenda',
        description: 'Cuida da agenda',
        instructions: 'Organize a semana.',
        handoff_message: '',
      },
    });
    CrmAiAgentStoreAPI.createAgent.mockResolvedValue({
      data: { agent_id: 12 },
    });
    const wrapper = await mountPage();

    await find(wrapper, 'store-create').trigger('click');
    await write(wrapper, 'Quero organizar a agenda');
    await find(wrapper, 'agent-interview-propose').trigger('click');
    await flushPromises();
    expect(CrmAiAgentStoreAPI.createAgent).not.toHaveBeenCalled();

    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(CrmAiAgentStoreAPI.createAgent).toHaveBeenCalledWith({
      name: 'Agenda',
      description: 'Cuida da agenda',
      instructions: 'Organize a semana.',
      handoff_message: '',
      provider: 'openai',
    });
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_ai_agents_edit',
      params: { agentId: 12 },
    });
  });

  it('offers to try again when the store does not load', async () => {
    CrmAiAgentStoreAPI.get.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountPage();

    expect(wrapper.find('[role="alert"]').exists()).toBe(true);
    await wrapper.find('button').trigger('click');
    await flushPromises();

    expect(find(wrapper, 'store-count').exists()).toBe(true);
  });
});
