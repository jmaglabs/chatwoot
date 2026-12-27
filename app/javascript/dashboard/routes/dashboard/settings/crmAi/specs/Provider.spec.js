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
vi.mock('vue-router', () => ({
  useRoute: () => ({
    path: '/app/accounts/2/settings/ai',
    query: { tab: 'team' },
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
      ai_chain: [],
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

      await wrapper.setProps({ tab: 'agents' });
      expect(get(wrapper, 'ai-agent-defaults').text()).toContain('Anthropic');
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

  describe('Equipe de IA and features without an agent', () => {
    const MAIN = { provider: 'openai', key_id: 1, model: 'gpt-6-luna' };
    const RESERVE = {
      provider: 'openrouter',
      key_id: 2,
      model: 'deepseek/modelo-ficticio',
    };
    const OPENROUTER = withKey(
      withoutKey('openrouter', ['deepseek/modelo-ficticio']),
      { keys: [{ id: 2, enabled: true }] }
    );
    const withMain = (chain, openrouter = OPENROUTER) =>
      response([withKey(OPENAI, { keys: [{ id: 1 }] }), openrouter], {
        ai_chain: chain,
      });

    it('show the main AI and the reserves they follow, with nothing to choose', async () => {
      const wrapper = await mountPage(withMain([MAIN, RESERVE]), 'team');
      const section = get(wrapper, 'ai-agentless');

      expect(get(wrapper, 'ai-agentless-main').text()).toBe(
        'OpenAI · gpt-6-luna'
      );
      expect(get(wrapper, 'ai-agentless-reserves').text()).toBe(
        '1. OpenRouter · deepseek/modelo-ficticio'
      );
      expect(section.findAll('select, input, button')).toEqual([]);
      expect(has(wrapper, 'ai-agentless-stopped')).toBe(false);
    });

    it('link to the tab Geral, where it is chosen', async () => {
      const wrapper = await mountPage(withMain([MAIN]), 'team');

      expect(get(wrapper, 'ai-agentless-reserves').text()).toBe(
        'CRM_AI.AGENTLESS.NO_RESERVES'
      );
      expect(
        wrapper.getComponent('[data-testid="ai-agentless-general"]').props('to')
      ).toEqual({
        path: '/app/accounts/2/settings/ai',
        query: { tab: 'general' },
      });
    });

    it('say they are stopped without a main AI', async () => {
      const wrapper = await mountPage(withMain([]), 'team');

      expect(get(wrapper, 'ai-agentless-stopped').text()).toBe(
        'CRM_AI.AGENTLESS.EMPTY'
      );
      expect(has(wrapper, 'ai-agentless-main')).toBe(false);
      expect(has(wrapper, 'ai-agentless-general')).toBe(true);
    });

    it('leave out a key turned off, as the server does', async () => {
      const off = { ...OPENROUTER, keys: [{ id: 2, enabled: false }] };
      const wrapper = await mountPage(withMain([RESERVE, MAIN], off), 'team');
      expect(get(wrapper, 'ai-agentless-main').text()).toBe(
        'OpenAI · gpt-6-luna'
      );

      const stopped = await mountPage(withMain([RESERVE], off), 'team');
      expect(get(stopped, 'ai-agentless-stopped').text()).toBe(
        'CRM_AI.AGENTLESS.OFF'
      );
    });
  });
});
