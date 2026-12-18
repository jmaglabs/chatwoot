import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiAPI from 'dashboard/api/crmAi';
import AiAgentFormPage from '../pages/AiAgentFormPage.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  dispatch: vi.fn(),
  params: {},
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({
  useRouter: () => ({ push: mocks.push }),
  useRoute: () => ({ params: mocks.params }),
}));
vi.mock('vuex', () => ({ useStore: () => ({ dispatch: mocks.dispatch }) }));
vi.mock('dashboard/composables/store', async () => {
  const { ref: vueRef } = await import('vue');
  const getters = {
    'inboxes/getInboxes': [
      { id: 7, name: 'WhatsApp vendas', channel_type: 'Channel::Whatsapp' },
      { id: 8, name: 'Site', channel_type: 'Channel::WebWidget' },
    ],
    'teams/getTeams': [{ id: 5, name: 'Suporte' }],
    'agents/getAgents': [{ id: 9, name: 'Ana' }],
  };
  return { useMapGetter: name => vueRef(getters[name]) };
});
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { get: vi.fn(), show: vi.fn(), create: vi.fn(), update: vi.fn() },
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="actions" /></header>',
  },
}));

const provider = (id, models, keyPresent = true) => ({
  id,
  models,
  key_present: keyPresent,
  api_base_url: null,
});
const withProviders = providers =>
  CrmAiAPI.getSettings.mockResolvedValue({
    data: {
      settings: { enabled: true, monthly_budget_cents: null },
      provider_status: {
        configured: providers.some(item => item.key_present),
        providers,
      },
    },
  });

const mountPage = async () => {
  const wrapper = mount(AiAgentFormPage, {
    global: {
      stubs: { RouterLink: RouterLinkStub, Spinner: true, ChannelIcon: true },
    },
  });
  await flushPromises();
  return wrapper;
};

const inboxCheckbox = (wrapper, index) =>
  wrapper.findAll('[data-testid="ai-agent-inbox"]')[index].get('input');

const routeCheckbox = (wrapper, index) =>
  wrapper.findAll('[data-testid="ai-agent-route"]')[index].get('input');

describe('AI agent form', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.params = {};
    withProviders([
      provider('openai', ['gpt-6-luna', 'gpt-6-sol']),
      provider('anthropic', ['claude-sonnet-5']),
      provider('gemini', ['gemini-3.5-flash'], false),
    ]);
    CrmAiAgentsAPI.create.mockResolvedValue({ data: { payload: { id: 1 } } });
    CrmAiAgentsAPI.update.mockResolvedValue({ data: { payload: { id: 3 } } });
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: {
        payload: [
          { id: 3, name: 'Luna', routing_description: '' },
          { id: 4, name: 'Financeiro', routing_description: 'Boletos' },
        ],
      },
    });
  });

  it('creates a triage agent with inboxes, routes, handoff settings and the chosen actions', async () => {
    const wrapper = await mountPage();

    expect(mocks.dispatch).toHaveBeenCalledWith('teams/get');
    expect(mocks.dispatch).toHaveBeenCalledWith('agents/get');
    expect(wrapper.text()).toContain('WhatsApp');
    await wrapper.get('[data-testid="ai-agent-name"]').setValue('  Luna ');
    expect(wrapper.find('[data-testid="ai-agent-enabled"]').exists()).toBe(
      false
    );
    await wrapper.get('[data-testid="ai-agent-role-triage"] input').setValue();
    await wrapper
      .get('[data-testid="ai-agent-routing-description"]')
      .setValue(' Recepção ');
    await wrapper.get('[data-testid="ai-agent-provider"]').setValue('openai');
    await wrapper.get('[data-testid="ai-agent-model"]').setValue('gpt-6-sol');
    expect(wrapper.findAll('[data-testid="ai-agent-route"]')).toHaveLength(2);
    expect(wrapper.text()).toContain('Boletos');
    await routeCheckbox(wrapper, 1).setValue(true);
    await wrapper
      .get('[data-testid="ai-agent-instructions"]')
      .setValue('Seja breve.');
    await wrapper
      .get('[data-testid="ai-agent-knowledge"]')
      .setValue('Abrimos às 9h.');
    await inboxCheckbox(wrapper, 1).setValue(true);
    await wrapper.get('[data-testid="ai-agent-team"]').setValue(5);
    await wrapper.get('[data-testid="ai-agent-assignee"]').setValue(9);
    await wrapper
      .get('[data-testid="ai-agent-handoff-message"]')
      .setValue('Um momento.');
    await wrapper.get('[data-testid="ai-agent-reply-limit"]').setValue('15');
    await wrapper
      .findAll('[data-testid="ai-agent-capability"]')[2]
      .get('input')
      .setValue(true);
    await wrapper.get('[data-testid="ai-agent-form"]').trigger('submit');
    await flushPromises();

    expect(CrmAiAgentsAPI.create).toHaveBeenCalledWith({
      name: 'Luna',
      role: 'triage',
      provider: 'openai',
      model: 'gpt-6-sol',
      routing_description: 'Recepção',
      route_agent_ids: [4],
      instructions: 'Seja breve.',
      knowledge: 'Abrimos às 9h.',
      inbox_ids: [7],
      capabilities: ['handoff', 'open_case'],
      handoff_team_id: 5,
      handoff_assignee_id: 9,
      handoff_message: 'Um momento.',
      max_replies_per_conversation: 15,
    });
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.FORM.SAVED');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_ai_agents_index',
      params: undefined,
      query: undefined,
    });
  });

  it('counts knowledge characters and starts every action off except handoff', async () => {
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="ai-agent-knowledge"]').setValue('12345');
    expect(wrapper.get('[data-testid="ai-agent-knowledge-count"]').text()).toBe(
      '5 / 30000'
    );
    expect(
      wrapper.get('[data-testid="ai-agent-knowledge"]').attributes('maxlength')
    ).toBe('30000');

    const capabilities = wrapper.findAll('[data-testid="ai-agent-capability"]');
    expect(capabilities).toHaveLength(4);
    expect(capabilities[0].get('input').element.checked).toBe(true);
    expect(capabilities[0].get('input').element.disabled).toBe(true);
    capabilities.slice(1).forEach(item => {
      expect(item.get('input').element.checked).toBe(false);
      expect(item.get('input').element.disabled).toBe(false);
    });
    expect(capabilities[1].text()).toContain(
      'CRM_AI_AGENTS.CAPABILITY_HELP.MOVE_CARD'
    );
  });

  it('checks the name, provider, model and reply limit before saving', async () => {
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="ai-agent-form"]').trigger('submit');
    expect(wrapper.get('[data-testid="ai-agent-error"]').text()).toBe(
      'CRM_AI_AGENTS.FORM.NAME_REQUIRED'
    );

    await wrapper.get('[data-testid="ai-agent-name"]').setValue('Luna');
    await wrapper.get('[data-testid="ai-agent-form"]').trigger('submit');
    expect(wrapper.get('[data-testid="ai-agent-error"]').text()).toBe(
      'CRM_AI_AGENTS.FORM.PROVIDER_REQUIRED'
    );

    await wrapper
      .get('[data-testid="ai-agent-provider"]')
      .setValue('anthropic');
    await wrapper.get('[data-testid="ai-agent-form"]').trigger('submit');
    expect(wrapper.get('[data-testid="ai-agent-error"]').text()).toBe(
      'CRM_AI_AGENTS.FORM.MODEL_REQUIRED'
    );

    await wrapper
      .get('[data-testid="ai-agent-model"]')
      .setValue('claude-sonnet-5');
    await wrapper.get('[data-testid="ai-agent-reply-limit"]').setValue('0');
    await wrapper.get('[data-testid="ai-agent-form"]').trigger('submit');
    expect(wrapper.get('[data-testid="ai-agent-error"]').text()).toBe(
      'CRM_AI_AGENTS.FORM.REPLY_LIMIT_INVALID'
    );
    expect(CrmAiAgentsAPI.create).not.toHaveBeenCalled();
  });

  it('asks for a key in the place of the fields when the account has none', async () => {
    withProviders([provider('openai', ['gpt-6-luna'], false)]);
    const wrapper = await mountPage();

    const notices = wrapper.findAll('[data-testid="ai-setup-warning"]');
    expect(notices).toHaveLength(1);
    expect(notices[0].text()).toContain('CRM_AI_AGENTS.SETUP.NO_KEY');
    expect(notices[0].findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: 'settings_ai',
    });
    expect(wrapper.find('[data-testid="ai-agent-provider"]').exists()).toBe(
      false
    );

    await wrapper.get('[data-testid="ai-agent-name"]').setValue('Luna');
    await wrapper.get('[data-testid="ai-agent-form"]').trigger('submit');
    expect(wrapper.get('[data-testid="ai-agent-error"]').text()).toBe(
      'CRM_AI_AGENTS.SETUP.NO_KEY'
    );
    expect(CrmAiAgentsAPI.create).not.toHaveBeenCalled();
  });

  it('says the provider has no key, and still saves the other fields', async () => {
    mocks.params = { agentId: '3' };
    CrmAiAgentsAPI.show.mockResolvedValue({
      data: {
        payload: {
          id: 3,
          name: 'Luna',
          role: 'specialist',
          provider: 'gemini',
          model: 'gemini-3.5-flash',
          max_replies_per_conversation: 20,
        },
      },
    });
    const wrapper = await mountPage();

    expect(
      wrapper.get('[data-testid="ai-agent-provider-without-key"]').text()
    ).toBe('CRM_AI_AGENTS.FORM.PROVIDER_WITHOUT_KEY');
    await wrapper.get('[data-testid="ai-agent-name"]').setValue('Lua');
    await wrapper.get('[data-testid="ai-agent-form"]').trigger('submit');
    await flushPromises();

    expect(CrmAiAgentsAPI.update).toHaveBeenCalledWith(
      '3',
      expect.objectContaining({
        name: 'Lua',
        provider: 'gemini',
        model: 'gemini-3.5-flash',
      })
    );
  });

  it('loads and updates an existing agent, showing server errors', async () => {
    mocks.params = { agentId: '3' };
    CrmAiAgentsAPI.show.mockResolvedValue({
      data: {
        payload: {
          id: 3,
          name: 'Luna',
          role: 'specialist',
          provider: 'openai',
          model: 'gpt-6-luna',
          routing_description: 'Vendas',
          route_agent_ids: [4],
          instructions: 'Oi',
          knowledge: '',
          inbox_ids: [8],
          capabilities: ['handoff'],
          handoff_team_id: null,
          handoff_assignee_id: null,
          handoff_message: null,
          max_replies_per_conversation: 20,
        },
      },
    });
    CrmAiAgentsAPI.update.mockRejectedValueOnce({
      response: {
        data: {
          message: 'Uma das caixas de entrada já tem outro agente de IA.',
        },
      },
    });
    const wrapper = await mountPage();

    expect(CrmAiAgentsAPI.show).toHaveBeenCalledWith('3');
    expect(wrapper.get('[data-testid="ai-agent-name"]').element.value).toBe(
      'Luna'
    );
    // The agent itself is not offered as a route target.
    expect(wrapper.findAll('[data-testid="ai-agent-route"]')).toHaveLength(1);
    expect(routeCheckbox(wrapper, 0).element.checked).toBe(true);
    // Sorted by name: Site (8) comes first.
    expect(inboxCheckbox(wrapper, 0).element.checked).toBe(true);
    expect(inboxCheckbox(wrapper, 1).element.checked).toBe(false);

    await wrapper.get('[data-testid="ai-agent-form"]').trigger('submit');
    await flushPromises();
    expect(wrapper.get('[data-testid="ai-agent-error"]').text()).toBe(
      'Uma das caixas de entrada já tem outro agente de IA.'
    );

    await wrapper.get('[data-testid="ai-agent-form"]').trigger('submit');
    await flushPromises();
    expect(CrmAiAgentsAPI.update).toHaveBeenLastCalledWith(
      '3',
      expect.objectContaining({
        name: 'Luna',
        role: 'specialist',
        provider: 'openai',
        model: 'gpt-6-luna',
        routing_description: 'Vendas',
        route_agent_ids: [4],
        inbox_ids: [8],
        handoff_message: '',
      })
    );
    expect(mocks.push).toHaveBeenCalled();
  });
});
