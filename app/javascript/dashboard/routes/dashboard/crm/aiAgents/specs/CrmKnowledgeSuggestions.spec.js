import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmKnowledgeSuggestionsAPI from 'dashboard/api/crmKnowledgeSuggestions';
import CrmKnowledgeSuggestions from '../components/CrmKnowledgeSuggestions.vue';

const adminRole = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => adminRole.value) }) };
});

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

const suggestion = (overrides = {}) => ({
  id: 1,
  title: 'Trocas',
  content: 'Até 30 dias com a nota.',
  status: 'pending',
  created_at: 1797465600,
  conversation_display_id: 42,
  ...overrides,
});

const reviewed = (overrides = {}) =>
  suggestion({
    status: 'approved',
    reviewed_at: 1797552000,
    reviewed_by: 'Ana',
    ...overrides,
  });

const mountQueue = async () => {
  const wrapper = mount(CrmKnowledgeSuggestions, {
    global: { stubs: { Spinner: true, RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

const rows = wrapper => wrapper.findAll('[data-testid="suggestion-row"]');
const listResponse = (payload, history = [], enabled = true) => ({
  data: {
    payload,
    history,
    meta: { self_learning_enabled: enabled, max_title: 150, max_content: 4000 },
  },
});

describe('CrmKnowledgeSuggestions', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    adminRole.value = true;
    CrmKnowledgeSuggestionsAPI.get.mockResolvedValue(
      listResponse([
        suggestion(),
        suggestion({ id: 2, title: 'Frete', conversation_display_id: null }),
      ])
    );
  });

  it('lists pending suggestions with the source conversation', async () => {
    const wrapper = await mountQueue();

    expect(rows(wrapper)).toHaveLength(2);
    const link = wrapper.findComponent(RouterLinkStub);
    expect(link.props('to')).toEqual({
      name: 'inbox_conversation',
      params: { conversation_id: 42 },
    });
    expect(rows(wrapper)[1].text()).toContain(
      'CRM_KNOWLEDGE_SUGGESTIONS.NO_CONVERSATION'
    );
    expect(
      wrapper
        .find('[data-testid="suggestions-toggle"]')
        .attributes('aria-checked')
    ).toBe('true');
  });

  it('approves as it is and hands the new article to the base', async () => {
    CrmKnowledgeSuggestionsAPI.approve.mockResolvedValue({
      data: {
        payload: reviewed(),
        knowledge_item: { id: 7, title: 'Trocas', active: true },
      },
    });
    const wrapper = await mountQueue();

    await wrapper.find('[data-testid="suggestion-approve"]').trigger('click');
    await flushPromises();

    expect(CrmKnowledgeSuggestionsAPI.approve).toHaveBeenCalledWith(1, {});
    expect(wrapper.emitted('approved')[0][0]).toMatchObject({ id: 7 });
    expect(rows(wrapper)).toHaveLength(1);
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_KNOWLEDGE_SUGGESTIONS.APPROVED'
    );
  });

  it('approves the edited text', async () => {
    CrmKnowledgeSuggestionsAPI.approve.mockResolvedValue({
      data: { payload: reviewed(), knowledge_item: { id: 7 } },
    });
    const wrapper = await mountQueue();

    await wrapper.find('[data-testid="suggestion-edit"]').trigger('click');
    await wrapper
      .find('textarea')
      .setValue('  Até 30 dias com a nota fiscal.  ');
    await wrapper.find('[data-testid="suggestion-form"]').trigger('submit');
    await flushPromises();

    expect(CrmKnowledgeSuggestionsAPI.approve).toHaveBeenCalledWith(1, {
      title: 'Trocas',
      content: 'Até 30 dias com a nota fiscal.',
    });
    expect(wrapper.find('[data-testid="suggestion-form"]').exists()).toBe(
      false
    );
  });

  it('rejects without adding an article and shows it in the history', async () => {
    CrmKnowledgeSuggestionsAPI.reject.mockResolvedValue({
      data: { payload: reviewed({ status: 'rejected' }) },
    });
    const wrapper = await mountQueue();

    await wrapper.find('[data-testid="suggestion-reject"]').trigger('click');
    await flushPromises();

    expect(wrapper.emitted('approved')).toBeUndefined();
    expect(rows(wrapper)).toHaveLength(1);
    await wrapper
      .find('[data-testid="suggestions-history-toggle"]')
      .trigger('click');
    const history = wrapper.findAll('[data-testid="suggestion-history-row"]');
    expect(history).toHaveLength(1);
    expect(history[0].text()).toContain(
      'CRM_KNOWLEDGE_SUGGESTIONS.STATUS_REJECTED'
    );
  });

  it('keeps the suggestion and warns when the review fails', async () => {
    CrmKnowledgeSuggestionsAPI.approve.mockRejectedValue({
      response: { data: { message: 'Esta sugestão já foi revisada.' } },
    });
    const wrapper = await mountQueue();

    await wrapper.find('[data-testid="suggestion-approve"]').trigger('click');
    await flushPromises();

    expect(rows(wrapper)).toHaveLength(2);
    expect(mocks.alert).toHaveBeenCalledWith('Esta sugestão já foi revisada.');
  });

  it('drops a suggestion someone else already reviewed', async () => {
    CrmKnowledgeSuggestionsAPI.approve.mockRejectedValue({
      response: {
        status: 422,
        data: {
          message: 'Esta sugestão já foi revisada.',
          attributes: ['status'],
        },
      },
    });
    const wrapper = await mountQueue();
    CrmKnowledgeSuggestionsAPI.get.mockResolvedValue(
      listResponse([suggestion({ id: 2, title: 'Frete' })], [reviewed()])
    );

    await wrapper.find('[data-testid="suggestion-approve"]').trigger('click');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith('Esta sugestão já foi revisada.');
    expect(rows(wrapper)).toHaveLength(1);
    expect(rows(wrapper)[0].text()).toContain('Frete');
    expect(CrmKnowledgeSuggestionsAPI.get).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-testid="suggestions-error"]').exists()).toBe(
      false
    );
  });

  it('warns in amber when learning is on but the CRM AI cannot run', async () => {
    const response = listResponse([]);
    response.data.meta.ai_blocked = 'no_budget';
    CrmKnowledgeSuggestionsAPI.get.mockResolvedValue(response);
    const wrapper = await mountQueue();

    const note = wrapper.find('[data-testid="suggestions-blocked"]');
    expect(note.text()).toBe('CRM_KNOWLEDGE_SUGGESTIONS.AI_BLOCKED');
    expect(note.classes()).toContain('text-n-amber-11');

    CrmAiAPI.updateSettings.mockResolvedValue({
      data: { settings: { self_learning_enabled: false } },
    });
    await wrapper.find('[data-testid="suggestions-toggle"]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-testid="suggestions-blocked"]').exists()).toBe(
      false
    );
  });

  it('turns learning on through the AI settings', async () => {
    CrmKnowledgeSuggestionsAPI.get.mockResolvedValue(
      listResponse([], [], false)
    );
    CrmAiAPI.updateSettings.mockResolvedValue({
      data: { settings: { self_learning_enabled: true } },
    });
    const wrapper = await mountQueue();

    expect(wrapper.find('[data-testid="suggestions-empty"]').text()).toBe(
      'CRM_KNOWLEDGE_SUGGESTIONS.EMPTY_OFF'
    );
    await wrapper.find('[data-testid="suggestions-toggle"]').trigger('click');
    await flushPromises();

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      self_learning_enabled: true,
    });
    expect(wrapper.find('[data-testid="suggestions-empty"]').text()).toBe(
      'CRM_KNOWLEDGE_SUGGESTIONS.EMPTY_ON'
    );
  });

  it('keeps the learning switch with administrators', async () => {
    adminRole.value = false;
    const wrapper = await mountQueue();

    const toggle = wrapper.find('[data-testid="suggestions-toggle"]');
    expect(toggle.attributes('disabled')).toBeDefined();
    await toggle.trigger('click');
    expect(CrmAiAPI.updateSettings).not.toHaveBeenCalled();
  });

  it('offers a retry when the queue cannot load', async () => {
    CrmKnowledgeSuggestionsAPI.get.mockRejectedValueOnce(new Error('down'));
    const wrapper = await mountQueue();

    expect(wrapper.find('[data-testid="suggestions-error"]').exists()).toBe(
      true
    );
    await wrapper
      .find('[data-testid="suggestions-error"] button')
      .trigger('click');
    await flushPromises();
    expect(rows(wrapper)).toHaveLength(2);
  });

  it('approves an edited note about the contact without touching the base', async () => {
    CrmKnowledgeSuggestionsAPI.get.mockResolvedValue(
      listResponse([
        suggestion({
          id: 5,
          kind: 'contact_memory',
          title: null,
          content: 'Prefere falar depois das 18h.',
          contact_name: 'Bruna',
        }),
      ])
    );
    CrmKnowledgeSuggestionsAPI.approve.mockResolvedValue({
      data: {
        payload: reviewed({ id: 5, kind: 'contact_memory' }),
        contact_memory: { id: 3, contact_id: 8 },
      },
    });
    const wrapper = await mountQueue();

    expect(wrapper.find('[data-testid="suggestion-memory-badge"]').text()).toBe(
      'CRM_KNOWLEDGE_SUGGESTIONS.MEMORY_FOR'
    );
    await wrapper.find('[data-testid="suggestion-edit"]').trigger('click');
    expect(wrapper.find('input[data-testid="suggestion-title"]').exists()).toBe(
      false
    );
    await wrapper.find('textarea').setValue('Prefere ligação depois das 18h.');
    await wrapper.find('[data-testid="suggestion-form"]').trigger('submit');
    await flushPromises();

    expect(CrmKnowledgeSuggestionsAPI.approve).toHaveBeenCalledWith(5, {
      content: 'Prefere ligação depois das 18h.',
    });
    expect(wrapper.emitted('approved')).toBeUndefined();
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_KNOWLEDGE_SUGGESTIONS.APPROVED_MEMORY'
    );
  });

  it('approves an edited company fact, without a title', async () => {
    CrmKnowledgeSuggestionsAPI.get.mockResolvedValue(
      listResponse([
        suggestion({
          id: 6,
          kind: 'company_memory',
          title: null,
          content: 'Atendemos das 9h às 18h.',
        }),
      ])
    );
    CrmKnowledgeSuggestionsAPI.approve.mockResolvedValue({
      data: {
        payload: reviewed({
          id: 6,
          kind: 'company_memory',
          title: null,
          content: 'Atendemos das 8h às 18h.',
        }),
        company_memory: { id: 3, content: 'Atendemos das 8h às 18h.' },
      },
    });
    const wrapper = await mountQueue();

    expect(
      wrapper.find('[data-testid="suggestion-company-badge"]').text()
    ).toBe('CRM_KNOWLEDGE_SUGGESTIONS.COMPANY_BADGE');
    await wrapper.find('[data-testid="suggestion-edit"]').trigger('click');
    expect(wrapper.find('input[data-testid="suggestion-title"]').exists()).toBe(
      false
    );
    expect(wrapper.find('textarea').attributes('maxlength')).toBe('300');
    await wrapper.find('textarea').setValue('Atendemos das 8h às 18h.');
    await wrapper.find('[data-testid="suggestion-form"]').trigger('submit');
    await flushPromises();

    expect(CrmKnowledgeSuggestionsAPI.approve).toHaveBeenCalledWith(6, {
      content: 'Atendemos das 8h às 18h.',
    });
    expect(wrapper.emitted('approved')).toBeUndefined();
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_KNOWLEDGE_SUGGESTIONS.APPROVED_COMPANY'
    );
    await wrapper
      .find('[data-testid="suggestions-history-toggle"]')
      .trigger('click');
    expect(
      wrapper.find('[data-testid="suggestion-history-title"]').text()
    ).toBe('CRM_KNOWLEDGE_SUGGESTIONS.COMPANY_HISTORY');
  });

  it('approves an edited instruction for the agent without touching the base', async () => {
    CrmKnowledgeSuggestionsAPI.get.mockResolvedValue(
      listResponse([
        suggestion({
          id: 9,
          kind: 'instruction',
          title: 'Pedidos de troca',
          content: 'Peça o número do pedido.',
          crm_ai_agent: { id: 4, name: 'Vendas' },
        }),
      ])
    );
    CrmKnowledgeSuggestionsAPI.approve.mockResolvedValue({
      data: {
        payload: reviewed({ id: 9, kind: 'instruction' }),
        crm_ai_agent: { id: 4, name: 'Vendas' },
      },
    });
    const wrapper = await mountQueue();

    expect(
      wrapper.find('[data-testid="suggestion-instruction-badge"]').text()
    ).toBe('CRM_KNOWLEDGE_SUGGESTIONS.INSTRUCTION_FOR');
    expect(rows(wrapper)[0].text()).toContain('Pedidos de troca');
    await wrapper.find('[data-testid="suggestion-edit"]').trigger('click');
    expect(wrapper.find('input[data-testid="suggestion-title"]').exists()).toBe(
      true
    );
    await wrapper
      .find('textarea')
      .setValue('  Peça o número do pedido antes.  ');
    await wrapper.find('[data-testid="suggestion-form"]').trigger('submit');
    await flushPromises();

    expect(CrmKnowledgeSuggestionsAPI.approve).toHaveBeenCalledWith(9, {
      title: 'Pedidos de troca',
      content: 'Peça o número do pedido antes.',
    });
    expect(wrapper.emitted('approved')).toBeUndefined();
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_KNOWLEDGE_SUGGESTIONS.APPROVED_INSTRUCTION'
    );
    expect(rows(wrapper)).toHaveLength(0);
  });
});
