import { mount, flushPromises } from '@vue/test-utils';
import Provider from '../Provider.vue';
import CrmAiAPI from 'dashboard/api/crmAi';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmAi', () => ({
  default: {
    getSettings: vi.fn(),
    updateSettings: vi.fn(),
    testConnection: vi.fn(),
    removeKey: vi.fn(),
  },
}));

// Fictional data only: the hint is the last characters of a fake key.
const providers = [
  {
    id: 'openai',
    default_model: 'gpt-6-luna',
    models: ['gpt-6-luna', 'gpt-6-sol'],
  },
  {
    id: 'anthropic',
    default_model: 'claude-sonnet-5',
    models: ['claude-sonnet-5', 'claude-opus-5'],
  },
  { id: 'gemini', default_model: 'gemini-3.5-flash', models: [] },
];

const response = ({ settings = {}, providerStatus = {} } = {}) => ({
  data: {
    encryption_available: true,
    settings: {
      id: 1,
      enabled: true,
      provider: null,
      model: null,
      api_key_present: false,
      api_key_hint: null,
      api_key_updated_at: null,
      api_base_url: null,
      encryption_available: true,
      ...settings,
    },
    provider_status: {
      configured: false,
      default_provider: 'openai',
      effective_provider: 'openai',
      effective_model: 'gpt-6-luna',
      providers,
      ...providerStatus,
    },
  },
});

const savedKey = (settings = {}) =>
  response({
    settings: {
      provider: 'openai',
      api_key_present: true,
      api_key_hint: 'f4k3',
      api_key_updated_at: '2026-12-17T12:00:00Z',
      ...settings,
    },
    providerStatus: { configured: true },
  });

const mountPage = async () => {
  const wrapper = mount(Provider, {
    global: { stubs: { Icon: true, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

const get = (wrapper, testId) => wrapper.get(`[data-testid="${testId}"]`);
const has = (wrapper, testId) =>
  wrapper.find(`[data-testid="${testId}"]`).exists();
const select = (wrapper, testId) => get(wrapper, testId).find('select');
// Input repeats its data-testid on the wrapper and on the native field.
const input = (wrapper, testId) =>
  wrapper.get(`input[data-testid="${testId}"]`);
const submit = async wrapper => {
  await get(wrapper, 'ai-provider-form').trigger('submit');
  await flushPromises();
};
const click = async (wrapper, testId) => {
  await get(wrapper, testId).trigger('click');
  await flushPromises();
};

describe('AI settings provider section', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.getSettings.mockResolvedValue(response());
    CrmAiAPI.updateSettings.mockResolvedValue(savedKey());
    CrmAiAPI.removeKey.mockResolvedValue(response());
  });

  it('starts with nothing preselected and says the AI is stopped', async () => {
    const wrapper = await mountPage();

    expect(select(wrapper, 'ai-provider-select').element.value).toBe('');
    expect(
      select(wrapper, 'ai-provider-select')
        .findAll('option')
        .map(option => option.text())
    ).toEqual([
      'CRM_AI.PROVIDER.PROVIDER_PLACEHOLDER',
      'OpenAI',
      'Anthropic',
      'Gemini',
    ]);
    // The model is chosen in each AI agent, not here.
    expect(has(wrapper, 'ai-provider-model')).toBe(false);
    expect(get(wrapper, 'ai-provider-not-ready').classes()).toContain(
      'bg-n-amber-3'
    );
    expect(has(wrapper, 'ai-provider-ready')).toBe(false);
    expect(input(wrapper, 'ai-provider-key').attributes('type')).toBe(
      'password'
    );
    expect(has(wrapper, 'ai-provider-saved-key')).toBe(false);
    expect(has(wrapper, 'ai-provider-error')).toBe(false);
  });

  it('needs a provider and a key before saving', async () => {
    const wrapper = await mountPage();

    await submit(wrapper);
    expect(get(wrapper, 'ai-provider-error').text()).toBe(
      'CRM_AI.PROVIDER.NEED_PROVIDER'
    );

    await select(wrapper, 'ai-provider-select').setValue('anthropic');
    await submit(wrapper);
    expect(get(wrapper, 'ai-provider-error').text()).toBe(
      'CRM_AI.PROVIDER.NEED_KEY'
    );
    expect(CrmAiAPI.updateSettings).not.toHaveBeenCalled();
  });

  it('saves the provider and the key, and then shows only its masked end', async () => {
    const wrapper = await mountPage();

    await select(wrapper, 'ai-provider-select').setValue('openai');
    await input(wrapper, 'ai-provider-key').setValue('  sk-ficticia-f4k3  ');
    await submit(wrapper);

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      provider: 'openai',
      api_base_url: null,
      api_key: 'sk-ficticia-f4k3',
    });
    expect(alert).toHaveBeenCalledWith('CRM_AI.PROVIDER.SAVED');
    expect(wrapper.emitted('saved')).toHaveLength(1);
    expect(has(wrapper, 'ai-provider-key')).toBe(false);
    expect(get(wrapper, 'ai-provider-saved-key').text()).toContain(
      'CRM_AI.PROVIDER.SAVED_KEY'
    );
    expect(wrapper.html()).not.toContain('sk-ficticia');
  });

  it('shows the saved key masked, with replace, test and remove', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(savedKey());
    const wrapper = await mountPage();

    expect(select(wrapper, 'ai-provider-select').element.value).toBe('openai');
    expect(has(wrapper, 'ai-provider-key')).toBe(false);
    expect(has(wrapper, 'ai-provider-ready')).toBe(true);
    expect(has(wrapper, 'ai-provider-replace')).toBe(true);
    expect(has(wrapper, 'ai-provider-test')).toBe(true);
    expect(has(wrapper, 'ai-provider-remove')).toBe(true);
  });

  it('asks for a model only for an API address of the account, and keeps the saved key', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(savedKey());
    const wrapper = await mountPage();

    await input(wrapper, 'ai-provider-base-url').setValue(
      ' https://llm.exemplo.test/v1 '
    );
    await input(wrapper, 'ai-provider-model').setValue(' llama-ficticio ');
    await submit(wrapper);

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      provider: 'openai',
      model: 'llama-ficticio',
      api_base_url: 'https://llm.exemplo.test/v1',
    });
  });

  it('replaces the key, or keeps the saved one when cancelled', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(savedKey());
    const wrapper = await mountPage();

    await click(wrapper, 'ai-provider-replace');
    expect(input(wrapper, 'ai-provider-key').element.value).toBe('');
    expect(has(wrapper, 'ai-provider-saved-key')).toBe(false);

    await click(wrapper, 'ai-provider-cancel-replace');
    expect(has(wrapper, 'ai-provider-key')).toBe(false);
    expect(has(wrapper, 'ai-provider-saved-key')).toBe(true);

    await click(wrapper, 'ai-provider-replace');
    await input(wrapper, 'ai-provider-key').setValue('sk-outra-ficticia-9z9z');
    await submit(wrapper);
    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith(
      expect.objectContaining({ api_key: 'sk-outra-ficticia-9z9z' })
    );
  });

  it('asks for a new key when the provider changes', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(savedKey());
    const wrapper = await mountPage();

    await select(wrapper, 'ai-provider-select').setValue('anthropic');

    expect(has(wrapper, 'ai-provider-key')).toBe(true);
    expect(wrapper.text()).toContain('CRM_AI.PROVIDER.API_KEY_NEW_PROVIDER');

    await submit(wrapper);
    expect(get(wrapper, 'ai-provider-error').text()).toBe(
      'CRM_AI.PROVIDER.NEED_KEY'
    );
    expect(CrmAiAPI.updateSettings).not.toHaveBeenCalled();
  });

  describe('warning about agents whose model goes back to the default', () => {
    const agents = [
      { id: 1, name: 'Luna', model: 'gpt-6-sol', provider: 'openai' },
      { id: 2, name: 'Sol', model: 'llama-ficticio', provider: null },
    ];
    const withAgents = settings => {
      const saved = savedKey(settings);
      saved.data.provider_status.agents = agents;
      CrmAiAPI.getSettings.mockResolvedValue(saved);
    };
    const warning = wrapper =>
      wrapper.find('[data-testid="ai-provider-agents-reset"]');

    it('appears before saving another provider and leaves when it is undone', async () => {
      withAgents();
      const wrapper = await mountPage();
      expect(warning(wrapper).exists()).toBe(false);

      await select(wrapper, 'ai-provider-select').setValue('anthropic');
      expect(warning(wrapper).text()).toBe('CRM_AI.PROVIDER.AGENTS_RESET');
      expect(wrapper.vm.resetAgents.map(agent => agent.name)).toEqual([
        'Luna',
        'Sol',
      ]);

      await select(wrapper, 'ai-provider-select').setValue('openai');
      expect(warning(wrapper).exists()).toBe(false);
    });

    it('appears when the API address is cleared, only for models the provider does not offer', async () => {
      withAgents({ api_base_url: 'https://llm.exemplo.test/v1' });
      const wrapper = await mountPage();

      await input(wrapper, 'ai-provider-base-url').setValue('');

      expect(warning(wrapper).exists()).toBe(true);
      expect(wrapper.vm.resetAgents.map(agent => agent.name)).toEqual(['Sol']);
    });
  });

  it('tests the connection and shows success in teal', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(savedKey());
    CrmAiAPI.testConnection.mockResolvedValue({ data: { ok: true } });
    const wrapper = await mountPage();

    await click(wrapper, 'ai-provider-test');

    const result = get(wrapper, 'ai-provider-test-result');
    expect(result.text()).toBe('CRM_AI.PROVIDER.TEST_OK');
    expect(result.classes()).toContain('text-n-teal-11');
  });

  it.each([
    [{ data: { ok: false, error_code: 'unauthorized' } }, 'TEST_FAILED'],
    [null, 'TEST_ERROR'],
  ])('shows a failed test in red (%#)', async (reply, text) => {
    CrmAiAPI.getSettings.mockResolvedValue(savedKey());
    if (reply) CrmAiAPI.testConnection.mockResolvedValue(reply);
    else CrmAiAPI.testConnection.mockRejectedValue(new Error('offline'));
    const wrapper = await mountPage();

    await click(wrapper, 'ai-provider-test');

    const result = get(wrapper, 'ai-provider-test-result');
    expect(result.text()).toBe(`CRM_AI.PROVIDER.${text}`);
    expect(result.classes()).toContain('text-n-ruby-11');
  });

  it('removes the key only after confirming', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(savedKey());
    const wrapper = await mountPage();

    await click(wrapper, 'ai-provider-remove');
    expect(has(wrapper, 'ai-provider-confirm-remove')).toBe(true);
    await click(wrapper, 'ai-provider-remove-no');
    expect(has(wrapper, 'ai-provider-confirm-remove')).toBe(false);
    expect(CrmAiAPI.removeKey).not.toHaveBeenCalled();

    await click(wrapper, 'ai-provider-remove');
    await click(wrapper, 'ai-provider-remove-yes');

    expect(CrmAiAPI.removeKey).toHaveBeenCalledTimes(1);
    expect(alert).toHaveBeenCalledWith('CRM_AI.PROVIDER.REMOVED');
    expect(wrapper.emitted('saved')).toHaveLength(1);
    expect(has(wrapper, 'ai-provider-saved-key')).toBe(false);
    expect(has(wrapper, 'ai-provider-key')).toBe(true);
    expect(has(wrapper, 'ai-provider-not-ready')).toBe(true);
  });

  it('warns and blocks the key field when encryption is not set up', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      response({ settings: { encryption_available: false } })
    );
    const wrapper = await mountPage();

    expect(get(wrapper, 'ai-provider-encryption').text()).toBe(
      'CRM_AI.PROVIDER.ENCRYPTION_MISSING'
    );
    expect(input(wrapper, 'ai-provider-key').element.disabled).toBe(true);
  });

  it('shows the server message when saving fails', async () => {
    CrmAiAPI.updateSettings.mockRejectedValue({
      response: { data: { message: 'Key inválida' } },
    });
    const wrapper = await mountPage();

    await select(wrapper, 'ai-provider-select').setValue('gemini');
    await input(wrapper, 'ai-provider-key').setValue('ficticia-gemini-1234');
    await submit(wrapper);

    expect(get(wrapper, 'ai-provider-error').text()).toBe('Key inválida');
    expect(wrapper.emitted('saved')).toBeUndefined();
  });

  it('offers a retry when the settings fail to load', async () => {
    CrmAiAPI.getSettings.mockRejectedValueOnce(new Error('boom'));
    const wrapper = await mountPage();

    expect(has(wrapper, 'ai-provider-form')).toBe(false);
    await click(wrapper, 'ai-provider-retry');

    expect(CrmAiAPI.getSettings).toHaveBeenCalledTimes(2);
    expect(has(wrapper, 'ai-provider-form')).toBe(true);
  });
});
