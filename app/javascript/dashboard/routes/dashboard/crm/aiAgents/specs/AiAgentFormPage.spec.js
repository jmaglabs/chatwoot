import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import AiAgentFormPage from '../pages/AiAgentFormPage.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  replace: vi.fn(),
  dispatch: vi.fn(),
  params: {},
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({
  useRouter: () => ({
    push: mocks.push,
    replace: mocks.replace,
    resolve: () => ({ href: '/app/accounts/1/ai-knowledge' }),
  }),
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
  default: {
    get: vi.fn(),
    show: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    saveDraft: vi.fn(),
    publish: vi.fn(),
    discardDraft: vi.fn(),
    test: vi.fn(),
    getVersions: vi.fn(),
  },
}));
vi.mock('dashboard/api/crmKnowledgeItems', () => ({
  default: { get: vi.fn() },
}));
vi.mock('dashboard/api/crmKnowledgeFiles', () => ({
  default: { get: vi.fn() },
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

const knowledgeCheckbox = (wrapper, index) =>
  wrapper
    .findAll('[data-testid="ai-agent-knowledge-entry"]')
    [index].get('input');

const luna = (overrides = {}) => ({
  id: 3,
  name: 'Luna',
  role: 'specialist',
  enabled: true,
  published_version: 2,
  has_draft: false,
  draft: null,
  provider: 'openai',
  model: 'gpt-6-luna',
  routing_description: 'Vendas',
  route_agent_ids: [4],
  instructions: 'Oi',
  knowledge_scope: 'all',
  knowledge_item_ids: [],
  knowledge_file_ids: [],
  inbox_ids: [8],
  capabilities: ['handoff'],
  handoff_team_id: null,
  handoff_assignee_id: null,
  handoff_message: null,
  max_replies_per_conversation: 20,
  hear_audio: false,
  see_images: false,
  ...overrides,
});

const lunaConfig = {
  name: 'Luna',
  role: 'specialist',
  provider: 'openai',
  model: 'gpt-6-luna',
  routing_description: 'Vendas',
  route_agent_ids: [4],
  instructions: 'Oi',
  knowledge_scope: 'all',
  knowledge_item_ids: [],
  knowledge_file_ids: [],
  capabilities: ['handoff'],
  handoff_team_id: null,
  handoff_assignee_id: null,
  handoff_message: '',
  max_replies_per_conversation: 20,
  hear_audio: false,
  see_images: false,
};

const openAgent = async (overrides = {}) => {
  mocks.params = { agentId: '3' };
  CrmAiAgentsAPI.show.mockResolvedValue({
    data: { payload: luna(overrides) },
  });
  return mountPage();
};

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const isDisabled = (wrapper, id) =>
  find(wrapper, id).attributes('disabled') !== undefined;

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
    CrmKnowledgeItemsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 21, title: 'Horários', active: true }] },
    });
    CrmKnowledgeFilesAPI.get.mockResolvedValue({
      data: {
        payload: [
          {
            id: 31,
            name: 'Tabela.pdf',
            kind: 'pdf',
            status: 'ready',
            active: true,
          },
        ],
      },
    });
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
      .get('[data-testid="ai-agent-knowledge-selected"] input')
      .setValue();
    await knowledgeCheckbox(wrapper, 0).setValue(true);
    await knowledgeCheckbox(wrapper, 1).setValue(true);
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

    // Born off: it is tested before any customer talks to it.
    expect(CrmAiAgentsAPI.create).toHaveBeenCalledWith({
      enabled: false,
      name: 'Luna',
      role: 'triage',
      provider: 'openai',
      model: 'gpt-6-sol',
      routing_description: 'Recepção',
      route_agent_ids: [4],
      instructions: 'Seja breve.',
      knowledge_scope: 'selected',
      knowledge_item_ids: [21],
      knowledge_file_ids: [31],
      inbox_ids: [7],
      capabilities: ['handoff', 'open_case'],
      handoff_team_id: 5,
      handoff_assignee_id: 9,
      handoff_message: 'Um momento.',
      max_replies_per_conversation: 15,
      hear_audio: false,
      see_images: false,
    });
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.FORM.CREATED');
    expect(mocks.replace).toHaveBeenCalledWith({
      name: 'crm_ai_agents_edit',
      params: { agentId: 1 },
      query: undefined,
    });
  });

  it('starts every action off except handoff', async () => {
    const wrapper = await mountPage();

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

  it('asks to choose from the knowledge base, and keeps the ticks aside when the agent reads it all', async () => {
    CrmAiAgentsAPI.publish.mockResolvedValue({ data: { payload: luna() } });
    const wrapper = await openAgent();

    await find(wrapper, 'ai-agent-knowledge-selected').get('input').setValue();
    await find(wrapper, 'ai-agent-form').trigger('submit');
    expect(find(wrapper, 'ai-agent-error').text()).toBe(
      'CRM_AI_AGENTS.KNOWLEDGE.REQUIRED'
    );
    expect(CrmAiAgentsAPI.publish).not.toHaveBeenCalled();

    await knowledgeCheckbox(wrapper, 0).setValue(true);
    await find(wrapper, 'ai-agent-knowledge-all').get('input').setValue();
    expect(find(wrapper, 'ai-agent-unsaved').exists()).toBe(false);
    await find(wrapper, 'ai-agent-knowledge-selected').get('input').setValue();
    expect(knowledgeCheckbox(wrapper, 0).element.checked).toBe(true);
    await find(wrapper, 'ai-agent-form').trigger('submit');
    await flushPromises();
    expect(CrmAiAgentsAPI.publish).toHaveBeenCalledWith('3', {
      ...lunaConfig,
      knowledge_scope: 'selected',
      knowledge_item_ids: [21],
    });
  });

  it('warns when everything chosen for the published agent was deleted', async () => {
    const wrapper = await openAgent({ knowledge_scope: 'selected' });
    expect(find(wrapper, 'ai-agent-knowledge-lost').text()).toBe(
      'CRM_AI_AGENTS.KNOWLEDGE.LOST'
    );
    expect(find(await openAgent(), 'ai-agent-knowledge-lost').exists()).toBe(
      false
    );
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

  it('says the provider has no key, and still publishes the other fields', async () => {
    CrmAiAgentsAPI.publish.mockResolvedValue({ data: { payload: luna() } });
    const wrapper = await openAgent({
      provider: 'gemini',
      model: 'gemini-3.5-flash',
    });

    expect(find(wrapper, 'ai-agent-provider-without-key').text()).toBe(
      'CRM_AI_AGENTS.FORM.PROVIDER_WITHOUT_KEY'
    );
    await find(wrapper, 'ai-agent-name').setValue('Lua');
    await find(wrapper, 'ai-agent-form').trigger('submit');
    await flushPromises();

    expect(CrmAiAgentsAPI.publish).toHaveBeenCalledWith('3', {
      ...lunaConfig,
      name: 'Lua',
      provider: 'gemini',
      model: 'gemini-3.5-flash',
    });
  });

  it('opens what is published, with nothing to publish until something changes', async () => {
    const wrapper = await openAgent();

    expect(CrmAiAgentsAPI.show).toHaveBeenCalledWith('3');
    expect(find(wrapper, 'ai-agent-name').element.value).toBe('Luna');
    // The agent itself is not offered as a route target.
    expect(wrapper.findAll('[data-testid="ai-agent-route"]')).toHaveLength(1);
    expect(routeCheckbox(wrapper, 0).element.checked).toBe(true);
    // Sorted by name: Site (8) comes first.
    expect(inboxCheckbox(wrapper, 0).element.checked).toBe(true);
    expect(inboxCheckbox(wrapper, 1).element.checked).toBe(false);
    expect(isDisabled(wrapper, 'ai-agent-publish')).toBe(true);
    expect(isDisabled(wrapper, 'ai-agent-save-draft')).toBe(true);
    expect(find(wrapper, 'ai-agent-discard').exists()).toBe(false);
    expect(find(wrapper, 'ai-agent-unsaved').exists()).toBe(false);

    await find(wrapper, 'ai-agent-instructions').setValue('Olá');
    expect(isDisabled(wrapper, 'ai-agent-publish')).toBe(false);
    expect(find(wrapper, 'ai-agent-unsaved').exists()).toBe(true);
  });

  it('publishes the form without its inboxes, showing server errors', async () => {
    CrmAiAgentsAPI.publish.mockRejectedValueOnce({
      response: { data: { message: 'O nome já está em uso.' } },
    });
    const wrapper = await openAgent();
    await find(wrapper, 'ai-agent-instructions').setValue('Olá');

    await find(wrapper, 'ai-agent-form').trigger('submit');
    await flushPromises();
    expect(find(wrapper, 'ai-agent-error').text()).toBe(
      'O nome já está em uso.'
    );
    expect(find(wrapper, 'ai-agent-instructions').element.value).toBe('Olá');

    CrmAiAgentsAPI.publish.mockResolvedValueOnce({
      data: { payload: luna({ instructions: 'Olá', published_version: 3 }) },
    });
    await find(wrapper, 'ai-agent-form').trigger('submit');
    await flushPromises();
    expect(CrmAiAgentsAPI.publish).toHaveBeenLastCalledWith('3', {
      ...lunaConfig,
      instructions: 'Olá',
    });
    expect(CrmAiAgentsAPI.update).not.toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.DRAFT.PUBLISHED');
    expect(find(wrapper, 'ai-agent-unsaved').exists()).toBe(false);
  });

  it('turns on audios and photos, and says when the provider or model refuses them', async () => {
    withProviders([
      {
        ...provider('openai', ['gpt-6-luna', 'gpt-3.5-turbo']),
        takes_audio: true,
        models_without_audio: [],
        models_without_images: ['gpt-3.5-turbo'],
      },
      {
        ...provider('anthropic', ['claude-sonnet-5']),
        takes_audio: false,
        models_without_audio: [],
        models_without_images: [],
      },
    ]);
    const wrapper = await openAgent();
    const option = field => find(wrapper, `ai-agent-${field}`).get('input');
    const refused = field => find(wrapper, `ai-agent-${field}-refused`);

    expect(option('hear_audio').element.checked).toBe(false);
    expect(option('see_images').element.checked).toBe(false);
    await option('hear_audio').setValue(true);
    await option('see_images').setValue(true);
    expect(refused('hear_audio').exists()).toBe(false);
    expect(refused('see_images').exists()).toBe(false);

    await find(wrapper, 'ai-agent-model').setValue('gpt-3.5-turbo');
    expect(refused('hear_audio').exists()).toBe(false);
    expect(refused('see_images').text()).toBe(
      'CRM_AI_AGENTS.MEDIA.PHOTO_REFUSED'
    );

    await find(wrapper, 'ai-agent-provider').setValue('anthropic');
    await find(wrapper, 'ai-agent-model').setValue('claude-sonnet-5');
    expect(refused('hear_audio').text()).toBe(
      'CRM_AI_AGENTS.MEDIA.AUDIO_REFUSED'
    );
    expect(refused('see_images').exists()).toBe(false);

    CrmAiAgentsAPI.saveDraft.mockResolvedValue({ data: { payload: luna() } });
    await find(wrapper, 'ai-agent-save-draft').trigger('click');
    await flushPromises();
    expect(CrmAiAgentsAPI.saveDraft.mock.lastCall[1]).toMatchObject({
      provider: 'anthropic',
      hear_audio: true,
      see_images: true,
    });
  });

  it('keeps a draft apart from what customers get, and discards it after a confirmation', async () => {
    const wrapper = await openAgent();
    const config = { ...lunaConfig, instructions: 'Rascunho' };
    CrmAiAgentsAPI.saveDraft.mockResolvedValue({
      data: {
        payload: luna({
          has_draft: true,
          draft: {
            config,
            saved_at: '2026-12-18T12:00:00Z',
            saved_by: 'Ana',
            outdated: true,
          },
        }),
      },
    });
    CrmAiAgentsAPI.discardDraft.mockResolvedValue({
      data: { payload: luna() },
    });

    await find(wrapper, 'ai-agent-instructions').setValue('Rascunho');
    await find(wrapper, 'ai-agent-save-draft').trigger('click');
    await flushPromises();
    expect(CrmAiAgentsAPI.saveDraft).toHaveBeenCalledWith('3', config);
    expect(find(wrapper, 'ai-agent-draft-info').text()).toContain(
      'CRM_AI_AGENTS.DRAFT.INFO_BY'
    );
    expect(find(wrapper, 'ai-agent-draft-outdated').exists()).toBe(true);
    expect(find(wrapper, 'ai-agent-instructions').element.value).toBe(
      'Rascunho'
    );
    // A saved draft can be published as it is.
    expect(isDisabled(wrapper, 'ai-agent-publish')).toBe(false);

    await find(wrapper, 'ai-agent-discard').trigger('click');
    expect(CrmAiAgentsAPI.discardDraft).not.toHaveBeenCalled();
    await find(wrapper, 'ai-agent-confirm-discard').trigger('click');
    await flushPromises();
    expect(CrmAiAgentsAPI.discardDraft).toHaveBeenCalledWith('3');
    expect(find(wrapper, 'ai-agent-instructions').element.value).toBe('Oi');
    expect(find(wrapper, 'ai-agent-draft-info').exists()).toBe(false);
  });

  it('says a draft is of an external AI and what it changes', async () => {
    CrmAiAgentsAPI.show.mockResolvedValue({
      data: {
        payload: luna({
          has_draft: true,
          draft_by_mcp: 'Claude',
          draft: {
            config: { ...lunaConfig, instructions: 'Da IA' },
            saved_at: '2026-12-18T12:00:00Z',
            saved_by: null,
            saved_by_mcp: 'Claude',
            outdated: false,
          },
        }),
      },
    });
    mocks.params = { agentId: '3' };
    const wrapper = await mountPage();

    expect(find(wrapper, 'ai-agent-draft').text()).toBe(
      'CRM_AI_AGENTS.MCP.DRAFT_BY'
    );
    expect(find(wrapper, 'ai-agent-draft-info').text()).toBe(
      'CRM_AI_AGENTS.MCP.DRAFT_INFO'
    );
    expect(find(wrapper, 'ai-agent-changed-fields').text()).toBe(
      'CRM_AI_AGENTS.CHANGES.FIELDS'
    );
  });

  it('turns the agent off and changes inboxes right away, keeping what was typed', async () => {
    const wrapper = await openAgent();
    await find(wrapper, 'ai-agent-instructions').setValue('Olá');

    CrmAiAgentsAPI.update.mockResolvedValueOnce({
      data: { payload: luna({ enabled: false }) },
    });
    await find(wrapper, 'ai-agent-enabled').trigger('click');
    await flushPromises();
    expect(CrmAiAgentsAPI.update).toHaveBeenCalledWith('3', { enabled: false });
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.STATUS.TURNED_OFF');
    expect(find(wrapper, 'ai-agent-status').text()).toContain(
      'CRM_AI_AGENTS.STATUS.OFF_HELP'
    );

    CrmAiAgentsAPI.update.mockResolvedValueOnce({
      data: { payload: luna({ enabled: false, inbox_ids: [8, 7] }) },
    });
    await inboxCheckbox(wrapper, 1).setValue(true);
    await flushPromises();
    expect(CrmAiAgentsAPI.update).toHaveBeenLastCalledWith('3', {
      inbox_ids: [8, 7],
    });
    expect(inboxCheckbox(wrapper, 1).element.checked).toBe(true);
    expect(find(wrapper, 'ai-agent-instructions').element.value).toBe('Olá');
    expect(find(wrapper, 'ai-agent-unsaved').exists()).toBe(true);
  });

  it('draws the inbox as it was when the change is refused', async () => {
    CrmAiAgentsAPI.update.mockRejectedValueOnce({
      response: { data: { message: 'Essa caixa já tem uma recepção.' } },
    });
    const wrapper = await openAgent();

    await inboxCheckbox(wrapper, 1).setValue(true);
    await flushPromises();
    expect(find(wrapper, 'ai-agent-error').text()).toBe(
      'Essa caixa já tem uma recepção.'
    );
    expect(inboxCheckbox(wrapper, 1).element.checked).toBe(false);
  });

  it('tests what is on the form and keeps the conversation between tabs', async () => {
    const wrapper = await openAgent();
    await find(wrapper, 'ai-agent-instructions').setValue('Olá');
    const test = wrapper.getComponent({ name: 'AiAgentTest' });

    expect(test.props('config').instructions).toBe('Olá');
    expect(test.props('isPublished')).toBe(false);
    expect(wrapper.findComponent({ name: 'AiAgentVersions' }).exists()).toBe(
      false
    );

    CrmAiAgentsAPI.getVersions.mockResolvedValue({ data: { payload: [] } });
    wrapper
      .getComponent({ name: 'TabBar' })
      .vm.$emit('tabChanged', { label: 'CRM_AI_AGENTS.TABS.VERSIONS' });
    await flushPromises();
    expect(
      wrapper.getComponent({ name: 'AiAgentVersions' }).props('hasChanges')
    ).toBe(true);
    expect(wrapper.findComponent({ name: 'AiAgentTest' }).exists()).toBe(true);
  });
});
