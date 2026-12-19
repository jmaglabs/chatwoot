import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiRoutersAPI from 'dashboard/api/crmAiRouters';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import AiRouterFormPage from '../pages/AiRouterFormPage.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  replace: vi.fn(),
  push: vi.fn(),
  params: {},
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: mocks.params }),
  useRouter: () => ({ push: mocks.push, replace: mocks.replace }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmAiRouters', () => ({
  default: { show: vi.fn(), create: vi.fn(), update: vi.fn(), test: vi.fn() },
}));
vi.mock('dashboard/api/crmFunnels', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: { props: ['title'], template: '<h1>{{ title }}</h1>' },
}));

const agents = [
  { id: 3, name: 'Luna', routing_description: 'Vendas', enabled: true },
  { id: 4, name: 'Nina', routing_description: 'Boletos', enabled: false },
];
const config = {
  name: 'Entrada',
  provider: 'openai',
  model: 'gpt-6-luna',
  min_confidence: 60,
  context_messages: 8,
  fallback_agent_id: 3,
  switch_message: '',
  intents: [
    {
      id: 9,
      agent_id: 3,
      name: 'Vendas',
      description: 'Comprar',
      examples: [],
      stage_id: null,
    },
  ],
};
const saved = (overrides = {}) => ({
  ...config,
  id: 2,
  enabled: false,
  provider_ready: true,
  switch_message: null,
  inboxes: [{ id: 8, name: 'Site', channel_type: 'Channel::WebWidget' }],
  ...overrides,
});

const id = name => `[data-testid="${name}"]`;
const mountPage = async () => {
  const wrapper = mount(AiRouterFormPage, {
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};
const openRouter = async (overrides = {}) => {
  mocks.params = { routerId: '2' };
  CrmAiRoutersAPI.show.mockResolvedValue({
    data: { payload: saved(overrides) },
  });
  return mountPage();
};
const save = async wrapper => {
  await wrapper.get(id('ai-router-save')).trigger('click');
  await flushPromises();
};
const isDisabled = (wrapper, name) =>
  wrapper.get(id(name)).attributes('disabled') !== undefined;

describe('Router form', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.params = {};
    CrmAiAgentsAPI.get.mockResolvedValue({ data: { payload: agents } });
    CrmFunnelsAPI.get.mockResolvedValue({
      data: {
        payload: [
          {
            id: 5,
            name: 'Cobrança',
            stages: [
              { id: 21, name: 'Novo' },
              { id: 22, name: 'Em andamento' },
            ],
          },
        ],
      },
    });
    CrmAiAPI.getSettings.mockResolvedValue({
      data: {
        settings: { enabled: true },
        provider_status: {
          configured: true,
          providers: [
            { id: 'openai', key_present: true, models: ['gpt-6-luna'] },
          ],
        },
      },
    });
  });

  it('creates a router that is off, with a subject filled by its agent', async () => {
    CrmAiRoutersAPI.create.mockResolvedValue({ data: { payload: { id: 2 } } });
    const wrapper = await mountPage();
    expect(wrapper.find(id('ai-router-status')).exists()).toBe(false);

    await save(wrapper);
    expect(wrapper.get(id('ai-router-error')).text()).toBe(
      'CRM_AI_ROUTERS.FORM.NAME_REQUIRED'
    );
    await wrapper.get(id('ai-router-name')).setValue(' Entrada ');
    await save(wrapper);
    // No provider is chosen for the person.
    expect(wrapper.get(id('ai-router-error')).text()).toBe(
      'CRM_AI_ROUTERS.FORM.PROVIDER_REQUIRED'
    );
    await wrapper.get(id('ai-router-provider')).setValue('openai');
    await wrapper.get(id('ai-router-model')).setValue('gpt-6-luna');
    await wrapper.get(id('ai-router-intent-add')).trigger('click');
    await save(wrapper);
    expect(wrapper.get(id('ai-router-error')).text()).toBe(
      'CRM_AI_ROUTERS.FORM.INTENT_INCOMPLETE'
    );
    expect(CrmAiRoutersAPI.create).not.toHaveBeenCalled();

    await wrapper.get(id('ai-router-intent-agent')).setValue('4');
    expect(wrapper.get(id('ai-router-intent-name')).element.value).toBe('Nina');
    await wrapper
      .get(id('ai-router-intent-examples'))
      .setValue('meu boleto\n2 via');
    const stage = wrapper.get(id('ai-router-intent-stage'));
    expect(stage.text()).toContain('Cobrança › Em andamento');
    await stage.setValue('22');
    await wrapper.get(id('ai-router-fallback')).setValue(3);
    await save(wrapper);

    expect(CrmAiRoutersAPI.create).toHaveBeenCalledWith({
      ...config,
      enabled: false,
      intents: [
        {
          agent_id: 4,
          name: 'Nina',
          description: 'Boletos',
          examples: ['meu boleto', '2 via'],
          stage_id: 22,
        },
      ],
    });
    expect(mocks.replace).toHaveBeenCalledWith({
      name: 'crm_ai_routers_edit',
      params: { routerId: 2 },
    });
  });

  it('turns on only what is saved, apart from the form', async () => {
    CrmAiRoutersAPI.update.mockImplementation((_, data) =>
      Promise.resolve({ data: { payload: saved(data) } })
    );
    const wrapper = await openRouter();
    expect(isDisabled(wrapper, 'ai-router-save')).toBe(true);
    expect(wrapper.get(id('ai-agent-inboxes')).text()).toContain('Site');

    await wrapper.get(id('ai-router-min-confidence')).setValue('75');
    expect(isDisabled(wrapper, 'ai-router-enabled')).toBe(true);
    expect(wrapper.get(id('ai-router-status')).text()).toContain(
      'CRM_AI_ROUTERS.STATUS.SAVE_FIRST'
    );
    await save(wrapper);
    expect(CrmAiRoutersAPI.update).toHaveBeenLastCalledWith('2', {
      ...config,
      min_confidence: 75,
    });

    await wrapper.get(id('ai-router-enabled')).trigger('click');
    await flushPromises();
    expect(CrmAiRoutersAPI.update).toHaveBeenLastCalledWith('2', {
      enabled: true,
    });
    expect(mocks.alert).toHaveBeenLastCalledWith(
      'CRM_AI_ROUTERS.STATUS.TURNED_ON'
    );
  });

  it('removes a subject and shows the refusal of the server', async () => {
    CrmAiRoutersAPI.update.mockRejectedValue({
      response: { data: { message: 'Adicione uma intenção.' } },
    });
    const wrapper = await openRouter({ enabled: true });
    await wrapper.get(id('ai-router-intent-remove')).trigger('click');
    await save(wrapper);

    expect(CrmAiRoutersAPI.update).toHaveBeenCalledWith('2', {
      ...config,
      intents: [],
    });
    expect(wrapper.get(id('ai-router-error')).text()).toBe(
      'Adicione uma intenção.'
    );
  });

  it('tests a sentence with what is on the screen and says who would answer', async () => {
    CrmAiRoutersAPI.test.mockResolvedValue({
      data: {
        payload: {
          intent: 'Vendas',
          confidence: 40,
          min_confidence: 75,
          reason: 'low_confidence',
          agent_id: 3,
          agent_name: 'Luna',
          error: null,
          model: 'gpt-6-luna',
          input_tokens: 90,
          output_tokens: 12,
          cost_cents: 0.01,
          latency_ms: 800,
        },
      },
    });
    const wrapper = await openRouter();
    expect(wrapper.text()).toContain('CRM_AI_ROUTERS.TEST.NOTICE');
    await wrapper.get(id('ai-router-min-confidence')).setValue('75');
    await wrapper.get(id('ai-router-test-text')).setValue(' quanto custa? ');
    await wrapper.get(id('ai-router-test')).trigger('submit');
    await flushPromises();

    expect(CrmAiRoutersAPI.test).toHaveBeenCalledWith({
      ...config,
      min_confidence: 75,
      id: 2,
      message: 'quanto custa?',
    });
    const result = wrapper.get(id('ai-router-test-result')).text();
    expect(result).toContain('CRM_AI_ROUTERS.TEST.LOW_CONFIDENCE');
    expect(result).toContain('CRM_AI_ROUTERS.TEST.WHO');
    expect(CrmAiRoutersAPI.update).not.toHaveBeenCalled();
  });

  it('asks for an agent first when the account has none', async () => {
    CrmAiAgentsAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = await mountPage();

    expect(wrapper.find(id('ai-router-no-agents')).exists()).toBe(true);
    expect(wrapper.find(id('ai-router-form')).exists()).toBe(false);
  });
});
