import { mount } from '@vue/test-utils';
import AiAgentWebSearch from '../components/AiAgentWebSearch.vue';
import {
  buildConfig,
  emptyAgent,
  formFromAgent,
  webSearchState,
  withAgentDefaults,
} from '../helpers';
import { toolStepText } from '../tools';

const adminRole = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => adminRole.value) }) };
});

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) =>
      [key, ...Object.values(params || {})].filter(Boolean).join(' | '),
  }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));

// Fictional data only.
const service = (id, on = true) => ({
  id,
  reads_pages: id !== 'brave',
  key_present: on,
  enabled: on,
});
const aiSettings = ({
  settings = {},
  services = [service('tavily')],
} = {}) => ({
  settings: {
    web_search_allowed: true,
    web_search_default: false,
    web_search_provider: null,
    default_agent_provider: null,
    default_agent_model: null,
    ...settings,
  },
  provider_status: {
    providers: [
      { id: 'openai', key_present: true },
      { id: 'gemini', key_present: false },
    ],
  },
  web_search: { max_per_conversation_limit: 50, providers: services },
});

const mountField = (form, settings = aiSettings()) =>
  mount(AiAgentWebSearch, {
    props: { modelValue: form, aiSettings: settings },
    global: {
      stubs: {
        // The link says which tab of Configurações da IA it opens.
        'router-link': {
          props: ['to'],
          template:
            '<a :data-name="to.name" :data-tab="to.query?.tab"><slot /></a>',
        },
      },
    },
  });
const has = (wrapper, testId) =>
  wrapper.find(`[data-testid="${testId}"]`).exists();

describe('web search of one agent', () => {
  it('offers Sim, Não and the account default, saying what the default is now', () => {
    const wrapper = mountField({ ...emptyAgent() });
    const labels = wrapper
      .findAll('[role="radiogroup"] label')
      .map(label => label.text());
    expect(labels).toEqual([
      'CRM_AI_AGENTS.WEB_SEARCH.CHOICES.ACCOUNT_NOW | CRM_AI_AGENTS.WEB_SEARCH.DEFAULT_OFF',
      'CRM_AI_AGENTS.WEB_SEARCH.CHOICES.ON',
      'CRM_AI_AGENTS.WEB_SEARCH.CHOICES.OFF',
    ]);
    expect(
      wrapper.get('[data-testid="ai-agent-web-search-account"] input').element
        .checked
    ).toBe(true);
  });

  it('changes the choice and the service on the form', async () => {
    const form = { ...emptyAgent() };
    const wrapper = mountField(
      form,
      aiSettings({
        services: [
          service('tavily'),
          service('firecrawl'),
          service('exa', false),
        ],
      })
    );
    await wrapper
      .get('[data-testid="ai-agent-web-search-on"] input')
      .setValue();
    expect(wrapper.emitted('update:modelValue')).toBeUndefined();
    expect(form.web_search).toBe('on');

    const select = wrapper.get('[data-testid="ai-agent-web-search-provider"]');
    // The account choice, then only the services with a key on.
    expect(
      select.findAll('option').map(option => option.element.value)
    ).toEqual(['', 'tavily', 'firecrawl']);
    expect(select.find('option').text()).toBe(
      'CRM_AI_AGENTS.WEB_SEARCH.SERVICE_ACCOUNT_NAMED | Tavily'
    );
    await select.setValue('firecrawl');
    expect(form.web_search_provider).toBe('firecrawl');
  });

  it('hides the service when the agent does not search', () => {
    const wrapper = mountField({ ...emptyAgent(), web_search: 'off' });
    expect(has(wrapper, 'ai-agent-web-search-provider')).toBe(false);
    expect(has(wrapper, 'ai-agent-web-search-problem')).toBe(false);
  });

  it('keeps a chosen service that lost its key visible and marked', () => {
    const wrapper = mountField({
      ...emptyAgent(),
      web_search: 'on',
      web_search_provider: 'serpapi',
    });
    const option = wrapper
      .findAll('[data-testid="ai-agent-web-search-provider"] option')
      .find(item => item.element.value === 'serpapi');
    expect(option.element.disabled).toBe(true);
    expect(option.text()).toBe(
      'CRM_AI_AGENTS.WEB_SEARCH.SERVICE_OFF | SerpAPI'
    );
  });

  it('warns when the account turned web search off', () => {
    const wrapper = mountField(
      { ...emptyAgent(), web_search: 'on' },
      aiSettings({ settings: { web_search_allowed: false } })
    );
    expect(
      wrapper.get('[data-testid="ai-agent-web-search-problem"]').text()
    ).toContain('CRM_AI_AGENTS.WEB_SEARCH.ACCOUNT_OFF');
    expect(has(wrapper, 'ai-agent-web-search-link')).toBe(true);
    expect(
      wrapper.get('[data-testid="ai-agent-web-search-link"]').attributes()
    ).toMatchObject({
      'data-name': 'settings_ai',
      'data-tab': 'web',
    });
  });

  it('warns when no service has a key on', () => {
    const wrapper = mountField(
      { ...emptyAgent() },
      aiSettings({
        settings: { web_search_default: true },
        services: [service('tavily', false)],
      })
    );
    expect(
      wrapper.get('[data-testid="ai-agent-web-search-problem"]').text()
    ).toContain('CRM_AI_AGENTS.WEB_SEARCH.NO_SERVICE');
  });
});

describe('web search helpers of the agent', () => {
  it('goes into the configuration, with the account default when unknown', () => {
    expect(buildConfig(emptyAgent())).toMatchObject({
      web_search: 'account',
      web_search_provider: null,
    });
    expect(
      buildConfig({
        ...emptyAgent(),
        web_search: 'on',
        web_search_provider: 'tavily',
      })
    ).toMatchObject({ web_search: 'on', web_search_provider: 'tavily' });
    expect(buildConfig({ ...emptyAgent(), web_search: 'maybe' })).toMatchObject(
      { web_search: 'account' }
    );
    expect(
      formFromAgent({ web_search: 'off', web_search_provider: null })
    ).toMatchObject({ web_search: 'off', web_search_provider: '' });
  });

  it('says whether the agent searches and why not', () => {
    const form = choice => ({ ...emptyAgent(), web_search: choice });
    expect(webSearchState(form('account'), aiSettings())).toEqual({
      searches: false,
      problem: null,
    });
    expect(
      webSearchState(
        form('account'),
        aiSettings({ settings: { web_search_default: true } })
      )
    ).toEqual({ searches: true, problem: null });
    expect(webSearchState(form('on'), aiSettings())).toEqual({
      searches: true,
      problem: null,
    });
    expect(webSearchState(form('on'), aiSettings({ services: [] }))).toEqual({
      searches: false,
      problem: 'NO_SERVICE',
    });
    expect(webSearchState(form('off'), aiSettings())).toEqual({
      searches: false,
      problem: null,
    });
    expect(webSearchState(form('on'), null)).toEqual({
      searches: false,
      problem: null,
    });
  });

  it('starts a new agent with the default provider and model of the account', () => {
    const defaults = aiSettings({
      settings: {
        default_agent_provider: 'openai',
        default_agent_model: 'gpt-6-luna',
      },
    });
    expect(withAgentDefaults(emptyAgent(), defaults)).toMatchObject({
      provider: 'openai',
      model: 'gpt-6-luna',
    });
    // A provider already chosen is kept, and a default without key is ignored.
    expect(
      withAgentDefaults({ ...emptyAgent(), provider: 'gemini' }, defaults)
    ).toMatchObject({ provider: 'gemini', model: '' });
    const noKey = aiSettings({
      settings: { default_agent_provider: 'gemini', default_agent_model: 'g' },
    });
    expect(withAgentDefaults(emptyAgent(), noKey).provider).toBe('');
    expect(withAgentDefaults(emptyAgent(), null).provider).toBe('');
  });
});

describe('web search steps in the runs', () => {
  const t = (key, values) =>
    values ? `${key} ${JSON.stringify(values)}` : key;

  it('names the service, the short query and the time', () => {
    expect(
      toolStepText(t, {
        tool: 'web_search',
        web: true,
        provider: 'tavily',
        query: 'horario da farmacia',
        status: 'ok',
        latency_ms: 320,
      })
    ).toBe(
      'CRM_AI_TOOLS.RUN.WEB_SEARCH {"provider":"Tavily","query":"horario da farmacia"} (320 ms)'
    );
  });

  it('names the site of a page read, by the agent', () => {
    expect(
      toolStepText(t, {
        tool: 'read_web_page',
        web: true,
        agent: 'Luna',
        provider: 'firecrawl',
        query: 'exemplo.com',
        status: 'ok',
      })
    ).toBe(
      'CRM_AI_TOOLS.RUN.WEB_READ_BY {"agent":"Luna","provider":"Firecrawl","query":"exemplo.com"}'
    );
  });

  it('explains a failure and the limit', () => {
    expect(
      toolStepText(t, {
        tool: 'web_search',
        web: true,
        provider: 'brave',
        query: 'x',
        status: 'error',
        error_code: 'invalid_key',
        latency_ms: 10,
      })
    ).toBe(
      'CRM_AI_TOOLS.RUN.WEB_FAILED {"text":"CRM_AI_TOOLS.RUN.WEB_SEARCH {\\"provider\\":\\"Brave Search\\",\\"query\\":\\"x\\"}","reason":"CRM_AI.WEB_SEARCH.ERRORS.INVALID_KEY"} (10 ms)'
    );
    expect(
      toolStepText(t, { tool: 'web_search', web: true, status: 'limit' })
    ).toBe('CRM_AI_TOOLS.RUN.WEB_LIMIT');
  });
});
