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
    getHandoffs: vi.fn(),
    resolveHandoff: vi.fn(),
  },
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('../components/WebhookBotsPanel.vue', () => ({
  default: { template: '<section data-testid="webhook-panel-stub" />' },
}));
vi.mock('../../../settings/crmAi/Index.vue', () => ({
  default: { template: '<section data-testid="costs-stub" />' },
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

const handoff = {
  id: 11,
  reason: 'customer_asked',
  status: 'open',
  summary: 'Quer falar com vendas',
  agent_name: 'Luna',
  conversation_id: 42,
  inbox_name: 'Site',
  contact_name: 'Maria',
};

const readySettings = {
  settings: { enabled: true, monthly_budget_cents: 10000 },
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
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [handoff] },
    });
    CrmAiAPI.getSettings.mockResolvedValue({ data: readySettings });
  });

  it('lists agents with role, inboxes and routes, plus the webhook bots, and no setup warning when AI is ready', async () => {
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
    expect(wrapper.find('[data-testid="webhook-panel-stub"]').exists()).toBe(
      true
    );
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

  it('opens on the costs tab when the link asks for it', async () => {
    const wrapper = await mountPage('costs');

    expect(wrapper.find('[data-testid="costs-stub"]').exists()).toBe(true);
  });

  it.each([
    [{ settings: { enabled: false } }, 'CRM_AI_AGENTS.SETUP.DISABLED'],
    [
      { settings: { enabled: true, monthly_budget_cents: null } },
      'CRM_AI_AGENTS.SETUP.NO_BUDGET',
    ],
    [
      {
        settings: { enabled: true, monthly_budget_cents: 500 },
        provider_status: { configured: false },
      },
      'CRM_AI_AGENTS.SETUP.NO_KEY',
    ],
  ])(
    'warns and links to the costs tab when AI cannot run (%#)',
    async (data, text) => {
      CrmAiAPI.getSettings.mockResolvedValue({ data });
      const wrapper = await mountPage();
      const warning = wrapper.get('[data-testid="ai-setup-warning"]');

      expect(warning.text()).toContain(text);
      expect(warning.findComponent(RouterLinkStub).props('to')).toEqual({
        name: 'crm_ai_agents_index',
        params: {},
        query: { tab: 'costs' },
      });
    }
  );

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

  it('shows conversations with a person and gives one back to the AI', async () => {
    CrmAiAgentsAPI.resolveHandoff.mockResolvedValue({});
    const wrapper = await mountPage('handoffs');

    expect(wrapper.get('[data-testid="ai-tab-handoffs"]').text()).toContain(
      '(1)'
    );
    const row = wrapper.get('[data-testid="ai-handoff-row"]');

    expect(row.text()).toContain('#42');
    expect(row.text()).toContain('Maria');
    expect(row.text()).toContain('CRM_AI_AGENTS.REASONS.CUSTOMER_ASKED');
    expect(row.text()).toContain('Quer falar com vendas');

    await wrapper.get('[data-testid="ai-handoff-give-back"]').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.resolveHandoff).toHaveBeenCalledWith(11);
    expect(wrapper.find('[data-testid="ai-handoff-row"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ai-handoffs-empty"]').exists()).toBe(
      true
    );
  });

  it('shows a retry when loading fails', async () => {
    CrmAiAgentsAPI.get.mockRejectedValue(new Error('offline'));
    const wrapper = await mountPage();

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'CRM_AI_AGENTS.LOAD_ERROR'
    );
  });
});
