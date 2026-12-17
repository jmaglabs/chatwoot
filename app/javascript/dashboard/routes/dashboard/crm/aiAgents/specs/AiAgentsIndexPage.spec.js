import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { reactive, ref } from 'vue';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiAPI from 'dashboard/api/crmAi';
import AiAgentsIndexPage from '../pages/AiAgentsIndexPage.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  replace: vi.fn(),
  route: null,
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({
  useRoute: () => mocks.route,
  useRouter: () => ({ push: mocks.push, replace: mocks.replace }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: {
    get: vi.fn(),
    delete: vi.fn(),
  },
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('../../../settings/crmAi/Index.vue', () => ({
  default: {
    emits: ['saved'],
    template:
      '<section data-testid="costs-stub"><button data-testid="costs-save" @click="$emit(\'saved\')" /></section>',
  },
}));
vi.mock('../../../settings/crmAi/Provider.vue', () => ({
  default: {
    emits: ['saved'],
    template:
      '<section data-testid="provider-stub"><button data-testid="provider-save" @click="$emit(\'saved\')" /></section>',
  },
}));
vi.mock('../components/CrmKnowledgeBase.vue', () => ({
  default: { template: '<section data-testid="knowledge-stub" />' },
}));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="actions" /></header>',
  },
}));

const agent = (overrides = {}) => ({
  id: 3,
  name: 'Luna',
  role: 'triage',
  inbox_ids: [7],
  routes: [{ id: 4, name: 'Sol' }],
  inboxes: [{ id: 7, name: 'Site', channel_type: 'Channel::WebWidget' }],
  ...overrides,
});

const readySettings = {
  settings: { enabled: true, monthly_budget_cents: null },
  provider_status: { configured: true },
};

const mountPage = async (tab = undefined) => {
  mocks.route = reactive({ name: 'crm_ai_agents_index', query: { tab } });
  mocks.replace.mockImplementation(to => {
    mocks.route.query = to.query;
  });
  const wrapper = mount(AiAgentsIndexPage, {
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

describe('AI agents list', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: {
        payload: [
          agent(),
          agent({
            id: 4,
            name: 'Sol',
            role: 'specialist',
            inboxes: [],
            routes: [],
          }),
        ],
      },
    });
    CrmAiAPI.getSettings.mockResolvedValue({ data: readySettings });
  });

  it('lists agents with role, inboxes and routes, and no setup warning when AI is ready', async () => {
    const wrapper = await mountPage();
    const rows = wrapper.findAll('[data-testid="ai-agent-row"]');

    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('Luna');
    expect(rows[0].text()).toContain('Site (Website)');
    expect(rows[0].get('[data-testid="ai-agent-role"]').text()).toBe(
      'CRM_AI_AGENTS.ROLES.TRIAGE'
    );
    expect(rows[0].get('[data-testid="ai-agent-routes"]').exists()).toBe(true);
    expect(rows[1].get('[data-testid="ai-agent-role"]').text()).toBe(
      'CRM_AI_AGENTS.ROLES.SPECIALIST'
    );
    expect(rows[1].text()).toContain('CRM_AI_AGENTS.LIST.NO_INBOXES');
    expect(rows[1].find('[data-testid="ai-agent-routes"]').exists()).toBe(
      false
    );
    expect(rows[0].text()).not.toContain('CRM_AI_AGENTS.LIST.ON');
    expect(wrapper.find('[data-testid="ai-setup-warning"]').exists()).toBe(
      false
    );
  });

  it('switches tabs through the URL and shows costs inside the same page', async () => {
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="ai-tab-costs"]').trigger('click');
    expect(mocks.replace).toHaveBeenCalledWith(
      expect.objectContaining({ query: { tab: 'costs' } })
    );
    await flushPromises();
    expect(wrapper.find('[data-testid="costs-stub"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="ai-agent-row"]').exists()).toBe(false);
    expect(
      wrapper.get('[data-testid="ai-tab-costs"]').attributes()
    ).toHaveProperty('aria-current', 'page');
  });

  it('shows the knowledge base and provider tabs between agents and costs', async () => {
    const wrapper = await mountPage('knowledge');

    expect(
      wrapper.findAll('nav button').map(item => item.attributes('data-testid'))
    ).toEqual([
      'ai-tab-agents',
      'ai-tab-knowledge',
      'ai-tab-provider',
      'ai-tab-costs',
    ]);
    expect(wrapper.get('[data-testid="ai-tab-provider"]').text()).toBe(
      'CRM_AI_AGENTS.TABS.PROVIDER'
    );
    expect(wrapper.get('[data-testid="ai-tab-knowledge"]').text()).toBe(
      'CRM_AI_AGENTS.TABS.KNOWLEDGE'
    );
    expect(wrapper.find('[data-testid="knowledge-stub"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="ai-agent-row"]').exists()).toBe(false);
  });

  it('opens on the costs tab when the link asks for it', async () => {
    const wrapper = await mountPage('costs');

    expect(wrapper.find('[data-testid="costs-stub"]').exists()).toBe(true);
  });

  it('opens on the provider tab when the link asks for it', async () => {
    const wrapper = await mountPage('provider');

    expect(wrapper.find('[data-testid="provider-stub"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="costs-stub"]').exists()).toBe(false);
  });

  it('asks for the account API key and links to the provider tab', async () => {
    CrmAiAPI.getSettings.mockResolvedValue({
      data: {
        settings: { enabled: true, monthly_budget_cents: null },
        provider_status: { configured: false },
      },
    });
    const wrapper = await mountPage();
    const warning = wrapper.get('[data-testid="ai-setup-warning"]');

    expect(warning.text()).toContain('CRM_AI_AGENTS.SETUP.NO_KEY');
    expect(warning.text()).not.toContain('administrador da plataforma');
    expect(warning.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'crm_ai_agents_index',
      params: {},
      query: { tab: 'provider' },
    });
  });

  it('does not warn without a monthly limit: the limit is optional', async () => {
    CrmAiAPI.getSettings.mockResolvedValue({ data: readySettings });
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="ai-setup-warning"]').exists()).toBe(
      false
    );
  });

  it('says support paused the AI, with no link', async () => {
    CrmAiAPI.getSettings.mockResolvedValue({
      data: { settings: { enabled: false } },
    });
    const wrapper = await mountPage();
    const warning = wrapper.get('[data-testid="ai-setup-warning"]');

    expect(warning.text()).toContain('CRM_AI_AGENTS.SETUP.DISABLED');
    expect(warning.findComponent(RouterLinkStub).exists()).toBe(false);
  });

  it('checks the setup again after the key is saved', async () => {
    CrmAiAPI.getSettings.mockResolvedValueOnce({
      data: {
        settings: { enabled: true },
        provider_status: { configured: false },
      },
    });
    CrmAiAPI.getSettings.mockResolvedValue({ data: readySettings });
    const wrapper = await mountPage('provider');
    expect(wrapper.find('[data-testid="ai-setup-warning"]').exists()).toBe(
      true
    );

    await wrapper.get('[data-testid="provider-save"]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-testid="ai-setup-warning"]').exists()).toBe(
      false
    );
  });

  it('deletes an agent only after confirmation', async () => {
    CrmAiAgentsAPI.delete.mockResolvedValue({});
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="ai-agent-delete"]').trigger('click');
    expect(CrmAiAgentsAPI.delete).not.toHaveBeenCalled();
    await wrapper
      .get('[data-testid="ai-agent-confirm-delete"]')
      .trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.delete).toHaveBeenCalledWith(3);
    expect(wrapper.findAll('[data-testid="ai-agent-row"]')).toHaveLength(1);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.LIST.DELETED');
  });

  it('opens the edit page and the new page', async () => {
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="ai-agent-row"] button').trigger('click');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_ai_agents_edit',
      params: { agentId: 3 },
      query: undefined,
    });
    await wrapper.get('[data-testid="ai-agent-new"]').trigger('click');
    expect(mocks.push).toHaveBeenLastCalledWith({
      name: 'crm_ai_agents_new',
      params: undefined,
      query: undefined,
    });
  });

  it('sends old links of the handoffs tab to the alerts center', async () => {
    await mountPage('handoffs');

    expect(mocks.replace).toHaveBeenCalledWith({
      name: 'crm_alerts',
      params: undefined,
      query: undefined,
    });
  });

  it('shows a retry when loading fails', async () => {
    CrmAiAgentsAPI.get.mockRejectedValue(new Error('offline'));
    const wrapper = await mountPage();

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'CRM_AI_AGENTS.LOAD_ERROR'
    );
  });
});
