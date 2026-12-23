import { mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import AgentDefaults from '../AgentDefaults.vue';
import WebSearchSettings from '../WebSearchSettings.vue';
import WebSearchKeyCard from '../WebSearchKeyCard.vue';
import { webSearchErrorLabel } from '../helpers';
import CrmAiAPI from 'dashboard/api/crmAi';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) =>
      [key, ...Object.values(params || {})].filter(Boolean).join(' | '),
    locale: { value: 'pt_BR' },
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAi', () => ({
  default: {
    updateSettings: vi.fn(),
    saveWebSearchKey: vi.fn(),
    testWebSearchConnection: vi.fn(),
    removeWebSearchKey: vi.fn(),
  },
}));

// Fictional data only: no real key is ever typed here, and no service is called.
const FAKE_KEY = 'tvly-ficticia-0000';
const service = (id, overrides = {}) => ({
  id,
  reads_pages: ['tavily', 'firecrawl', 'exa'].includes(id),
  key_present: false,
  key_hint: null,
  key_updated_at: null,
  enabled: false,
  ...overrides,
});
const withKey = (id, overrides = {}) =>
  service(id, {
    key_present: true,
    key_hint: '0000',
    key_updated_at: '2026-12-20T12:00:00Z',
    enabled: true,
    ...overrides,
  });
const webSearch = (providers = []) => ({
  max_per_conversation_limit: 50,
  providers: ['tavily', 'firecrawl', 'brave', 'exa', 'serpapi', 'serper'].map(
    id => providers.find(item => item.id === id) || service(id)
  ),
});
const SETTINGS = {
  web_search_allowed: true,
  web_search_default: false,
  web_search_max_per_conversation: 5,
  web_search_provider: null,
  web_search_fallback_provider: null,
};

const get = (wrapper, testId) => wrapper.get(`[data-testid="${testId}"]`);
const has = (wrapper, testId) =>
  wrapper.find(`[data-testid="${testId}"]`).exists();
const input = (wrapper, testId) =>
  wrapper.get(`input[data-testid="${testId}"]`);
const click = async (wrapper, testId) => {
  await get(wrapper, testId).trigger('click');
  await flushPromises();
};
const options = select =>
  select.findAll('option').map(option => ({
    value: option.element.value,
    disabled: option.element.disabled,
  }));

const mountSettings = (settings = {}, providers = []) =>
  mount(WebSearchSettings, {
    props: {
      settings: { ...SETTINGS, ...settings },
      webSearch: webSearch(providers),
    },
    global: {
      stubs: { Icon: true, Spinner: true, RouterLink: RouterLinkStub },
    },
  });
const mountCard = (provider, props = {}) =>
  mount(WebSearchKeyCard, {
    props: { provider, ...props },
    global: { stubs: { Icon: true, Spinner: true } },
  });

describe('web search of the account', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.updateSettings.mockResolvedValue({ data: { settings: {} } });
  });

  it('asks for a key while no service is on, and lists every service', () => {
    const wrapper = mountSettings();
    expect(get(wrapper, 'ai-web-search-status').attributes('data-status')).toBe(
      'no_key'
    );
    expect(
      wrapper.findAll('[data-testid="ai-web-search-keys"] h4')
    ).toHaveLength(6);
    expect(
      wrapper
        .findAll('[data-testid="ai-web-search-keys"] h4')
        .map(h => h.text())
    ).toEqual([
      'Tavily',
      'Firecrawl',
      'Brave Search',
      'Exa',
      'SerpAPI',
      'Serper.dev',
    ]);
    // Only the empty choice: no service has a key on.
    expect(options(get(wrapper, 'ai-web-search-main'))).toEqual([
      { value: '', disabled: false },
    ]);
  });

  it('only shows whether each service has a key, linking to Integrações', () => {
    const wrapper = mountSettings({ web_search_provider: 'serper' }, [
      withKey('serper'),
      withKey('exa', { enabled: false, key_hint: '1111' }),
    ]);
    // No key form here: keys are added, replaced and removed in Integrações.
    expect(wrapper.findAllComponents(WebSearchKeyCard)).toHaveLength(0);
    const keys = get(wrapper, 'ai-web-search-keys');
    expect(keys.findAll('input, button')).toHaveLength(0);
    const serper = get(keys, 'credential-status-serper');
    expect(serper.attributes('data-state')).toBe('configured');
    expect(get(serper, 'credential-status-text').text()).toBe(
      'INTEGRATION_SETTINGS.CREDENTIALS.NOTICE.CONFIGURED | 0000'
    );
    expect(get(serper, 'credential-status-tag').text()).toBe(
      'CRM_AI.WEB_SEARCH.MAIN_TAG'
    );
    // Serper.dev keeps its own page; the others open their card.
    expect(serper.findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: 'settings_integrations_serper',
    });
    const exa = get(keys, 'credential-status-exa');
    expect(exa.attributes('data-state')).toBe('off');
    expect(exa.findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: 'settings_integrations_credential',
      params: { group: 'web_search', service: 'exa' },
    });
    const tavily = get(keys, 'credential-status-tavily');
    expect(tavily.attributes('data-state')).toBe('missing');
    expect(get(tavily, 'credential-status-link').text()).toContain(
      'INTEGRATION_SETTINGS.CREDENTIALS.TAKE_ME'
    );
    expect(wrapper.html()).not.toContain(FAKE_KEY);
    // Serper stays a choice of main or reserve service.
    expect(
      options(get(wrapper, 'ai-web-search-main')).map(item => item.value)
    ).toEqual(['', 'serper']);
  });

  it('says which services are ready and tags the main and the reserve', () => {
    const wrapper = mountSettings(
      {
        web_search_provider: 'tavily',
        web_search_fallback_provider: 'firecrawl',
      },
      [withKey('tavily'), withKey('firecrawl')]
    );
    expect(get(wrapper, 'ai-web-search-status').text()).toBe(
      'CRM_AI.WEB_SEARCH.STATUS_READY | Tavily, Firecrawl'
    );
    expect(
      get(
        get(wrapper, 'credential-status-tavily'),
        'credential-status-tag'
      ).text()
    ).toBe('CRM_AI.WEB_SEARCH.MAIN_TAG');
    expect(
      get(
        get(wrapper, 'credential-status-firecrawl'),
        'credential-status-tag'
      ).text()
    ).toBe('CRM_AI.WEB_SEARCH.FALLBACK_TAG');
    // The reserve never offers the main one.
    expect(
      options(get(wrapper, 'ai-web-search-fallback')).map(item => item.value)
    ).toEqual(['', 'firecrawl']);
  });

  it('keeps a saved choice whose key was turned off visible, marked and not selectable', () => {
    const wrapper = mountSettings({ web_search_provider: 'exa' }, [
      withKey('exa', { enabled: false }),
      withKey('tavily'),
    ]);
    const main = get(wrapper, 'ai-web-search-main');
    expect(options(main)).toEqual([
      { value: '', disabled: false },
      { value: 'exa', disabled: true },
      { value: 'tavily', disabled: false },
    ]);
    expect(main.text()).toContain('CRM_AI.WEB_SEARCH.PROVIDER_OFF | Exa');
  });

  it('saves the switches, the limit and the services', async () => {
    const wrapper = mountSettings({}, [
      withKey('tavily'),
      withKey('firecrawl'),
    ]);
    await get(wrapper, 'ai-web-search-default').trigger('click');
    await get(wrapper, 'ai-web-search-main').setValue('firecrawl');
    await get(wrapper, 'ai-web-search-fallback').setValue('tavily');
    await input(wrapper, 'ai-web-search-max').setValue('8');
    await get(wrapper, 'ai-web-search-settings').trigger('submit');
    await flushPromises();

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      web_search_allowed: true,
      web_search_default: true,
      web_search_max_per_conversation: 8,
      web_search_provider: 'firecrawl',
      web_search_fallback_provider: 'tavily',
    });
    expect(alert).toHaveBeenCalledWith('CRM_AI.WEB_SEARCH.SAVED');
    expect(wrapper.emitted('updated')).toHaveLength(1);
  });

  it('clears the reserve when it becomes the main one', async () => {
    const wrapper = mountSettings(
      {
        web_search_provider: 'tavily',
        web_search_fallback_provider: 'firecrawl',
      },
      [withKey('tavily'), withKey('firecrawl')]
    );
    await get(wrapper, 'ai-web-search-main').setValue('firecrawl');
    expect(get(wrapper, 'ai-web-search-fallback').element.value).toBe('');
  });

  it('turns web search off for the whole account and hides the rest', async () => {
    const wrapper = mountSettings({}, [withKey('tavily')]);
    await get(wrapper, 'ai-web-search-allowed').trigger('click');
    expect(has(wrapper, 'ai-web-search-default')).toBe(false);
    expect(has(wrapper, 'ai-web-search-main')).toBe(false);
    await get(wrapper, 'ai-web-search-settings').trigger('submit');
    await flushPromises();
    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith(
      expect.objectContaining({ web_search_allowed: false })
    );

    const off = mountSettings({ web_search_allowed: false }, [
      withKey('tavily'),
    ]);
    expect(get(off, 'ai-web-search-status').attributes('data-status')).toBe(
      'off'
    );
  });

  it.each(['0', '51', '2.5', ''])(
    'refuses the limit "%s" without calling the server',
    async value => {
      const wrapper = mountSettings();
      await input(wrapper, 'ai-web-search-max').setValue(value);
      await get(wrapper, 'ai-web-search-settings').trigger('submit');
      expect(get(wrapper, 'ai-web-search-settings-error').text()).toBe(
        'CRM_AI.WEB_SEARCH.MAX_INVALID | 50'
      );
      expect(CrmAiAPI.updateSettings).not.toHaveBeenCalled();
    }
  );

  it('shows the server message when saving fails', async () => {
    CrmAiAPI.updateSettings.mockRejectedValue({
      response: { data: { message: 'Recusado' } },
    });
    const wrapper = mountSettings();
    await get(wrapper, 'ai-web-search-settings').trigger('submit');
    await flushPromises();
    expect(get(wrapper, 'ai-web-search-settings-error').text()).toBe(
      'Recusado'
    );
  });
});

describe('key card of one web search service', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('gives a clear error when testing with no key, and still never shows a key', async () => {
    CrmAiAPI.testWebSearchConnection.mockResolvedValue({
      data: { ok: false, error_code: 'no_key' },
    });
    const wrapper = mountCard(service('tavily'));
    await click(wrapper, 'ai-web-search-add');
    await click(wrapper, 'ai-web-search-test');

    expect(CrmAiAPI.testWebSearchConnection).toHaveBeenCalledWith('tavily', '');
    expect(get(wrapper, 'ai-web-search-test-result').text()).toBe(
      'CRM_AI.PROVIDER.TEST_FAILED | CRM_AI.WEB_SEARCH.ERRORS.NO_KEY'
    );
  });

  it('clears the failed test when the form is cancelled', async () => {
    CrmAiAPI.testWebSearchConnection.mockResolvedValue({
      data: { ok: false, error_code: 'no_key' },
    });
    const wrapper = mountCard(service('tavily'));
    await click(wrapper, 'ai-web-search-add');
    await click(wrapper, 'ai-web-search-test');
    expect(has(wrapper, 'ai-web-search-test-result')).toBe(true);

    await click(wrapper, 'ai-web-search-cancel');
    expect(has(wrapper, 'ai-web-search-test-result')).toBe(false);
  });

  it('asks for the key before saving, then saves it and forgets what was typed', async () => {
    CrmAiAPI.saveWebSearchKey.mockResolvedValue({ data: { ok: 1 } });
    const wrapper = mountCard(service('firecrawl'));
    await click(wrapper, 'ai-web-search-add');
    expect(input(wrapper, 'ai-web-search-key').attributes('type')).toBe(
      'password'
    );
    await get(wrapper, 'ai-web-search-form').trigger('submit');
    expect(get(wrapper, 'ai-web-search-error').text()).toBe(
      'CRM_AI.PROVIDER.NEED_KEY'
    );
    expect(CrmAiAPI.saveWebSearchKey).not.toHaveBeenCalled();

    await input(wrapper, 'ai-web-search-key').setValue(`  ${FAKE_KEY}  `);
    await get(wrapper, 'ai-web-search-form').trigger('submit');
    await flushPromises();

    expect(CrmAiAPI.saveWebSearchKey).toHaveBeenCalledWith('firecrawl', {
      api_key: FAKE_KEY,
    });
    expect(has(wrapper, 'ai-web-search-form')).toBe(false);
    expect(wrapper.emitted('updated')[0]).toEqual([{ ok: 1 }]);
  });

  it('tests the typed key before it is saved', async () => {
    CrmAiAPI.testWebSearchConnection.mockResolvedValue({ data: { ok: true } });
    const wrapper = mountCard(service('brave'));
    await click(wrapper, 'ai-web-search-add');
    await input(wrapper, 'ai-web-search-key').setValue(FAKE_KEY);
    await click(wrapper, 'ai-web-search-test');
    expect(CrmAiAPI.testWebSearchConnection).toHaveBeenCalledWith(
      'brave',
      FAKE_KEY
    );
    expect(get(wrapper, 'ai-web-search-test-result').text()).toBe(
      'CRM_AI.PROVIDER.TEST_OK'
    );
  });

  it.each([
    ['invalid_key', 'CRM_AI.WEB_SEARCH.ERRORS.INVALID_KEY'],
    ['no_credits', 'CRM_AI.WEB_SEARCH.ERRORS.NO_CREDITS'],
    ['timeout', 'CRM_AI.WEB_SEARCH.ERRORS.TIMEOUT'],
    ['something_new', 'CRM_AI.USAGE.ERROR_CODE.OTHER | something_new'],
  ])('explains the failure %s of the saved key', async (code, text) => {
    CrmAiAPI.testWebSearchConnection.mockResolvedValue({
      data: { ok: false, error_code: code },
    });
    const wrapper = mountCard(withKey('exa'));
    await click(wrapper, 'ai-web-search-test');
    expect(CrmAiAPI.testWebSearchConnection).toHaveBeenCalledWith('exa', '');
    expect(get(wrapper, 'ai-web-search-test-result').text()).toBe(
      `CRM_AI.PROVIDER.TEST_FAILED | ${text}`
    );
  });

  it('shows the searches of the month and saves the monthly limit of Serper', async () => {
    CrmAiAPI.saveWebSearchKey.mockResolvedValue({ data: { ok: 1 } });
    const wrapper = mountCard(
      withKey('serper', { searches_this_month: 12, monthly_limit: 12 })
    );
    expect(get(wrapper, 'ai-web-search-serper-note').text()).toBe(
      'CRM_AI.WEB_SEARCH.KEY.SERPER_NOTE'
    );
    expect(get(wrapper, 'ai-web-search-usage').text()).toContain(
      'CRM_AI.WEB_SEARCH.KEY.USAGE_OF | 12 | 12'
    );
    expect(get(wrapper, 'ai-web-search-usage').text()).toContain(
      'CRM_AI.WEB_SEARCH.KEY.LIMIT_REACHED'
    );

    await input(wrapper, 'ai-web-search-limit-input').setValue('2.5');
    await get(wrapper, 'ai-web-search-limit').trigger('submit');
    await flushPromises();
    expect(get(wrapper, 'ai-web-search-limit-error').text()).toBe(
      'CRM_AI.WEB_SEARCH.KEY.LIMIT_INVALID'
    );
    expect(CrmAiAPI.saveWebSearchKey).not.toHaveBeenCalled();

    await input(wrapper, 'ai-web-search-limit-input').setValue('300');
    await get(wrapper, 'ai-web-search-limit').trigger('submit');
    await flushPromises();
    expect(CrmAiAPI.saveWebSearchKey).toHaveBeenCalledWith('serper', {
      monthly_limit: 300,
    });
    expect(alert).toHaveBeenCalledWith('CRM_AI.WEB_SEARCH.KEY.LIMIT_SAVED');
    expect(wrapper.emitted('updated')[0][0]).toEqual({ ok: 1 });

    await input(wrapper, 'ai-web-search-limit-input').setValue('');
    await get(wrapper, 'ai-web-search-limit').trigger('submit');
    await flushPromises();
    expect(CrmAiAPI.saveWebSearchKey).toHaveBeenLastCalledWith('serper', {
      monthly_limit: '',
    });
  });

  it('has no limit form and no Serper note without a key', () => {
    const wrapper = mountCard(service('tavily'));
    expect(has(wrapper, 'ai-web-search-limit')).toBe(false);
    expect(has(wrapper, 'ai-web-search-serper-note')).toBe(false);
  });

  it('shows only the end of a saved key and turns the service on and off', async () => {
    CrmAiAPI.saveWebSearchKey.mockResolvedValue({ data: {} });
    const wrapper = mountCard(withKey('serpapi'));
    expect(get(wrapper, 'ai-web-search-saved-key').text()).toContain(
      'CRM_AI.PROVIDER.SAVED_KEY | 0000'
    );
    expect(wrapper.text()).toContain('CRM_AI.WEB_SEARCH.KEY.SEARCH_ONLY');
    await click(wrapper, 'ai-web-search-enabled');
    expect(CrmAiAPI.saveWebSearchKey).toHaveBeenCalledWith('serpapi', {
      enabled: false,
    });
    expect(alert).toHaveBeenCalledWith(
      'CRM_AI.WEB_SEARCH.KEY.TURNED_OFF | SerpAPI'
    );
  });

  it('removes a key only after a confirmation', async () => {
    CrmAiAPI.removeWebSearchKey.mockResolvedValue({ data: {} });
    const wrapper = mountCard(withKey('tavily'));
    await click(wrapper, 'ai-web-search-remove');
    expect(get(wrapper, 'ai-web-search-confirm-remove').text()).toContain(
      'CRM_AI.WEB_SEARCH.KEY.CONFIRM_REMOVE | Tavily'
    );
    expect(CrmAiAPI.removeWebSearchKey).not.toHaveBeenCalled();
    await click(wrapper, 'ai-web-search-remove-yes');
    expect(CrmAiAPI.removeWebSearchKey).toHaveBeenCalledWith('tavily');
    expect(wrapper.emitted('updated')).toHaveLength(1);
  });

  it('blocks new keys when encryption is not set up', () => {
    const wrapper = mountCard(service('tavily'), { encryptionMissing: true });
    expect(
      get(wrapper, 'ai-web-search-add').attributes('disabled')
    ).toBeDefined();
  });

  it('labels no code as nothing', () => {
    expect(webSearchErrorLabel(key => key, null)).toBe('');
  });
});

describe('defaults of the agents', () => {
  const PROVIDERS = [
    {
      id: 'openai',
      default_model: 'gpt-6-luna',
      models: ['gpt-6-luna'],
      key_present: true,
    },
    { id: 'gemini', default_model: 'g', models: ['g'], key_present: false },
  ];
  const mountDefaults = (settings = {}, providers = PROVIDERS) =>
    mount(AgentDefaults, {
      props: { settings, providers },
      global: { stubs: { Icon: true, Spinner: true } },
    });

  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.updateSettings.mockResolvedValue({ data: { settings: {} } });
  });

  it('saves the provider, the model, the language and the tone', async () => {
    const wrapper = mountDefaults();
    expect(get(wrapper, 'ai-agent-defaults-tone').element.value).toBe('polite');
    await get(wrapper, 'ai-agent-defaults-provider').setValue('openai');
    await flushPromises();
    const model = wrapper.get('[data-testid="ai-agent-defaults-model"]');
    await model.setValue('gpt-6-luna');
    await get(wrapper, 'ai-agent-defaults-language').setValue('pt-BR');
    await get(wrapper, 'ai-agent-defaults-tone').setValue('friendly');
    await get(wrapper, 'ai-agent-defaults').trigger('submit');
    await flushPromises();

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      default_agent_provider: 'openai',
      default_agent_model: 'gpt-6-luna',
      agent_language: 'pt-BR',
      agent_tone: 'friendly',
    });
    expect(alert).toHaveBeenCalledWith('CRM_AI.AGENT_DEFAULTS.SAVED');
  });

  it('sends nothing chosen as null: the customer language and a polite tone', async () => {
    const wrapper = mountDefaults({
      agent_language: 'es',
      agent_tone: 'casual',
    });
    await get(wrapper, 'ai-agent-defaults-language').setValue('');
    await get(wrapper, 'ai-agent-defaults-tone').setValue('polite');
    await get(wrapper, 'ai-agent-defaults').trigger('submit');
    await flushPromises();
    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      default_agent_provider: null,
      default_agent_model: null,
      agent_language: null,
      agent_tone: null,
    });
  });

  it('asks for a key before a default provider can be chosen', () => {
    const wrapper = mountDefaults({}, [{ ...PROVIDERS[1] }]);
    expect(has(wrapper, 'ai-agent-defaults-no-key')).toBe(true);
    expect(has(wrapper, 'ai-agent-defaults-provider')).toBe(false);
  });
});
