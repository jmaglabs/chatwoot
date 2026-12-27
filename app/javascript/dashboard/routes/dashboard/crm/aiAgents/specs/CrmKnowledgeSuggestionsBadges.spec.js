import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmKnowledgeSuggestionsAPI from 'dashboard/api/crmKnowledgeSuggestions';
import CrmKnowledgeSuggestions from '../components/CrmKnowledgeSuggestions.vue';

vi.mock('dashboard/composables/useAdmin', async () => {
  const { ref } = await import('vue');
  return { useAdmin: () => ({ isAdmin: ref(true) }) };
});

withFullI18n('pt_BR');

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmKnowledgeSuggestions', () => ({
  default: { get: vi.fn(), approve: vi.fn(), reject: vi.fn() },
}));

const KINDS = [
  ['knowledge', 'article', 'Artigo'],
  ['canned_response', 'reply', 'Resposta rápida'],
  ['company_memory', 'company', 'Memória da empresa'],
  ['instruction', 'instruction', 'Instrução para o agente Vendas'],
  ['contact_memory', 'memory', 'Nota sobre Bruna'],
];

const mountQueue = async () => {
  CrmKnowledgeSuggestionsAPI.get.mockResolvedValue({
    data: {
      payload: KINDS.map(([kind], index) => ({
        id: index + 1,
        kind,
        title: kind.endsWith('memory') ? null : 'titulo',
        content: 'Texto fictício.',
        status: 'pending',
        created_at: 1797465600,
        contact_name: 'Bruna',
        crm_ai_agent: { id: 4, name: 'Vendas' },
      })),
      history: [],
      meta: { pending: KINDS.length },
    },
  });
  const wrapper = mount(CrmKnowledgeSuggestions, {
    global: {
      stubs: { Spinner: true, Dialog: true, RouterLink: RouterLinkStub },
    },
  });
  await flushPromises();
  return wrapper;
};

const rowAt = (wrapper, index) =>
  wrapper.findAll('[data-testid="suggestion-row"]')[index];

describe('CrmKnowledgeSuggestions badges (pt-BR)', () => {
  it.each(KINDS)(
    'says what a %s suggestion saves, also while editing',
    async (kind, testId, label) => {
      const wrapper = await mountQueue();
      const index = KINDS.findIndex(row => row[0] === kind);
      const badge = `[data-testid="suggestion-${testId}-badge"]`;

      expect(
        rowAt(wrapper, index).findAll('[data-testid$="-badge"]')
      ).toHaveLength(1);
      expect(rowAt(wrapper, index).find(badge).text()).toBe(label);

      await rowAt(wrapper, index)
        .find('[data-testid="suggestion-edit"]')
        .trigger('click');
      expect(
        rowAt(wrapper, index).find('[data-testid="suggestion-form"]').exists()
      ).toBe(true);
      expect(
        rowAt(wrapper, index).findAll('[data-testid$="-badge"]')
      ).toHaveLength(1);
      expect(rowAt(wrapper, index).find(badge).text()).toBe(label);
    }
  );

  it('gives each kind its own color', async () => {
    const wrapper = await mountQueue();
    const colors = wrapper
      .findAll('[data-testid$="-badge"]')
      .map(badge => badge.classes().find(name => name.startsWith('bg-')));

    expect(new Set(colors).size).toBe(KINDS.length);
  });
});
