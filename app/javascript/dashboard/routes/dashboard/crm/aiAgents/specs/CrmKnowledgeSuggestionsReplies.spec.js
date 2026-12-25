import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmKnowledgeSuggestionsAPI from 'dashboard/api/crmKnowledgeSuggestions';
import CrmKnowledgeSuggestions from '../components/CrmKnowledgeSuggestions.vue';

const adminRole = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => adminRole.value) }) };
});

// Texts of the resposta rápida suggestions in Brazilian Portuguese.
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

const reply = (overrides = {}) => ({
  id: 12,
  kind: 'canned_response',
  title: 'horario',
  content: 'Atendemos de segunda a sexta, das 9h às 18h.',
  status: 'pending',
  created_at: 1797465600,
  conversation_display_id: 42,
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

describe('CrmKnowledgeSuggestions respostas rápidas (pt-BR)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmKnowledgeSuggestionsAPI.get.mockResolvedValue({
      data: {
        payload: [reply()],
        history: [
          reply({
            id: 3,
            title: 'pix',
            status: 'approved',
            reviewed_at: 1797552000,
            reviewed_by: 'Ana',
          }),
        ],
        meta: {
          self_learning_enabled: true,
          max_title: 200,
          max_reply_code: 30,
          max_reply: 1000,
        },
      },
    });
  });

  it('shows the badge, the shortcut with the "/" and the text', async () => {
    const wrapper = await mountQueue();
    const row = wrapper.find('[data-testid="suggestion-row"]');

    expect(row.find('[data-testid="suggestion-reply-badge"]').text()).toBe(
      'Resposta rápida'
    );
    expect(row.text()).toContain('/horario');
    expect(row.find('[data-testid="suggestion-content-text"]').text()).toBe(
      'Atendemos de segunda a sexta, das 9h às 18h.'
    );

    await wrapper
      .find('[data-testid="suggestions-history-toggle"]')
      .trigger('click');
    expect(
      wrapper.find('[data-testid="suggestion-history-row"]').text()
    ).toContain('Resposta rápida: /pix');
  });

  it('edits the shortcut within its limit and confirms the new reply', async () => {
    CrmKnowledgeSuggestionsAPI.approve.mockResolvedValue({
      data: {
        payload: reply({ status: 'approved', title: 'horario_loja' }),
        canned_response: { id: 7, short_code: 'horario_loja' },
      },
    });
    const wrapper = await mountQueue();

    await wrapper.find('[data-testid="suggestion-edit"]').trigger('click');
    const form = wrapper.find('[data-testid="suggestion-form"]');
    expect(form.text()).toContain('Atalho (sem a /)');
    expect(form.text()).toContain('Texto da resposta rápida');
    const title = wrapper.find('input[data-testid="suggestion-title"]');
    expect(title.element.value).toBe('horario');
    expect(title.attributes('maxlength')).toBe('30');

    await title.setValue('horario_loja');
    await form.trigger('submit');
    await flushPromises();

    expect(CrmKnowledgeSuggestionsAPI.approve).toHaveBeenCalledWith(
      12,
      expect.objectContaining({ title: 'horario_loja' })
    );
    expect(mocks.alert).toHaveBeenCalledWith(
      'Resposta rápida criada. Ela já aparece para a equipe ao digitar / na conversa.'
    );
    expect(wrapper.emitted('approved')).toBeUndefined();
  });

  it('names the respostas rápidas in the hint', async () => {
    const wrapper = await mountQueue();
    expect(wrapper.text()).toContain('respostas rápidas');
  });
});
