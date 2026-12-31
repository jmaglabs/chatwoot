import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmCommentAgentAPI from 'dashboard/api/crmCommentAgent';
import AiAgentsIndexPage from '../pages/AiAgentsIndexPage.vue';

const adminRole = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => adminRole.value) }) };
});

const social = vi.hoisted(() => ({ value: false }));
vi.mock('dashboard/composables/useSocialAccess', async () => {
  const { computed } = await import('vue');
  return {
    useSocialAccess: () => ({
      hasSocialInbox: computed(() => social.value),
    }),
  };
});
vi.mock('dashboard/api/crmCommentAgent', () => ({
  default: { show: vi.fn(), save: vi.fn() },
}));

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({
  useRouter: () => ({ push: mocks.push }),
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
    update: vi.fn(),
    delete: vi.fn(),
  },
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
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
  enabled: true,
  has_draft: false,
  provider: 'openai',
  model: 'gpt-6-sol',
  provider_ready: true,
  inbox_ids: [7],
  routes: [{ id: 4, name: 'Sol' }],
  inboxes: [{ id: 7, name: 'Site', channel_type: 'Channel::WebWidget' }],
  ...overrides,
});

const readySettings = {
  settings: { enabled: true, monthly_budget_cents: null },
  provider_status: { configured: true },
};

const mountPage = async () => {
  const wrapper = mount(AiAgentsIndexPage, {
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

describe('AI agents list', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    adminRole.value = true;
    social.value = false;
    CrmCommentAgentAPI.show.mockResolvedValue({
      data: { payload: { enabled: false } },
    });
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: {
        payload: [
          agent(),
          agent({
            id: 4,
            name: 'Sol',
            routers: [{ id: 2, name: 'Recepção' }],
            provider: null,
            model: null,
            provider_ready: false,
            inboxes: [],
            routes: [],
          }),
        ],
      },
    });
    CrmAiAPI.getSettings.mockResolvedValue({ data: readySettings });
  });

  it('lists agents with inboxes, routers and routes, and no setup warning when AI is ready', async () => {
    const wrapper = await mountPage();
    const rows = wrapper.findAll('[data-testid="ai-agent-row"]');

    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('Luna');
    expect(rows[0].text()).toContain('Site (Website)');
    expect(rows[0].get('[data-testid="ai-agent-routes"]').exists()).toBe(true);
    expect(rows[0].get('[data-testid="ai-agent-model"]').text()).toBe(
      'OpenAI · gpt-6-sol'
    );
    expect(rows[0].find('[data-testid="ai-agent-without-key"]').exists()).toBe(
      false
    );
    expect(rows[1].get('[data-testid="ai-agent-without-key"]').text()).toBe(
      'CRM_AI_AGENTS.LIST.WITHOUT_PROVIDER'
    );
    expect(rows[1].get('[data-testid="ai-agent-model"]').text()).toBe(
      'CRM_AI_AGENTS.LIST.NO_MODEL'
    );
    expect(rows[1].text()).toContain('CRM_AI_AGENTS.LIST.ROUTERS');
    expect(rows[1].text()).not.toContain('CRM_AI_AGENTS.LIST.NO_INBOXES');
    expect(rows[1].find('[data-testid="ai-agent-routes"]').exists()).toBe(
      false
    );
    expect(rows[0].text()).not.toContain('CRM_AI_AGENTS.LIST.ON');
    expect(wrapper.find('[data-testid="ai-setup-warning"]').exists()).toBe(
      false
    );
  });

  it('offers the comment agent to who has comments, born off', async () => {
    let wrapper = await mountPage();
    expect(wrapper.find('[data-testid="comment-agent-card"]').exists()).toBe(
      false
    );
    expect(CrmCommentAgentAPI.show).not.toHaveBeenCalled();

    social.value = true;
    wrapper = await mountPage();
    const card = () => wrapper.find('[data-testid="comment-agent-card"]');
    expect(card().find('[data-testid="comment-agent-off"]').exists()).toBe(
      true
    );
    CrmCommentAgentAPI.save.mockResolvedValue({
      data: { payload: { enabled: true } },
    });
    await card().find('[data-testid="comment-agent-enabled"]').trigger('click');
    await flushPromises();
    expect(CrmCommentAgentAPI.save).toHaveBeenCalledWith({ enabled: true });
    expect(card().find('[data-testid="comment-agent-off"]').exists()).toBe(
      false
    );
    await card().find('[data-testid="comment-agent-open"]').trigger('click');
    expect(mocks.push).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'crm_ai_comment_agent' })
    );
  });

  it('turns an agent off in the list and marks it, with the drafts', async () => {
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: { payload: [agent({ has_draft: true })] },
    });
    CrmAiAgentsAPI.update.mockResolvedValue({
      data: { payload: agent({ enabled: false }) },
    });
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="ai-agent-off"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ai-agent-draft"]').exists()).toBe(true);

    await wrapper.get('[data-testid="ai-agent-enabled"]').trigger('click');
    await flushPromises();
    expect(CrmAiAgentsAPI.update).toHaveBeenCalledWith(3, { enabled: false });
    expect(mocks.push).not.toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.STATUS.TURNED_OFF');
    expect(wrapper.find('[data-testid="ai-agent-off"]').exists()).toBe(true);
  });

  it('says which external AI left a draft, and points to where their accesses are', async () => {
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: {
        payload: [
          agent({ has_draft: true, draft_by_mcp: 'Claude' }),
          agent({ id: 4, has_draft: true, draft_by_mcp: null }),
        ],
      },
    });
    const wrapper = await mountPage();

    expect(
      wrapper
        .findAll('[data-testid="ai-agent-draft"]')
        .map(badge => badge.text())
    ).toEqual(['CRM_AI_AGENTS.MCP.DRAFT_BY', 'CRM_AI_AGENTS.STATUS.DRAFT']);
    // The accesses moved to Settings > Integrations > API e MCP: one line.
    expect(wrapper.find('[data-testid="ai-mcp-access"]').exists()).toBe(false);
    const hint = wrapper.find('[data-testid="ai-mcp-hint"]');
    expect(hint.text()).toContain('CRM_AI_AGENTS.MCP.MOVED_HINT');
    expect(hint.findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: 'settings_integrations_api_mcp',
    });
  });

  it('says why an agent was not turned on', async () => {
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: { payload: [agent({ enabled: false })] },
    });
    CrmAiAgentsAPI.update.mockRejectedValue({
      response: { data: { message: 'Essa caixa já tem uma recepção.' } },
    });
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="ai-agent-enabled"]').trigger('click');
    await flushPromises();
    expect(mocks.alert).toHaveBeenCalledWith('Essa caixa já tem uma recepção.');
    expect(wrapper.find('[data-testid="ai-agent-off"]').exists()).toBe(true);
  });

  it('marks an agent whose provider has no key, keeping its provider on screen', async () => {
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: { payload: [agent({ provider_ready: false })] },
    });
    const wrapper = await mountPage();

    expect(wrapper.get('[data-testid="ai-agent-without-key"]').text()).toBe(
      'CRM_AI_AGENTS.LIST.PROVIDER_WITHOUT_KEY'
    );
    expect(wrapper.get('[data-testid="ai-agent-model"]').text()).toBe(
      'OpenAI · gpt-6-sol'
    );
  });

  it('has no tabs: the knowledge base and the costs are other pages', async () => {
    const wrapper = await mountPage();

    expect(wrapper.find('nav').exists()).toBe(false);
    expect(wrapper.findAll('[data-testid="ai-agent-new"]')).toHaveLength(1);
  });

  it('asks for the account API key and links to the AI keys in Integrações', async () => {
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
    expect(warning.findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: 'settings_applications',
      hash: '#ai',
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

    await wrapper
      .get('[data-testid="ai-agent-row"] button:not([role=switch])')
      .trigger('click');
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

  it('hides the setup and MCP links from a role that only manages agents', async () => {
    adminRole.value = false;
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: { payload: [agent({ has_draft: true, draft_by_mcp: 'Claude' })] },
    });
    const wrapper = await mountPage();

    expect(wrapper.findAll('[data-testid="ai-agent-row"]')).toHaveLength(1);
    expect(wrapper.find('[data-testid="ai-agent-setup"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ai-mcp-hint"]').exists()).toBe(false);
  });

  it('opens the Configuração inicial again', async () => {
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="ai-agent-setup"]').trigger('click');

    expect(mocks.push).toHaveBeenLastCalledWith({
      name: 'crm_setup',
      params: undefined,
      query: undefined,
    });
  });

  it('points an account with no agent to the full guide', async () => {
    CrmAiAgentsAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="ai-agents-empty"]').exists()).toBe(true);
    await wrapper.get('[data-testid="ai-agents-guide"]').trigger('click');

    expect(mocks.push).toHaveBeenLastCalledWith({
      name: 'crm_setup_guide',
      params: undefined,
      query: undefined,
    });
  });

  it('hides the guide link once the account has agents', async () => {
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="ai-agents-guide"]').exists()).toBe(
      false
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
