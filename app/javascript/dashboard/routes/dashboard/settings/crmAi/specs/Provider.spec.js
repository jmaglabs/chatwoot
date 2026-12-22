import { mount, flushPromises } from '@vue/test-utils';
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
    global: { stubs: { Icon: true, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

const get = (wrapper, testId) => wrapper.get(`[data-testid="${testId}"]`);
const has = (wrapper, testId) =>
  wrapper.find(`[data-testid="${testId}"]`).exists();
const card = (wrapper, id) => get(wrapper, `ai-provider-${id}`);
// Input repeats its data-testid on the wrapper and on the native field.
const input = (wrapper, testId) =>
  wrapper.get(`input[data-testid="${testId}"]`);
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

  describe('keys of each provider', () => {
    it('asks for the first key and offers every provider, with no account provider', async () => {
      const wrapper = await mountPage();

      expect(get(wrapper, 'ai-provider-not-ready').text()).toBe(
        'CRM_AI.PROVIDER.NOT_READY'
      );
      expect(wrapper.findAll('li h4').map(item => item.text())).toEqual([
        'OpenAI',
        'Anthropic',
        'Gemini',
      ]);
      expect(wrapper.findAll('[data-testid="ai-provider-add"]')).toHaveLength(
        3
      );
      expect(has(wrapper, 'ai-provider-form')).toBe(false);
      expect(wrapper.find('[data-testid="ai-agentless"] select').exists()).toBe(
        false
      );
    });

    it('saves the key of one provider and then shows only its masked end', async () => {
      CrmAiAPI.saveKey.mockResolvedValue(
        response([OPENAI, withKey(ANTHROPIC), GEMINI])
      );
      const wrapper = await mountPage();
      const anthropic = card(wrapper, 'anthropic');

      await click(anthropic, 'ai-provider-add');
      expect(input(anthropic, 'ai-provider-key').attributes('type')).toBe(
        'password'
      );
      await submit(anthropic);
      expect(get(anthropic, 'ai-provider-error').text()).toBe(
        'CRM_AI.PROVIDER.NEED_KEY'
      );
      expect(CrmAiAPI.saveKey).not.toHaveBeenCalled();

      await input(anthropic, 'ai-provider-key').setValue(
        '  sk-ficticia-f4k3  '
      );
      await submit(anthropic);

      expect(CrmAiAPI.saveKey).toHaveBeenCalledWith('anthropic', {
        api_key: 'sk-ficticia-f4k3',
        api_base_url: null,
      });
      expect(alert).toHaveBeenCalledWith('CRM_AI.PROVIDER.SAVED');
      expect(has(wrapper, 'ai-provider-form')).toBe(false);
      expect(has(wrapper, 'ai-provider-not-ready')).toBe(false);
      expect(
        get(card(wrapper, 'anthropic'), 'ai-provider-saved-key').text()
      ).toContain('CRM_AI.PROVIDER.SAVED_KEY | f4k3');
      expect(has(card(wrapper, 'openai'), 'ai-provider-add')).toBe(true);
      expect(wrapper.html()).not.toContain('sk-ficticia');
    });

    it('shows several keys, with date, address and who uses each one', async () => {
      const wrapper = await mountPage(
        response([
          withKey(OPENAI, {
            agentless: true,
            agents: [
              { id: 1, name: 'Luna' },
              { id: 2, name: 'Sol' },
            ],
          }),
          withKey(ANTHROPIC, { api_base_url: 'https://llm.exemplo.test/v1' }),
          GEMINI,
        ])
      );

      const openai = card(wrapper, 'openai');
      expect(openai.text()).toContain('17/12/2026');
      expect(get(openai, 'ai-provider-used-by').text()).toBe(
        'CRM_AI.PROVIDER.USED_BY | Luna, Sol, CRM_AI.AGENTLESS.TITLE'
      );
      expect(has(openai, 'ai-provider-address')).toBe(false);

      const anthropic = card(wrapper, 'anthropic');
      expect(get(anthropic, 'ai-provider-address').text()).toContain(
        'https://llm.exemplo.test/v1'
      );
      expect(get(anthropic, 'ai-provider-used-by').text()).toBe(
        'CRM_AI.PROVIDER.NOT_USED'
      );
      expect(has(card(wrapper, 'gemini'), 'ai-provider-saved-key')).toBe(false);
    });

    it('says who stopped when the provider in use has no key', async () => {
      const wrapper = await mountPage(
        response([
          { ...OPENAI, agents: [{ id: 1, name: 'Luna' }] },
          withKey(ANTHROPIC),
        ])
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
        api_base_url: 'https://llm.exemplo.test/v1',
      });

      await click(wrapper, 'ai-provider-replace');
      await input(wrapper, 'ai-provider-key').setValue('sk-outra-ficticia');
      await submit(wrapper);
      expect(CrmAiAPI.saveKey).toHaveBeenLastCalledWith('openai', {
        api_key: 'sk-outra-ficticia',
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
    ])(
      'tests the connection of one provider (%#)',
      async (reply, text, css) => {
        if (reply) CrmAiAPI.testConnection.mockResolvedValue(reply);
        else CrmAiAPI.testConnection.mockRejectedValue(new Error('offline'));
        const wrapper = await mountPage(
          response([withKey(OPENAI), withKey(GEMINI)])
        );

        await click(card(wrapper, 'gemini'), 'ai-provider-test');

        expect(CrmAiAPI.testConnection).toHaveBeenCalledWith('gemini');
        const result = get(card(wrapper, 'gemini'), 'ai-provider-test-result');
        expect(result.text()).toBe(text);
        expect(result.classes()).toContain(css);
        expect(has(card(wrapper, 'openai'), 'ai-provider-test-result')).toBe(
          false
        );
      }
    );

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
      expect(has(wrapper, 'ai-provider-not-ready')).toBe(true);
    });

    it('confirms with no names when nobody uses the key', async () => {
      const wrapper = await mountPage(response([withKey(OPENAI)]));

      await click(wrapper, 'ai-provider-remove');

      expect(get(wrapper, 'ai-provider-confirm-remove').text()).toContain(
        'CRM_AI.PROVIDER.CONFIRM_REMOVE | OpenAI'
      );
    });

    it('warns and blocks new keys when encryption is not set up', async () => {
      const wrapper = await mountPage(
        response([OPENAI], { encryption_available: false })
      );

      expect(has(wrapper, 'ai-provider-encryption')).toBe(true);
      expect(get(wrapper, 'ai-provider-add').element.disabled).toBe(true);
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

    it('offers a retry when the settings fail to load', async () => {
      CrmAiAPI.getSettings.mockRejectedValueOnce(new Error('boom'));
      const wrapper = await mountPage();

      expect(has(wrapper, 'ai-agentless')).toBe(false);
      await click(wrapper, 'ai-provider-retry');

      expect(CrmAiAPI.getSettings).toHaveBeenCalledTimes(2);
      expect(has(wrapper, 'ai-provider-openai')).toBe(true);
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

    it('loads once and keeps what was saved in another tab', async () => {
      CrmAiAPI.saveKey.mockResolvedValue(
        response([withKey(OPENAI), withKey(ANTHROPIC)])
      );
      const wrapper = await mountPage(response([withKey(OPENAI), ANTHROPIC]));
      await click(card(wrapper, 'anthropic'), 'ai-provider-add');
      await input(wrapper, 'ai-provider-key').setValue('ficticia-1234');
      await submit(wrapper);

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
        global: { stubs: { Icon: true, Spinner: true } },
      });
      await flushPromises();

      expect(has(wrapper, 'ai-provider-openai')).toBe(true);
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
