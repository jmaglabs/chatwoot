import { mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import Credential from '../Credential.vue';
import CrmAiAPI from 'dashboard/api/crmAi';

const { alert, adsOn } = vi.hoisted(() => ({
  alert: vi.fn(),
  adsOn: { value: true },
}));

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
    isModuleOn: () => adsOn.value,
  }),
}));
vi.mock('../MetaTokenCard.vue', () => ({
  default: { name: 'MetaTokenCard', template: '<section class="meta-card" />' },
}));
vi.mock('../GoogleLoginCard.vue', () => ({
  default: {
    name: 'GoogleLoginCard',
    template: '<section class="google-card" />',
  },
}));
vi.mock('dashboard/api/crmAi', () => ({
  default: {
    getSettings: vi.fn(),
    saveKey: vi.fn(),
    testConnection: vi.fn(),
    removeKey: vi.fn(),
    saveVoiceKey: vi.fn(),
    testVoiceConnection: vi.fn(),
    removeVoiceKey: vi.fn(),
    saveWebSearchKey: vi.fn(),
    testWebSearchConnection: vi.fn(),
    removeWebSearchKey: vi.fn(),
  },
}));
vi.mock('../../SettingsLayout.vue', () => ({
  default: {
    template: '<div><slot name="header" /><slot name="body" /></div>',
  },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<header><h1>{{ title }}</h1><p>{{ description }}</p></header>',
  },
}));

// Fictional data only: no real key is typed and no service is called.
const withoutKey = (id, models = ['modelo-ficticio']) => ({
  id,
  default_model: models[0],
  models,
  key_present: false,
  key_hint: null,
  key_updated_at: null,
  api_base_url: null,
  agentless: false,
  agents: [],
});
const OPENAI = withoutKey('openai', ['gpt-6-luna', 'gpt-6-sol']);
const ANTHROPIC = withoutKey('anthropic', ['claude-sonnet-5']);
const GEMINI = withoutKey('gemini', ['gemini-3.5-flash']);
const withKey = (provider, overrides = {}) => ({
  ...provider,
  key_present: true,
  key_hint: 'f4k3',
  key_updated_at: '2026-12-17T12:00:00Z',
  ...overrides,
});

const response = (providers = [OPENAI, ANTHROPIC, GEMINI], settings = {}) => ({
  data: {
    settings: { id: 1, encryption_available: true, ...settings },
    provider_status: {
      configured: providers.some(item => item.key_present),
      providers,
    },
    voice: {
      providers: [
        {
          id: 'elevenlabs',
          price_per_thousand: 0.08,
          key_present: false,
          enabled: false,
          ready: false,
        },
      ],
    },
    web_search: {
      providers: [
        {
          id: 'tavily',
          reads_pages: true,
          key_present: true,
          key_hint: '0000',
          key_updated_at: '2026-12-20T12:00:00Z',
          enabled: true,
        },
      ],
    },
  },
});

const mountPage = async (reply, { group = 'ai', service = 'openai' } = {}) => {
  if (reply) CrmAiAPI.getSettings.mockResolvedValue(reply);
  const wrapper = mount(Credential, {
    props: { group, service },
    global: {
      stubs: { Icon: true, Spinner: true, RouterLink: RouterLinkStub },
    },
  });
  await flushPromises();
  return wrapper;
};

const get = (wrapper, testId) => wrapper.get(`[data-testid="${testId}"]`);
const has = (wrapper, testId) =>
  wrapper.find(`[data-testid="${testId}"]`).exists();
// Input repeats its data-testid on the wrapper and on the native field.
const input = (wrapper, testId) =>
  wrapper.get(`input[data-testid="${testId}"]`);
const submit = async (wrapper, testId = 'ai-provider-form') => {
  await get(wrapper, testId).trigger('submit');
  await flushPromises();
};
const settingsLink = wrapper =>
  wrapper
    .findAllComponents(RouterLinkStub)
    .find(
      link => link.attributes('data-testid') === 'credential-settings-link'
    );
const click = async (wrapper, testId) => {
  await get(wrapper, testId).trigger('click');
  await flushPromises();
};

describe('Integrações > key of one service', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.getSettings.mockResolvedValue(response());
  });

  describe('the page', () => {
    it('shows only the card of its service, and where the rest of the AI is', async () => {
      const wrapper = await mountPage(undefined, { service: 'anthropic' });

      expect(wrapper.find('h1').text()).toBe('Anthropic');
      expect(wrapper.find('header p').text()).toBe(
        'INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.AI.PAGE | Anthropic'
      );
      expect(wrapper.findAll('li h4').map(item => item.text())).toEqual([
        'Anthropic',
      ]);
      expect(settingsLink(wrapper).props('to')).toEqual({
        name: 'settings_ai',
        params: {},
        query: { tab: 'general' },
      });
    });

    it.each([
      ['voice', 'elevenlabs', 'ai-voice-elevenlabs', 'voice'],
      ['web_search', 'tavily', 'ai-web-search-tavily', 'web'],
    ])(
      'opens the card of a %s service',
      async (group, service, testId, tab) => {
        const wrapper = await mountPage(undefined, { group, service });
        expect(has(wrapper, testId)).toBe(true);
        expect(wrapper.findAll('li h4')).toHaveLength(1);
        expect(settingsLink(wrapper).props('to').query).toEqual({ tab });
      }
    );

    it.each([
      ['ai', 'mistral'],
      ['nope', 'openai'],
    ])('says when %s / %s is not a service of the account', async (g, s) => {
      const wrapper = await mountPage(undefined, { group: g, service: s });
      expect(has(wrapper, 'credential-unknown')).toBe(true);
      expect(wrapper.findAll('form, input')).toHaveLength(0);
    });

    it('offers a retry when the settings fail to load', async () => {
      CrmAiAPI.getSettings.mockRejectedValueOnce(new Error('boom'));
      const wrapper = await mountPage();

      expect(has(wrapper, 'credential-load-error')).toBe(true);
      await click(wrapper, 'credential-retry');

      expect(CrmAiAPI.getSettings).toHaveBeenCalledTimes(2);
      expect(has(wrapper, 'ai-provider-openai')).toBe(true);
    });

    it('warns and blocks new keys when encryption is not set up', async () => {
      const wrapper = await mountPage(
        response([OPENAI], { encryption_available: false })
      );

      expect(has(wrapper, 'credential-encryption')).toBe(true);
      expect(get(wrapper, 'ai-provider-add').element.disabled).toBe(true);
    });
  });

  describe('the key of an AI provider', () => {
    it('saves the key and then shows only its masked end', async () => {
      CrmAiAPI.saveKey.mockResolvedValue(
        response([OPENAI, withKey(ANTHROPIC), GEMINI])
      );
      const wrapper = await mountPage(undefined, { service: 'anthropic' });

      await click(wrapper, 'ai-provider-add');
      expect(input(wrapper, 'ai-provider-key').attributes('type')).toBe(
        'password'
      );
      await submit(wrapper);
      expect(get(wrapper, 'ai-provider-error').text()).toBe(
        'CRM_AI.PROVIDER.NEED_KEY'
      );
      expect(CrmAiAPI.saveKey).not.toHaveBeenCalled();

      await input(wrapper, 'ai-provider-key').setValue('  sk-ficticia-f4k3  ');
      await submit(wrapper);

      expect(CrmAiAPI.saveKey).toHaveBeenCalledWith('anthropic', {
        api_key: 'sk-ficticia-f4k3',
        api_base_url: null,
        name: null,
      });
      expect(alert).toHaveBeenCalledWith('CRM_AI.PROVIDER.SAVED');
      expect(has(wrapper, 'ai-provider-form')).toBe(false);
      expect(get(wrapper, 'ai-provider-saved-key').text()).toContain(
        'CRM_AI.PROVIDER.SAVED_KEY | f4k3'
      );
      expect(wrapper.html()).not.toContain('sk-ficticia');
    });

    it('shows the date, the address and who uses the key', async () => {
      const reply = response([
        withKey(OPENAI, {
          agentless: true,
          agents: [
            { id: 1, name: 'Luna' },
            { id: 2, name: 'Sol' },
          ],
        }),
        withKey(ANTHROPIC, { api_base_url: 'https://llm.exemplo.test/v1' }),
      ]);
      const openai = await mountPage(reply);
      expect(openai.text()).toContain('17/12/2026');
      expect(get(openai, 'ai-provider-used-by').text()).toBe(
        'CRM_AI.PROVIDER.USED_BY | Luna, Sol, CRM_AI.AGENTLESS.TITLE'
      );
      expect(has(openai, 'ai-provider-address')).toBe(false);

      const anthropic = await mountPage(reply, { service: 'anthropic' });
      expect(get(anthropic, 'ai-provider-address').text()).toContain(
        'https://llm.exemplo.test/v1'
      );
      expect(get(anthropic, 'ai-provider-used-by').text()).toBe(
        'CRM_AI.PROVIDER.NOT_USED'
      );
    });

    it('says who stopped when the provider in use has no key', async () => {
      const wrapper = await mountPage(
        response([{ ...OPENAI, agents: [{ id: 1, name: 'Luna' }] }])
      );

      expect(get(wrapper, 'ai-provider-stopped').text()).toBe(
        'CRM_AI.PROVIDER.WITHOUT_KEY_USED | Luna'
      );
    });

    it('replaces the key, or changes only the address and keeps the key', async () => {
      const used = withKey(OPENAI, { agents: [{ id: 1, name: 'Luna' }] });
      CrmAiAPI.saveKey.mockResolvedValue(response([used]));
      const wrapper = await mountPage(response([used]));

      await click(wrapper, 'ai-provider-replace');
      expect(input(wrapper, 'ai-provider-key').element.value).toBe('');
      expect(has(wrapper, 'ai-provider-address-changed')).toBe(false);
      await input(wrapper, 'ai-provider-base-url').setValue(
        ' https://llm.exemplo.test/v1 '
      );
      expect(get(wrapper, 'ai-provider-address-changed').text()).toContain(
        'Luna'
      );
      await submit(wrapper);
      expect(CrmAiAPI.saveKey).toHaveBeenLastCalledWith('openai', {
        name: null,
        api_base_url: 'https://llm.exemplo.test/v1',
      });

      await click(wrapper, 'ai-provider-replace');
      await input(wrapper, 'ai-provider-key').setValue('sk-outra-ficticia');
      await submit(wrapper);
      expect(CrmAiAPI.saveKey).toHaveBeenLastCalledWith('openai', {
        api_key: 'sk-outra-ficticia',
        name: null,
        api_base_url: null,
      });
    });

    it('forgets what was typed when cancelled', async () => {
      const wrapper = await mountPage(response([withKey(OPENAI)]));

      await click(wrapper, 'ai-provider-replace');
      await input(wrapper, 'ai-provider-key').setValue('sk-ficticia');
      await click(wrapper, 'ai-provider-cancel');
      expect(has(wrapper, 'ai-provider-form')).toBe(false);

      await click(wrapper, 'ai-provider-replace');
      expect(input(wrapper, 'ai-provider-key').element.value).toBe('');
    });

    it.each([
      [{ data: { ok: true } }, 'CRM_AI.PROVIDER.TEST_OK', 'text-n-teal-11'],
      [
        { data: { ok: false, error_code: 'unauthorized' } },
        'CRM_AI.PROVIDER.TEST_FAILED | CRM_AI.USAGE.ERROR_CODE.UNAUTHORIZED',
        'text-n-ruby-11',
      ],
      [null, 'CRM_AI.PROVIDER.TEST_ERROR', 'text-n-ruby-11'],
    ])('tests the connection (%#)', async (reply, text, css) => {
      if (reply) CrmAiAPI.testConnection.mockResolvedValue(reply);
      else CrmAiAPI.testConnection.mockRejectedValue(new Error('offline'));
      const wrapper = await mountPage(
        response([withKey(OPENAI), withKey(GEMINI)]),
        { service: 'gemini' }
      );

      await click(wrapper, 'ai-provider-test');

      expect(CrmAiAPI.testConnection).toHaveBeenCalledWith('gemini');
      const result = get(wrapper, 'ai-provider-test-result');
      expect(result.text()).toBe(text);
      expect(result.classes()).toContain(css);
    });

    it('removes a key only after a confirmation that names who uses it', async () => {
      const agents = [{ id: 1, name: 'Luna' }];
      CrmAiAPI.removeKey.mockResolvedValue(response([{ ...OPENAI, agents }]));
      const wrapper = await mountPage(
        response([withKey(OPENAI, { agents, agentless: true })])
      );

      await click(wrapper, 'ai-provider-remove');
      expect(get(wrapper, 'ai-provider-confirm-remove').text()).toContain(
        'CRM_AI.PROVIDER.CONFIRM_REMOVE_USED | OpenAI | Luna, CRM_AI.AGENTLESS.TITLE'
      );
      await click(wrapper, 'ai-provider-remove-no');
      expect(CrmAiAPI.removeKey).not.toHaveBeenCalled();

      await click(wrapper, 'ai-provider-remove');
      await click(wrapper, 'ai-provider-remove-yes');

      expect(CrmAiAPI.removeKey).toHaveBeenCalledWith('openai');
      expect(alert).toHaveBeenCalledWith('CRM_AI.PROVIDER.REMOVED');
      expect(has(wrapper, 'ai-provider-confirm-remove')).toBe(false);
      expect(has(wrapper, 'ai-provider-stopped')).toBe(true);
      expect(has(wrapper, 'ai-provider-add')).toBe(true);
    });

    it('confirms with no names when nobody uses the key', async () => {
      const wrapper = await mountPage(response([withKey(OPENAI)]));

      await click(wrapper, 'ai-provider-remove');

      expect(get(wrapper, 'ai-provider-confirm-remove').text()).toContain(
        'CRM_AI.PROVIDER.CONFIRM_REMOVE | OpenAI'
      );
    });

    it('shows the server message when saving fails', async () => {
      CrmAiAPI.saveKey.mockRejectedValue({
        response: { data: { message: 'Endereço inválido' } },
      });
      const wrapper = await mountPage(response([OPENAI]));

      await click(wrapper, 'ai-provider-add');
      await input(wrapper, 'ai-provider-key').setValue('ficticia-1234');
      await submit(wrapper);

      expect(get(wrapper, 'ai-provider-error').text()).toBe(
        'Endereço inválido'
      );
      expect(has(wrapper, 'ai-provider-form')).toBe(true);
    });
  });

  describe('the OpenRouter key, the same for everything', () => {
    // Fictional data only: an invented key end, no service is called.
    const OPENROUTER = {
      ...withoutKey('openrouter', []),
      catalog: true,
      enabled: false,
      voice_agents: [],
    };
    const VOICE_OPENROUTER = {
      id: 'openrouter',
      key_present: true,
      enabled: true,
    };
    const withOpenrouter = (overrides = {}) => {
      const reply = response([OPENAI, withKey(OPENROUTER, overrides)]);
      reply.data.voice.providers.push(VOICE_OPENROUTER);
      return reply;
    };

    it('has one page, in IA, also when opened from Voz', async () => {
      const fromAi = await mountPage(withOpenrouter({ enabled: true }), {
        service: 'openrouter',
      });
      const fromVoice = await mountPage(withOpenrouter({ enabled: true }), {
        group: 'voice',
        service: 'openrouter',
      });

      [fromAi, fromVoice].forEach(wrapper => {
        expect(wrapper.find('header p').text()).toBe(
          'INTEGRATION_SETTINGS.CREDENTIALS.SERVICES.OPENROUTER.PAGE'
        );
        expect(wrapper.findAll('li h4').map(item => item.text())).toEqual([
          'OpenRouter',
        ]);
        expect(has(wrapper, 'ai-voice-openrouter')).toBe(true);
        expect(get(wrapper, 'ai-voice-unlocks').text()).toBe(
          'CRM_AI.OPENROUTER.UNLOCKS'
        );
        expect(has(wrapper, 'ai-voice-price')).toBe(false);
        expect(settingsLink(wrapper).props('to').query).toEqual({
          tab: 'general',
        });
      });
    });

    it('names everything that uses the key: agents, AI without agents, voices, images and videos', async () => {
      const wrapper = await mountPage(
        withOpenrouter({
          enabled: true,
          agentless: true,
          agents: [{ id: 1, name: 'Luna' }],
          voice_agents: [{ id: 2, name: 'Sol' }],
          media_agents: [{ id: 3, name: 'Arte' }],
        }),
        { service: 'openrouter' }
      );

      expect(get(wrapper, 'ai-voice-used-by').text()).toBe(
        'CRM_AI.PROVIDER.USED_BY | Luna, CRM_AI.AGENTLESS.TITLE, CRM_AI.OPENROUTER.VOICE_OF | Sol, CRM_AI.OPENROUTER.MEDIA_OF | Arte'
      );
      expect(has(wrapper, 'ai-voice-off')).toBe(false);

      await click(wrapper, 'ai-voice-remove');
      expect(get(wrapper, 'ai-voice-confirm-remove').text()).toContain(
        'CRM_AI.OPENROUTER.CONFIRM_REMOVE_USED | Luna, CRM_AI.AGENTLESS.TITLE, CRM_AI.OPENROUTER.VOICE_OF | Sol, CRM_AI.OPENROUTER.MEDIA_OF | Arte'
      );
    });

    it('says when nothing uses it, and what stops when it is off', async () => {
      const wrapper = await mountPage(withOpenrouter(), {
        service: 'openrouter',
      });

      expect(get(wrapper, 'ai-voice-used-by').text()).toBe(
        'CRM_AI.PROVIDER.NOT_USED'
      );
      expect(get(wrapper, 'ai-voice-off').text()).toBe('CRM_AI.OPENROUTER.OFF');
      await click(wrapper, 'ai-voice-remove');
      expect(get(wrapper, 'ai-voice-confirm-remove').text()).toContain(
        'CRM_AI.OPENROUTER.CONFIRM_REMOVE'
      );
    });

    it('saves, turns on and removes the key in the one place it is kept', async () => {
      CrmAiAPI.saveVoiceKey.mockResolvedValue(
        withOpenrouter({ enabled: true })
      );
      CrmAiAPI.removeVoiceKey.mockResolvedValue(response([OPENAI, OPENROUTER]));
      const wrapper = await mountPage(withOpenrouter(), {
        service: 'openrouter',
      });

      await wrapper.get('button[role="switch"]').trigger('click');
      await flushPromises();
      expect(CrmAiAPI.saveVoiceKey).toHaveBeenCalledWith('openrouter', {
        enabled: true,
      });
      expect(has(wrapper, 'ai-voice-off')).toBe(false);

      await click(wrapper, 'ai-voice-remove');
      await click(wrapper, 'ai-voice-remove-yes');
      expect(CrmAiAPI.removeVoiceKey).toHaveBeenCalledWith('openrouter');
      expect(CrmAiAPI.removeKey).not.toHaveBeenCalled();
      expect(has(wrapper, 'ai-voice-add')).toBe(true);
    });
  });

  describe('the ads connections', () => {
    beforeEach(() => {
      adsOn.value = true;
    });

    it('shows the Meta token card without loading the AI keys', async () => {
      const wrapper = await mountPage(null, { group: 'ads', service: 'meta' });

      expect(CrmAiAPI.getSettings).not.toHaveBeenCalled();
      expect(wrapper.find('.meta-card').exists()).toBe(true);
      expect(wrapper.find('.google-card').exists()).toBe(false);
      expect(settingsLink(wrapper).props('to')).toMatchObject({
        name: 'meta_capi_settings',
      });
    });

    it('shows the Google login card and where its ad accounts are', async () => {
      const wrapper = await mountPage(null, {
        group: 'ads',
        service: 'google_ads',
      });

      expect(wrapper.find('.google-card').exists()).toBe(true);
      expect(settingsLink(wrapper).props('to')).toMatchObject({
        name: 'google_ads_settings',
      });
    });

    it('does not offer the Google login with the Ads module off', async () => {
      adsOn.value = false;
      const wrapper = await mountPage(null, {
        group: 'ads',
        service: 'google_ads',
      });

      expect(wrapper.find('.google-card').exists()).toBe(false);
      expect(has(wrapper, 'credential-unknown')).toBe(true);
    });

    it('does not know other ads services', async () => {
      const wrapper = await mountPage(null, {
        group: 'ads',
        service: 'tiktok',
      });
      expect(has(wrapper, 'credential-unknown')).toBe(true);
    });
  });
});
