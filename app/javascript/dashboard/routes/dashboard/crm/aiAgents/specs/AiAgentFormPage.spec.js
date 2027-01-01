import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmAiToolsAPI from 'dashboard/api/crmAiTools';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import AiAgentFormPage from '../pages/AiAgentFormPage.vue';

const adminRole = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => adminRole.value) }) };
});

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
    'teams/getTeams': [{ id: 5, name: 'Suporte' }],
    'agents/getAgents': [{ id: 9, name: 'Ana' }],
    'labels/getConversationLabels': [{ id: 1, title: 'vip' }],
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
vi.mock('dashboard/api/crmFunnels', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmAiTools', () => ({ default: { get: vi.fn() } }));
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

const routeCheckbox = (wrapper, index) =>
  wrapper.findAll('[data-testid="ai-agent-route"]')[index].get('input');

const knowledgeCheckbox = (wrapper, index) =>
  wrapper
    .findAll('[data-testid="ai-agent-knowledge-entry"]')
    [index].get('input');

const luna = (overrides = {}) => ({
  id: 3,
  name: 'Luna',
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
  inboxes: [{ id: 8, name: 'Site', channel_type: 'Channel::WebWidget' }],
  inbox_ids: [8],
  capabilities: ['handoff'],
  handoff_team_id: null,
  handoff_assignee_id: null,
  handoff_message: null,
  hear_audio: false,
  see_images: false,
  read_pdfs: false,
  see_videos: false,
  ...overrides,
});

// Always answers and takes every new conversation.
const ALWAYS = {
  schedule: null,
  closed_on_holidays: false,
  out_of_hours_message: '',
  filters: {
    keywords: [],
    include_labels: [],
    exclude_labels: [],
    include_funnel_ids: [],
    exclude_funnel_ids: [],
  },
  consult_agent_ids: [],
  action_autonomy: 'ask',
  tool_choices: [],
  web_search: 'account',
  web_search_provider: null,
  voice_reply: 'off',
  voice_provider: null,
  voice_id: null,
  voice_speed: null,
  media_creation: 'off',
  image_model: null,
  video_model: null,
};

const lunaConfig = {
  name: 'Luna',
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
  hear_audio: false,
  see_images: false,
  read_pdfs: false,
  see_videos: false,
  ...ALWAYS,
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
    CrmAiToolsAPI.get.mockResolvedValue({ data: { payload: [], meta: {} } });
    CrmFunnelsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 7, name: 'Vendas' }] },
    });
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

  it('creates an agent with routes, handoff settings and the chosen actions, without inboxes', async () => {
    const wrapper = await mountPage();

    expect(mocks.dispatch).toHaveBeenCalledWith('teams/get');
    expect(mocks.dispatch).toHaveBeenCalledWith('agents/get');
    expect(find(wrapper, 'ai-agent-inboxes').exists()).toBe(false);
    expect(find(wrapper, 'ai-agent-no-inbox').exists()).toBe(false);
    await wrapper.get('[data-testid="ai-agent-name"]').setValue('  Luna ');
    expect(wrapper.find('[data-testid="ai-agent-enabled"]').exists()).toBe(
      false
    );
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
    await wrapper.get('[data-testid="ai-agent-team"]').setValue(5);
    await wrapper.get('[data-testid="ai-agent-assignee"]').setValue(9);
    await wrapper
      .get('[data-testid="ai-agent-handoff-message"]')
      .setValue('Um momento.');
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
      provider: 'openai',
      model: 'gpt-6-sol',
      routing_description: 'Recepção',
      route_agent_ids: [4],
      instructions: 'Seja breve.',
      knowledge_scope: 'selected',
      knowledge_item_ids: [21],
      knowledge_file_ids: [31],
      capabilities: ['handoff', 'open_case'],
      handoff_team_id: 5,
      handoff_assignee_id: 9,
      handoff_message: 'Um momento.',
      hear_audio: false,
      see_images: false,
      read_pdfs: false,
      see_videos: false,
      ...ALWAYS,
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
    expect(capabilities).toHaveLength(6);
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

  it('checks the name, provider and model before saving', async () => {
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
      name: 'settings_applications',
      hash: '#ai',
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
    expect(isDisabled(wrapper, 'ai-agent-publish')).toBe(true);
    expect(isDisabled(wrapper, 'ai-agent-save-draft')).toBe(true);
    expect(find(wrapper, 'ai-agent-discard').exists()).toBe(false);
    expect(find(wrapper, 'ai-agent-unsaved').exists()).toBe(false);

    await find(wrapper, 'ai-agent-instructions').setValue('Olá');
    expect(isDisabled(wrapper, 'ai-agent-publish')).toBe(false);
    expect(find(wrapper, 'ai-agent-unsaved').exists()).toBe(true);
  });

  it('publishes the form, showing server errors', async () => {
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
    expect(option('read_pdfs').element.checked).toBe(false);
    await option('hear_audio').setValue(true);
    await option('see_images').setValue(true);
    await option('read_pdfs').setValue(true);
    await option('see_videos').setValue(true);
    expect(refused('hear_audio').exists()).toBe(false);
    expect(refused('see_images').exists()).toBe(false);

    await find(wrapper, 'ai-agent-model').setValue('gpt-3.5-turbo');
    expect(refused('hear_audio').exists()).toBe(false);
    expect(refused('see_images').text()).toBe(
      'CRM_AI_AGENTS.MEDIA.PHOTO_REFUSED'
    );
    expect(refused('see_videos').text()).toBe(
      'CRM_AI_AGENTS.MEDIA.VIDEO_REFUSED'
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
      read_pdfs: true,
      see_videos: true,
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

  it('turns the agent off right away, keeping what was typed', async () => {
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
    expect(find(wrapper, 'ai-agent-instructions').element.value).toBe('Olá');
    expect(find(wrapper, 'ai-agent-unsaved').exists()).toBe(true);
  });

  it('only shows where the agent answers, with a link to each inbox', async () => {
    const wrapper = await openAgent();

    const links = wrapper.findAllComponents('[data-testid="ai-agent-inbox"]');
    expect(links).toHaveLength(1);
    expect(links[0].text()).toBe('Site');
    expect(links[0].props('to')).toMatchObject({
      name: 'settings_inbox_show',
      params: { inboxId: 8, tab: 'bot-configuration' },
    });
    expect(find(wrapper, 'ai-agent-no-inbox').exists()).toBe(false);
  });

  it('gives the next step while the agent answers nowhere', async () => {
    const wrapper = await openAgent({ inboxes: [], inbox_ids: [] });

    const step = find(wrapper, 'ai-agent-no-inbox');
    expect(step.text()).toContain('CRM_AI_AGENTS.FORM.CHOOSE_INBOX');
    expect(step.findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: 'settings_inbox_list',
    });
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

  it('saves the hours, the closed message and the entry filters', async () => {
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: { payload: [], meta: { time_zone: 'America/Manaus' } },
    });
    const wrapper = await openAgent();
    expect(find(wrapper, 'ai-agent-schedule-day').exists()).toBe(false);

    await find(wrapper, 'ai-agent-schedule-custom').setValue();
    const days = wrapper.findAll('[data-testid="ai-agent-schedule-day"]');
    expect(days).toHaveLength(7);
    expect(days[0].text()).toContain('CRM_AI_AGENTS.SCHEDULE.CLOSED');
    expect(
      wrapper.getComponent({ name: 'AiAgentSchedule' }).props('timeZone')
    ).toBe('America/Manaus');
    // Saturday opens at night and closes the next day.
    await days[6].get('input[type="checkbox"]').setValue(true);
    const saturday = wrapper.findAll(
      '[data-testid="ai-agent-schedule-day"]'
    )[6];
    await saturday
      .get('[data-testid="ai-agent-schedule-start"]')
      .setValue('22:00');
    await saturday
      .get('[data-testid="ai-agent-schedule-start"]')
      .trigger('change');
    await saturday
      .get('[data-testid="ai-agent-schedule-end"]')
      .setValue('02:00');
    await saturday
      .get('[data-testid="ai-agent-schedule-end"]')
      .trigger('change');
    expect(find(wrapper, 'ai-agent-schedule-note').text()).toBe(
      'CRM_AI_AGENTS.SCHEDULE.NEXT_DAY'
    );
    await find(wrapper, 'ai-agent-holidays').get('input').setValue(true);
    await find(wrapper, 'ai-agent-out-of-hours-message').setValue(
      ' Voltamos às 8h. '
    );

    await find(wrapper, 'ai-agent-keyword').setValue('Boleto');
    await find(wrapper, 'ai-agent-keyword').trigger('keydown.enter');
    const selects = wrapper.findAll('[data-testid="ai-agent-filter-select"]');
    await selects[1].setValue('0');
    await selects[1].trigger('change');
    await selects[2].setValue('0');
    await selects[2].trigger('change');
    expect(
      wrapper
        .findAll('[data-testid="ai-agent-filter-item"]')
        .map(item => item.text())
    ).toEqual(['boleto', 'vip', 'Vendas']);

    await find(wrapper, 'ai-agent-form').trigger('submit');
    await flushPromises();

    const shift = { start: '08:00', end: '18:00' };
    expect(CrmAiAgentsAPI.publish).toHaveBeenCalledWith('3', {
      ...lunaConfig,
      schedule: [
        {},
        shift,
        shift,
        shift,
        shift,
        shift,
        { start: '22:00', end: '02:00' },
      ],
      closed_on_holidays: true,
      out_of_hours_message: 'Voltamos às 8h.',
      filters: {
        ...ALWAYS.filters,
        keywords: ['boleto'],
        exclude_labels: ['vip'],
        include_funnel_ids: [7],
      },
    });
  });

  it('asks for an open day, and for a person when the agent creates reminders', async () => {
    const wrapper = await openAgent({
      schedule: [
        null,
        null,
        null,
        { start: '09:00', end: '12:00' },
        null,
        null,
        null,
      ],
      capabilities: ['handoff', 'create_reminder'],
    });

    expect(find(wrapper, 'ai-agent-reminder-no-person').exists()).toBe(true);
    await wrapper.get('[data-testid="ai-agent-assignee"]').setValue(9);
    expect(find(wrapper, 'ai-agent-reminder-no-person').exists()).toBe(false);

    await wrapper
      .findAll('[data-testid="ai-agent-schedule-day"]')[3]
      .get('input[type="checkbox"]')
      .setValue(false);
    expect(find(wrapper, 'ai-agent-schedule-empty').exists()).toBe(true);
    await find(wrapper, 'ai-agent-form').trigger('submit');
    expect(wrapper.get('[data-testid="ai-agent-error"]').text()).toBe(
      'CRM_AI_AGENTS.SCHEDULE.NO_DAY'
    );
    expect(CrmAiAgentsAPI.publish).not.toHaveBeenCalled();
  });

  it('saves which colleague it may ask, starting with none', async () => {
    CrmAiAgentsAPI.publish.mockResolvedValue({
      data: { payload: luna({ consult_agent_ids: [4] }) },
    });
    const wrapper = await openAgent();

    const colleagues = wrapper.findAll('[data-testid="ai-agent-consult"]');
    expect(colleagues).toHaveLength(1);
    expect(colleagues[0].get('input').element.checked).toBe(false);
    await colleagues[0].get('input').setValue(true);
    await find(wrapper, 'ai-agent-form').trigger('submit');
    await flushPromises();

    expect(CrmAiAgentsAPI.publish).toHaveBeenLastCalledWith('3', {
      ...lunaConfig,
      consult_agent_ids: [4],
    });
  });

  it('asks about the OK of the team only when an action can happen', async () => {
    CrmAiToolsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 2, name: 'Agenda', kind: 'http' }], meta: {} },
    });
    CrmAiAgentsAPI.publish.mockResolvedValue({
      data: { payload: luna() },
    });
    const reading = await openAgent({
      tool_choices: [{ tool_id: 2, mode: 'read' }],
    });
    expect(find(reading, 'ai-agent-autonomy').exists()).toBe(false);

    const wrapper = await openAgent({
      tool_choices: [{ tool_id: 2, mode: 'action' }],
    });
    const options = find(wrapper, 'ai-agent-autonomy').findAll('input');
    expect(options[0].element.checked).toBe(true);
    await options[1].setValue(true);
    await find(wrapper, 'ai-agent-form').trigger('submit');
    await flushPromises();

    expect(CrmAiAgentsAPI.publish).toHaveBeenLastCalledWith(
      '3',
      expect.objectContaining({ action_autonomy: 'auto' })
    );
  });
});
