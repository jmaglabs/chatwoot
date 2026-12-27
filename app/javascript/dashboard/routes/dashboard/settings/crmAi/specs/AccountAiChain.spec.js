import { mount, flushPromises } from '@vue/test-utils';
import AccountAiChain from '../AccountAiChain.vue';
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
  default: { updateSettings: vi.fn(), useAccountAi: vi.fn() },
}));

// Fictional data only.
const key = (id, overrides = {}) => ({
  id,
  name: null,
  key_hint: `f4k${id}`,
  enabled: true,
  last_error_code: null,
  ...overrides,
});
const PROVIDERS = [
  {
    id: 'openai',
    models: ['gpt-6-luna', 'gpt-6-sol'],
    keys: [key(1), key(2, { name: 'Reserva' })],
  },
  { id: 'anthropic', models: ['claude-sonnet-5'], keys: [key(3)] },
  { id: 'gemini', models: ['gemini-3.5-flash'], keys: [] },
];
const link = (provider, keyId, model) => ({ provider, key_id: keyId, model });
const MAIN = link('openai', 1, 'gpt-6-luna');
const RESERVE = link('anthropic', 3, 'claude-sonnet-5');

const mountChain = (chain = [], accountAi = {}, providers = PROVIDERS) =>
  mount(AccountAiChain, {
    props: {
      settings: { ai_chain: chain },
      providers,
      accountAi: {
        ready: chain.length > 0,
        max: 10,
        used_by: [],
        others: [],
        ...accountAi,
      },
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
const save = async wrapper => {
  await get(wrapper, 'ai-chain-form').trigger('submit');
  await flushPromises();
};
const choices = wrapper =>
  all(wrapper, 'ai-chain-provider').map(item => item.element.value);

describe('Configurações da IA > main AI and reserves', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.updateSettings.mockResolvedValue({ data: { settings: {} } });
  });

  it('asks for a key first when the account has none', () => {
    const wrapper = mountChain([], {}, [PROVIDERS[2]]);

    expect(has(wrapper, 'ai-chain-no-key')).toBe(true);
    expect(has(wrapper, 'ai-chain-form')).toBe(false);
  });

  it('offers every saved key of every provider', async () => {
    const wrapper = mountChain();
    expect(has(wrapper, 'ai-chain-empty')).toBe(true);
    expect(has(wrapper, 'ai-chain-save')).toBe(false);

    await click(get(wrapper, 'ai-chain-add'));

    expect(
      get(wrapper, 'ai-chain-provider')
        .findAll('option')
        .slice(1)
        .map(option => option.text())
    ).toEqual([
      'OpenAI · ••••f4k1',
      'OpenAI · Reserva (••••f4k2)',
      'Anthropic · ••••f4k3',
    ]);
  });

  it('saves the main one and several reserves, in order', async () => {
    const wrapper = mountChain([MAIN]);
    const selects = [
      ['openai:2', 'gpt-6-sol'],
      ['anthropic:3', 'claude-sonnet-5'],
    ];
    await click(get(wrapper, 'ai-chain-add'));
    await click(get(wrapper, 'ai-chain-add'));
    await selects.reduce(async (before, [choice, model], index) => {
      await before;
      await all(wrapper, 'ai-chain-provider')[index + 1].setValue(choice);
      await all(wrapper, 'ai-chain-model')[index + 1].setValue(model);
    }, Promise.resolve());
    expect(
      all(wrapper, 'ai-chain-row').map(row => row.get('h4').text())
    ).toEqual([
      'CRM_AI.CHAIN.MAIN',
      'CRM_AI.CHAIN.RESERVE | 1',
      'CRM_AI.CHAIN.RESERVE | 2',
    ]);

    await save(wrapper);

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      ai_chain: [MAIN, link('openai', 2, 'gpt-6-sol'), RESERVE],
    });
    expect(wrapper.emitted('updated')).toHaveLength(1);
  });

  it('changes the order and takes one out', async () => {
    const wrapper = mountChain([MAIN, RESERVE]);
    expect(all(wrapper, 'ai-chain-up')[0].element.disabled).toBe(true);
    expect(all(wrapper, 'ai-chain-down')[1].element.disabled).toBe(true);
    expect(get(wrapper, 'ai-chain-save').element.disabled).toBe(true);

    await click(all(wrapper, 'ai-chain-up')[1]);
    expect(choices(wrapper)).toEqual(['anthropic:3', 'openai:1']);
    await save(wrapper);
    expect(CrmAiAPI.updateSettings).toHaveBeenLastCalledWith({
      ai_chain: [RESERVE, MAIN],
    });

    await click(all(wrapper, 'ai-chain-remove')[0]);
    await save(wrapper);
    expect(CrmAiAPI.updateSettings).toHaveBeenLastCalledWith({
      ai_chain: [MAIN],
    });
  });

  it('does not save a line without key or model, and shows what the server refused', async () => {
    const wrapper = mountChain([MAIN]);
    await click(get(wrapper, 'ai-chain-add'));
    await save(wrapper);
    expect(get(wrapper, 'ai-chain-error').text()).toBe(
      'CRM_AI.CHAIN.INCOMPLETE'
    );
    expect(CrmAiAPI.updateSettings).not.toHaveBeenCalled();

    CrmAiAPI.updateSettings.mockRejectedValue({
      response: { data: { message: 'Escolha repetida' } },
    });
    await all(wrapper, 'ai-chain-provider')[1].setValue('openai:1');
    await all(wrapper, 'ai-chain-model')[1].setValue('gpt-6-luna');
    await save(wrapper);
    expect(get(wrapper, 'ai-chain-error').text()).toBe('Escolha repetida');
    expect(choices(wrapper)).toEqual(['openai:1', 'openai:1']);
  });

  it('stops offering another reserve at the limit', () => {
    expect(has(mountChain([MAIN, RESERVE], { max: 2 }), 'ai-chain-add')).toBe(
      false
    );
  });

  it('repeats a long key name whole, for narrow screens', () => {
    const name = 'Conta reserva da agência';
    const wrapper = mountChain([MAIN, RESERVE], {}, [
      { ...PROVIDERS[0], keys: [key(1, { name })] },
      PROVIDERS[1],
    ]);
    expect(all(wrapper, 'ai-chain-key-name').map(item => item.text())).toEqual([
      `OpenAI · ${name} (••••f4k1)`,
    ]);
  });

  it('marks the key its provider refused', () => {
    const wrapper = mountChain([MAIN, RESERVE], {}, [
      {
        ...PROVIDERS[0],
        keys: [
          key(1, {
            last_error_code: 'unauthorized',
            last_error_at: '2026-12-27T12:00:00Z',
          }),
        ],
      },
      PROVIDERS[1],
    ]);

    expect(all(wrapper, 'ai-chain-refused')).toHaveLength(1);
    expect(all(wrapper, 'ai-chain-row')[0].text()).toContain(
      'CRM_AI.USAGE.ERROR_CODE.UNAUTHORIZED'
    );
  });

  it('switches everyone to the main AI only after confirming', async () => {
    CrmAiAPI.useAccountAi.mockResolvedValue({ data: { settings: {} } });
    const wrapper = mountChain([MAIN], {
      used_by: [{ kind: 'agent', id: 1, name: 'Suporte' }],
      others: [
        {
          kind: 'agent',
          id: 2,
          name: 'Vendas',
          provider: 'gemini',
          model: 'g',
        },
        { kind: 'router', id: 1, name: 'Triagem', provider: null, model: null },
      ],
    });
    expect(get(wrapper, 'ai-chain-followers').text()).toBe(
      'CRM_AI.CHAIN.FOLLOWERS | Suporte, CRM_AI.AGENTLESS.NAME'
    );
    expect(get(wrapper, 'ai-chain-others').text()).toBe(
      'CRM_AI.CHAIN.OTHERS | Vendas (Gemini · g), Triagem'
    );

    await click(get(wrapper, 'ai-chain-switch'));
    expect(CrmAiAPI.useAccountAi).not.toHaveBeenCalled();
    await click(get(wrapper, 'ai-chain-switch-no'));
    expect(has(wrapper, 'ai-chain-confirm-switch')).toBe(false);

    await click(get(wrapper, 'ai-chain-switch'));
    await click(get(wrapper, 'ai-chain-switch-yes'));
    expect(CrmAiAPI.useAccountAi).toHaveBeenCalledTimes(1);
    expect(wrapper.emitted('updated')).toHaveLength(1);
  });

  it('warns when agents follow a main AI that is gone', () => {
    const wrapper = mountChain([], { used_by: [{ name: 'Suporte' }] });
    expect(get(wrapper, 'ai-chain-stopped').text()).toBe(
      'CRM_AI.CHAIN.STOPPED | Suporte, CRM_AI.AGENTLESS.NAME'
    );
    expect(has(wrapper, 'ai-chain-users')).toBe(false);
  });

  it('says the Equipe de IA follows the main AI and stops without it', () => {
    expect(get(mountChain([MAIN]), 'ai-chain-followers').text()).toBe(
      'CRM_AI.CHAIN.FOLLOWERS | CRM_AI.AGENTLESS.NAME'
    );
    // A list whose only key is turned off.
    expect(
      get(mountChain([MAIN], { ready: false }), 'ai-chain-stopped').text()
    ).toBe('CRM_AI.CHAIN.STOPPED | CRM_AI.AGENTLESS.NAME');
    // Nothing chosen yet: the text of the empty list says it.
    const empty = mountChain();
    expect(has(empty, 'ai-chain-stopped')).toBe(false);
    expect(has(empty, 'ai-chain-empty')).toBe(true);
  });
});
