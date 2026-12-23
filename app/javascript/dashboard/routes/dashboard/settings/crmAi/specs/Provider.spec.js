import { mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import Provider from '../Provider.vue';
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
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAi', () => ({
  default: {
    getSettings: vi.fn(),
    updateSettings: vi.fn(),
    saveKey: vi.fn(),
    testConnection: vi.fn(),
    removeKey: vi.fn(),
  },
}));

// Fictional data only: the hint is the last characters of a fake key.
const withoutKey = (id, models) => ({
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
    settings: {
      id: 1,
      enabled: true,
      agentless_provider: null,
      agentless_model: null,
      encryption_available: true,
      ...settings,
    },
    provider_status: {
      configured: providers.some(item => item.key_present),
      providers,
    },
  },
});

const mountPage = async (reply, tab) => {
  if (reply) CrmAiAPI.getSettings.mockResolvedValue(reply);
  const wrapper = mount(Provider, {
    props: tab ? { tab } : {},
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
const submit = async (wrapper, testId = 'ai-provider-form') => {
  await get(wrapper, testId).trigger('submit');
  await flushPromises();
};
const click = async (wrapper, testId) => {
  await get(wrapper, testId).trigger('click');
  await flushPromises();
};

describe('AI settings keys', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.getSettings.mockResolvedValue(response());
  });

  describe('status of the keys', () => {
    it('asks for the first key in Integrações, with no form here', async () => {
      const wrapper = await mountPage();

      expect(get(wrapper, 'ai-provider-not-ready').text()).toBe(
        'CRM_AI.PROVIDER.NOT_READY'
      );
      expect(wrapper.findAll('li h4').map(item => item.text())).toEqual([
        'OpenAI',
        'Anthropic',
        'Gemini',
      ]);
      const links = wrapper.findAllComponents(RouterLinkStub);
      expect(links.map(link => link.props('to'))).toEqual(
        ['openai', 'anthropic', 'gemini'].map(service => ({
          name: 'settings_integrations_credential',
          params: { group: 'ai', service },
        }))
      );
      expect(
        wrapper
          .findAll('[data-testid="credential-status-link"]')
          .map(link => link.text())
      ).toEqual(Array(3).fill('INTEGRATION_SETTINGS.CREDENTIALS.TAKE_ME'));
      expect(get(wrapper, 'ai-provider-keys').findAll('input, button')).toEqual(
        []
      );
      expect(has(wrapper, 'ai-provider-add')).toBe(false);
    });

    it('shows only the provider and the end of each saved key', async () => {
      const wrapper = await mountPage(
        response([withKey(OPENAI), ANTHROPIC, withKey(GEMINI)])
      );

      expect(has(wrapper, 'ai-provider-not-ready')).toBe(false);
      expect(
        get(wrapper, 'credential-status-openai').attributes('data-state')
      ).toBe('configured');
      expect(get(wrapper, 'credential-status-openai').text()).toContain(
        'INTEGRATION_SETTINGS.CREDENTIALS.NOTICE.CONFIGURED | f4k3'
      );
      expect(get(wrapper, 'credential-status-anthropic').text()).toContain(
        'INTEGRATION_SETTINGS.CREDENTIALS.STATE.MISSING'
      );
      expect(get(wrapper, 'credential-status-gemini').text()).toContain('f4k3');
      expect(wrapper.text()).not.toContain('sk-');
    });

    it('still warns when encryption is not set up', async () => {
      const wrapper = await mountPage(
        response([OPENAI], { encryption_available: false })
      );
      expect(has(wrapper, 'ai-provider-encryption')).toBe(true);
    });

    it('offers a retry when the settings fail to load', async () => {
      CrmAiAPI.getSettings.mockRejectedValueOnce(new Error('boom'));
      const wrapper = await mountPage();

      expect(has(wrapper, 'ai-agentless')).toBe(false);
      await click(wrapper, 'ai-provider-retry');

      expect(CrmAiAPI.getSettings).toHaveBeenCalledTimes(2);
      expect(has(wrapper, 'credential-status-openai')).toBe(true);
    });
  });

  describe('one tab at a time', () => {
    const sections = wrapper =>
      [
        'ai-provider-keys',
        'ai-agent-defaults',
        'ai-agentless',
        'ai-web-search',
        'ai-voice',
      ].filter(testId => has(wrapper, testId));

    it.each([
      [undefined, ['ai-provider-keys']],
      ['general', ['ai-provider-keys']],
      ['agents', ['ai-agent-defaults']],
      ['team', ['ai-agentless']],
      ['web', ['ai-web-search']],
      ['voice', ['ai-voice']],
    ])('tab %s shows only its part', async (tab, expected) => {
      const wrapper = await mountPage(response([withKey(OPENAI)]), tab);
      expect(sections(wrapper)).toEqual(expected);
    });

    it('loads once and keeps the keys when the tab changes', async () => {
      const wrapper = await mountPage(
        response([withKey(OPENAI), withKey(ANTHROPIC)])
      );

      await wrapper.setProps({ tab: 'team' });
      expect(
        get(wrapper, 'ai-agentless-provider')
          .findAll('option')
          .map(option => option.element.value)
      ).toEqual(['', 'openai', 'anthropic']);
      expect(CrmAiAPI.getSettings).toHaveBeenCalledTimes(1);
    });

    it('warns on every tab when encryption is not set up', async () => {
      const wrapper = await mountPage(
        response(undefined, { encryption_available: false }),
        'voice'
      );
      expect(has(wrapper, 'ai-provider-encryption')).toBe(true);
    });
  });

  describe('inside the Configuração inicial', () => {
    it('shows only the keys and reports each answer of the API', async () => {
      CrmAiAPI.getSettings.mockResolvedValue(response([withKey(OPENAI)]));
      const wrapper = mount(Provider, {
        props: { showAgentless: false, tab: 'team' },
        global: {
          stubs: { Icon: true, Spinner: true, RouterLink: RouterLinkStub },
        },
      });
      await flushPromises();

      expect(has(wrapper, 'credential-status-openai')).toBe(true);
      expect(wrapper.html()).not.toContain('ai-agentless');
      expect(has(wrapper, 'ai-provider-keys')).toBe(true);
      const [[data]] = wrapper.emitted('updated');
      expect(data.provider_status.providers[0].key_present).toBe(true);
    });
  });

  describe('features without an agent', () => {
    it('are off, with no fields, while there is no key', async () => {
      const wrapper = await mountPage(undefined, 'team');

      expect(has(wrapper, 'ai-agentless-off')).toBe(true);
      expect(has(wrapper, 'ai-agentless-provider')).toBe(false);
      expect(has(wrapper, 'ai-agentless-save')).toBe(false);
    });

    it('save a provider with a key and its model', async () => {
      const providers = [withKey(OPENAI), ANTHROPIC];
      CrmAiAPI.updateSettings.mockResolvedValue(
        response(providers, {
          agentless_provider: 'openai',
          agentless_model: 'gpt-6-sol',
        }),
        'team'
      );
      const wrapper = await mountPage(response(providers), 'team');

      const provider = get(wrapper, 'ai-agentless-provider');
      expect(
        provider.findAll('option').map(option => option.element.value)
      ).toEqual(['', 'openai']);
      expect(has(wrapper, 'ai-agentless-model')).toBe(false);
      await provider.setValue('openai');
      await submit(wrapper, 'ai-agentless');
      expect(get(wrapper, 'ai-agentless-error').text()).toBe(
        'CRM_AI.AGENTLESS.NEED_MODEL'
      );
      expect(CrmAiAPI.updateSettings).not.toHaveBeenCalled();

      await get(wrapper, 'ai-agentless-model').setValue('gpt-6-sol');
      await submit(wrapper, 'ai-agentless');

      expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
        agentless_provider: 'openai',
        agentless_model: 'gpt-6-sol',
      });
      expect(alert).toHaveBeenCalledWith('CRM_AI.AGENTLESS.SAVED');
      expect(has(wrapper, 'ai-agentless-off')).toBe(false);
    });

    it('can be turned off', async () => {
      CrmAiAPI.updateSettings.mockResolvedValue(response([withKey(OPENAI)]));
      const wrapper = await mountPage(
        response([withKey(OPENAI)], {
          agentless_provider: 'openai',
          agentless_model: 'gpt-6-sol',
        }),
        'team'
      );

      await get(wrapper, 'ai-agentless-provider').setValue('');
      await submit(wrapper, 'ai-agentless');

      expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
        agentless_provider: null,
        agentless_model: null,
      });
      expect(has(wrapper, 'ai-agentless-off')).toBe(true);
    });

    it('say they stopped when the key was removed, with no other provider chosen', async () => {
      const wrapper = await mountPage(
        response([OPENAI, withKey(ANTHROPIC)], {
          agentless_provider: 'openai',
          agentless_model: 'gpt-6-sol',
        }),
        'team'
      );

      expect(get(wrapper, 'ai-agentless-without-key').text()).toBe(
        'CRM_AI.AGENTLESS.WITHOUT_KEY | OpenAI'
      );
      expect(get(wrapper, 'ai-agentless-provider').element.value).toBe(
        'openai'
      );
    });
  });
});
