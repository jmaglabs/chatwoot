import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmKnowledgeSuggestionsAPI from 'dashboard/api/crmKnowledgeSuggestions';
import CrmKnowledgeSuggestions from '../components/CrmKnowledgeSuggestions.vue';

const adminRole = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => adminRole.value) }) };
});

// Texts of the instruction suggestions in Brazilian Portuguese.
withFullI18n('pt_BR');

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAi', () => ({
  default: { updateSettings: vi.fn() },
}));
vi.mock('dashboard/api/crmKnowledgeSuggestions', () => ({
  default: { get: vi.fn(), approve: vi.fn(), reject: vi.fn() },
}));

const instruction = (overrides = {}) => ({
  id: 9,
  kind: 'instruction',
  title: 'Pedidos de troca',
  content: 'Em pedidos de troca, peça o número do pedido.',
  status: 'pending',
  created_at: 1797465600,
  conversation_display_id: 42,
  crm_ai_agent: { id: 4, name: 'Vendas' },
  ...overrides,
});

const mountQueue = async () => {
  const wrapper = mount(CrmKnowledgeSuggestions, {
    global: {
      stubs: { Spinner: true, Dialog: true, RouterLink: RouterLinkStub },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('CrmKnowledgeSuggestions instructions (pt-BR)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmKnowledgeSuggestionsAPI.get.mockResolvedValue({
      data: {
        payload: [instruction()],
        history: [
          instruction({
            id: 3,
            title: 'Prazo de entrega',
            status: 'approved',
            reviewed_at: 1797552000,
            reviewed_by: 'Ana',
          }),
        ],
        meta: { self_learning_enabled: true, max_instruction: 1000 },
      },
    });
  });

  it('shows the agent, the reason and the text that will be added', async () => {
    const wrapper = await mountQueue();
    const row = wrapper.find('[data-testid="suggestion-row"]');

    expect(
      row.find('[data-testid="suggestion-instruction-badge"]').text()
    ).toBe('Instrução para o agente Vendas');
    expect(row.text()).toContain('Pedidos de troca');
    expect(row.text()).toContain('Texto que será adicionado às instruções:');
    expect(row.find('[data-testid="suggestion-content-text"]').text()).toBe(
      'Em pedidos de troca, peça o número do pedido.'
    );
    expect(row.find('[data-testid="suggestion-memory-badge"]').exists()).toBe(
      false
    );

    await wrapper
      .find('[data-testid="suggestions-history-toggle"]')
      .trigger('click');
    expect(
      wrapper.find('[data-testid="suggestion-history-row"]').text()
    ).toContain('Instrução para o agente Vendas: Prazo de entrega');
    // Wraps in full on narrow screens instead of being cut.
    expect(
      wrapper.find('[data-testid="suggestion-history-title"]').classes()
    ).not.toContain('line-clamp-2');
  });

  it('labels the edit form and confirms the approval', async () => {
    CrmKnowledgeSuggestionsAPI.approve.mockResolvedValue({
      data: {
        payload: instruction({ status: 'approved' }),
        crm_ai_agent: { id: 4, name: 'Vendas' },
      },
    });
    const wrapper = await mountQueue();

    await wrapper.find('[data-testid="suggestion-edit"]').trigger('click');
    const form = wrapper.find('[data-testid="suggestion-form"]');
    expect(form.text()).toContain('Motivo');
    expect(form.text()).toContain('Texto a adicionar às instruções');
    expect(form.text()).toContain('Instrução para o agente Vendas');
    expect(
      wrapper.find('input[data-testid="suggestion-title"]').element.value
    ).toBe('Pedidos de troca');

    await form.trigger('submit');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith(
      'Texto adicionado às instruções do agente Vendas.'
    );
  });

  it('explains the suggestions in the hint', async () => {
    const wrapper = await mountQueue();

    expect(wrapper.text()).toContain(
      'sugere o que acrescentar às instruções desse agente'
    );
  });
});
