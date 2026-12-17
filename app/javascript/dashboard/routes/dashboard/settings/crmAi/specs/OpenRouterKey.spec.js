import { mount, flushPromises } from '@vue/test-utils';
import OpenRouterKey from '../OpenRouterKey.vue';
import CrmAiAPI from 'dashboard/api/crmAi';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmAi', () => ({
  default: {
    getSettings: vi.fn(),
    updateSettings: vi.fn(),
    testOpenRouter: vi.fn(),
    removeOpenRouterKey: vi.fn(),
  },
}));

// Fictional data only: the hint is the last characters of a fake key.
const response = (settings = {}) => ({
  data: {
    settings: {
      openrouter_api_key_present: false,
      openrouter_api_key_hint: null,
      openrouter_api_key_updated_at: null,
      encryption_available: true,
      ...settings,
    },
  },
});
const savedKey = () =>
  response({
    openrouter_api_key_present: true,
    openrouter_api_key_hint: 'r0ut',
    openrouter_api_key_updated_at: '2026-12-17T12:00:00Z',
  });

const mountSection = async () => {
  const wrapper = mount(OpenRouterKey, {
    global: { stubs: { Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};
const get = (wrapper, testId) => wrapper.get(`[data-testid="${testId}"]`);
const has = (wrapper, testId) =>
  wrapper.find(`[data-testid="${testId}"]`).exists();
const input = wrapper => wrapper.get('input[data-testid="ai-openrouter-key"]');
const click = async (wrapper, testId) => {
  await get(wrapper, testId).trigger('click');
  await flushPromises();
};

describe('AI settings OpenRouter key', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.getSettings.mockResolvedValue(response());
    CrmAiAPI.updateSettings.mockResolvedValue(savedKey());
    CrmAiAPI.removeOpenRouterKey.mockResolvedValue(response());
  });

  it('says the classifier is off without a key and asks for one', async () => {
    const wrapper = await mountSection();

    expect(get(wrapper, 'ai-openrouter-off').text()).toBe(
      'CRM_AI.OPENROUTER.OFF'
    );
    expect(input(wrapper).attributes('type')).toBe('password');

    await get(wrapper, 'ai-openrouter-form').trigger('submit');
    await flushPromises();

    expect(get(wrapper, 'ai-openrouter-error').text()).toBe(
      'CRM_AI.OPENROUTER.NEED_KEY'
    );
    expect(CrmAiAPI.updateSettings).not.toHaveBeenCalled();
  });

  it('saves only the trimmed key and then shows only its end', async () => {
    const wrapper = await mountSection();

    await input(wrapper).setValue('  fixture-openrouter-key-r0ut  ');
    await get(wrapper, 'ai-openrouter-form').trigger('submit');
    await flushPromises();

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      openrouter_api_key: 'fixture-openrouter-key-r0ut',
    });
    expect(alert).toHaveBeenCalledWith('CRM_AI.OPENROUTER.SAVED');
    expect(has(wrapper, 'ai-openrouter-key')).toBe(false);
    expect(get(wrapper, 'ai-openrouter-saved-key').text()).toContain(
      'CRM_AI.PROVIDER.SAVED_KEY'
    );
    expect(wrapper.text()).not.toContain('fixture-openrouter-key');
  });

  it('replaces the key, or keeps the saved one', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(savedKey());
    const wrapper = await mountSection();

    await click(wrapper, 'ai-openrouter-replace');
    expect(input(wrapper).element.value).toBe('');

    await click(wrapper, 'ai-openrouter-cancel-replace');
    expect(has(wrapper, 'ai-openrouter-saved-key')).toBe(true);
  });

  it.each([
    [{ ok: true }, 'CRM_AI.OPENROUTER.TEST_OK', 'text-n-teal-11'],
    [
      { ok: false, error_code: 'unauthorized' },
      'CRM_AI.PROVIDER.TEST_FAILED',
      'text-n-ruby-11',
    ],
  ])('tests the saved key (%j)', async (data, text, color) => {
    CrmAiAPI.getSettings.mockResolvedValue(savedKey());
    CrmAiAPI.testOpenRouter.mockResolvedValue({ data });
    const wrapper = await mountSection();

    await click(wrapper, 'ai-openrouter-test');

    const result = get(wrapper, 'ai-openrouter-test-result');
    expect(result.text()).toBe(text);
    expect(result.classes()).toContain(color);
  });

  it('removes the key only after confirmation', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(savedKey());
    const wrapper = await mountSection();

    await click(wrapper, 'ai-openrouter-remove');
    expect(CrmAiAPI.removeOpenRouterKey).not.toHaveBeenCalled();
    expect(get(wrapper, 'ai-openrouter-confirm-remove').text()).toContain(
      'CRM_AI.OPENROUTER.CONFIRM_REMOVE'
    );

    await click(wrapper, 'ai-openrouter-remove-yes');

    expect(CrmAiAPI.removeOpenRouterKey).toHaveBeenCalledTimes(1);
    expect(alert).toHaveBeenCalledWith('CRM_AI.OPENROUTER.REMOVED');
    expect(get(wrapper, 'ai-openrouter-off').exists()).toBe(true);
  });

  it('cannot take a key while the server has no encryption', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      response({ encryption_available: false })
    );
    const wrapper = await mountSection();

    expect(input(wrapper).attributes('disabled')).toBeDefined();
  });
});
