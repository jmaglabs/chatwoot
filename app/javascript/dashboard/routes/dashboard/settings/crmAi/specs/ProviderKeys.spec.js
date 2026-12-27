import { mount, flushPromises } from '@vue/test-utils';
import ProviderKeys from '../ProviderKeys.vue';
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
    createKey: vi.fn(),
    createVoiceKey: vi.fn(),
    saveKey: vi.fn(),
    saveVoiceKey: vi.fn(),
    testConnection: vi.fn(),
    testVoiceKey: vi.fn(),
    removeKey: vi.fn(),
    removeVoiceKey: vi.fn(),
  },
}));

// Fictional data only: the hints are the last characters of fake keys.
const savedKey = (id, overrides = {}) => ({
  id,
  name: null,
  key_hint: `f4k${id}`,
  key_updated_at: '2026-12-17T12:00:00Z',
  api_base_url: null,
  enabled: true,
  last_error_code: null,
  last_error_at: null,
  ...overrides,
});
const providerWith = (keys, overrides = {}) => ({
  id: 'openai',
  models: ['gpt-6-luna'],
  key_present: keys.length > 0,
  key_hint: keys[0]?.key_hint ?? null,
  enabled: true,
  agents: [{ id: 5, name: 'Vendas' }],
  keys,
  ...overrides,
});
const mountKeys = (provider, { chain = [], usedBy = [], ...props } = {}) =>
  mount(ProviderKeys, {
    props: {
      provider,
      data: {
        settings: { ai_chain: chain },
        account_ai: { ready: chain.length > 0, used_by: usedBy, others: [] },
      },
      ...props,
    },
    global: { stubs: { Icon: true, Spinner: true } },
  });

const all = (wrapper, testId) => wrapper.findAll(`[data-testid="${testId}"]`);
const get = (wrapper, testId) => wrapper.get(`[data-testid="${testId}"]`);
const has = (wrapper, testId) => all(wrapper, testId).length > 0;
const click = async item => {
  await item.trigger('click');
  await flushPromises();
};
const field = (wrapper, testId) => {
  const item = get(wrapper, testId);
  return item.element.tagName === 'INPUT' ? item : item.get('input');
};

const TWO_KEYS = [savedKey(1), savedKey(2, { name: 'Reserva' })];
const link = (keyId, provider = 'openai') => ({
  provider,
  key_id: keyId,
  model: 'gpt-6-luna',
});

describe('Integrações > several keys of an AI provider', () => {
  beforeEach(() => vi.clearAllMocks());

  it('has only the form of the first key while there is none', () => {
    const wrapper = mountKeys(providerWith([]));

    expect(all(wrapper, 'ai-provider-openai')).toHaveLength(1);
    expect(has(wrapper, 'ai-provider-add-another')).toBe(false);
  });

  it('shows one card for each key, with its name and its end', () => {
    const wrapper = mountKeys(providerWith(TWO_KEYS));
    const cards = all(wrapper, 'ai-provider-openai');

    expect(cards.map(card => card.get('h4').text())).toEqual([
      'OpenAI',
      'Reserva',
    ]);
    expect(cards[0].text()).toContain('CRM_AI.PROVIDER.SAVED_KEY | f4k1');
    expect(cards[1].text()).toContain('CRM_AI.PROVIDER.SAVED_KEY | f4k2');
  });

  it('adds another key without touching the ones saved', async () => {
    const answer = { settings: {} };
    CrmAiAPI.createKey.mockResolvedValue({ data: answer });
    const wrapper = mountKeys(providerWith([savedKey(1)]));

    await click(get(wrapper, 'ai-provider-add-another'));
    await field(wrapper, 'ai-provider-key').setValue(' sk-ficticia-2 ');
    await field(wrapper, 'ai-provider-name').setValue('Reserva');
    await get(wrapper, 'ai-provider-form').trigger('submit');
    await flushPromises();

    expect(CrmAiAPI.createKey).toHaveBeenCalledWith({
      provider: 'openai',
      name: 'Reserva',
      api_key: 'sk-ficticia-2',
      api_base_url: null,
    });
    expect(CrmAiAPI.saveKey).not.toHaveBeenCalled();
    expect(wrapper.emitted('updated')).toEqual([[answer]]);
    expect(has(wrapper, 'ai-provider-form')).toBe(false);
  });

  it('needs the key itself, shows the refusal and can be cancelled', async () => {
    CrmAiAPI.createKey.mockRejectedValue({
      response: { data: { message: 'Esta chave já está cadastrada' } },
    });
    const wrapper = mountKeys(providerWith([savedKey(1)]));
    await click(get(wrapper, 'ai-provider-add-another'));

    await get(wrapper, 'ai-provider-form').trigger('submit');
    expect(get(wrapper, 'ai-provider-error').text()).toBe(
      'CRM_AI.PROVIDER.NEED_KEY'
    );
    expect(CrmAiAPI.createKey).not.toHaveBeenCalled();

    await field(wrapper, 'ai-provider-key').setValue('sk-ficticia-1');
    await get(wrapper, 'ai-provider-form').trigger('submit');
    await flushPromises();
    expect(get(wrapper, 'ai-provider-error').text()).toBe(
      'Esta chave já está cadastrada'
    );

    await click(get(wrapper, 'ai-provider-cancel'));
    expect(has(wrapper, 'ai-provider-form')).toBe(false);
    expect(has(wrapper, 'ai-provider-add-another')).toBe(true);
  });

  it('changes, tests and removes the key of that card alone', async () => {
    CrmAiAPI.saveKey.mockResolvedValue({ data: {} });
    CrmAiAPI.testConnection.mockResolvedValue({ data: { ok: true } });
    CrmAiAPI.removeKey.mockResolvedValue({ data: {} });
    const wrapper = mountKeys(providerWith(TWO_KEYS));
    const second = () => all(wrapper, 'ai-provider-openai')[1];

    await click(get(second(), 'ai-provider-test'));
    expect(CrmAiAPI.testConnection).toHaveBeenCalledWith(2);

    await click(get(second(), 'ai-provider-replace'));
    await field(second(), 'ai-provider-name').setValue('Backup');
    await get(second(), 'ai-provider-form').trigger('submit');
    await flushPromises();
    expect(CrmAiAPI.saveKey).toHaveBeenCalledWith(2, {
      name: 'Backup',
      api_base_url: null,
    });

    await click(get(second(), 'ai-provider-remove'));
    await click(get(second(), 'ai-provider-remove-yes'));
    expect(CrmAiAPI.removeKey).toHaveBeenCalledWith(2);
  });

  it('says who uses each key: the main one, a reserve and whoever chose the provider', () => {
    const wrapper = mountKeys(
      providerWith([savedKey(1), savedKey(2), savedKey(3)]),
      {
        chain: [link(2), link(1)],
        usedBy: [{ kind: 'agent', name: 'Suporte' }],
      }
    );

    expect(
      all(wrapper, 'ai-provider-used-by').map(item => item.text())
    ).toEqual([
      'CRM_AI.PROVIDER.USED_BY | CRM_AI.KEYS.RESERVE | 1',
      'CRM_AI.PROVIDER.USED_BY | Vendas, CRM_AI.KEYS.MAIN_OF | Suporte, CRM_AI.AGENTLESS.NAME',
      'CRM_AI.PROVIDER.NOT_USED',
    ]);
  });

  it('warns before removing whether the AI goes on with another key or stops', async () => {
    const covered = mountKeys(providerWith(TWO_KEYS), {
      chain: [link(1), link(2)],
    });
    await click(all(covered, 'ai-provider-remove')[0]);
    expect(get(covered, 'ai-provider-confirm-remove').text()).toContain(
      'CRM_AI.KEYS.CONFIRM_REMOVE_COVERED'
    );
    expect(has(covered, 'ai-provider-leaves-list')).toBe(true);

    const last = mountKeys(providerWith([savedKey(1)]), { chain: [link(1)] });
    await click(get(last, 'ai-provider-remove'));
    expect(get(last, 'ai-provider-confirm-remove').text()).toContain(
      'CRM_AI.PROVIDER.CONFIRM_REMOVE_USED'
    );
  });

  it('shows the key its provider refused until a test passes', async () => {
    CrmAiAPI.testConnection.mockResolvedValue({ data: { ok: true } });
    const wrapper = mountKeys(
      providerWith([
        savedKey(1, {
          last_error_code: 'unauthorized',
          last_error_at: '2026-12-27T12:00:00Z',
        }),
      ])
    );
    expect(get(wrapper, 'ai-provider-refused').text()).toContain(
      'CRM_AI.USAGE.ERROR_CODE.UNAUTHORIZED'
    );

    await click(get(wrapper, 'ai-provider-test'));
    expect(has(wrapper, 'ai-provider-refused')).toBe(false);
  });

  it('stops offering another one at the limit', () => {
    const keys = Array.from({ length: 10 }, (_, index) => savedKey(index + 1));
    expect(has(mountKeys(providerWith(keys)), 'ai-provider-add-another')).toBe(
      false
    );
  });

  it('adds another OpenRouter key through its own address', async () => {
    CrmAiAPI.createVoiceKey.mockResolvedValue({ data: {} });
    const wrapper = mountKeys(
      providerWith([savedKey(1)], { id: 'openrouter' }),
      { isOpenrouter: true }
    );
    await click(get(wrapper, 'ai-provider-add-another'));
    await field(wrapper, 'ai-voice-key').setValue('sk-or-ficticia');
    await get(wrapper, 'ai-voice-form').trigger('submit');
    await flushPromises();

    expect(CrmAiAPI.createVoiceKey).toHaveBeenCalledWith(
      expect.objectContaining({
        provider: 'openrouter',
        api_key: 'sk-or-ficticia',
      })
    );
    expect(CrmAiAPI.createKey).not.toHaveBeenCalled();
  });
});
