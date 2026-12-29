import { computed } from 'vue';
import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import ConversationRatings from '../ConversationRatings.vue';

withFullI18n('pt_BR');

const state = vi.hoisted(() => ({ role: 'administrator' }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => computed(() => state.role),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAiAudit', () => ({ default: { reviews: vi.fn() } }));

const rating = (id, overrides = {}) => ({
  id,
  date: '2026-12-28',
  channel: 'conversation',
  status: 'rated',
  score: 8.5,
  handled_by: 'human',
  agent_name: 'Pessoa Exemplo',
  summary: `Resumo ${id}`,
  call_data: {},
  ...overrides,
});
const answers = ({ rated = [], unrated = [] }) =>
  CrmAiAuditAPI.reviews.mockImplementation(async ({ score }) => ({
    data: { payload: score === 'rated' ? rated : unrated },
  }));

const mountSection = async () => {
  const wrapper = mount(ConversationRatings, {
    props: { conversationId: 42 },
    global: {
      stubs: { RouterLink: RouterLinkStub, ConversationAiAnalysis: true },
    },
  });
  await flushPromises();
  return wrapper;
};
const items = wrapper => wrapper.findAll('[data-testid="conversation-rating"]');
const empty = wrapper =>
  wrapper.find('[data-testid="conversation-ratings-empty"]');

beforeEach(() => {
  vi.clearAllMocks();
  state.role = 'administrator';
});

describe('ConversationRatings', () => {
  it('lists the newest scores, each one opening its page, and the rest on demand', async () => {
    answers({
      rated: [
        rating(9),
        rating(8, { channel: 'call', handled_by: 'ai', agent_name: null }),
        rating(7),
        rating(6),
      ],
    });
    const wrapper = await mountSection();

    expect(CrmAiAuditAPI.reviews).toHaveBeenCalledTimes(1);
    expect(CrmAiAuditAPI.reviews).toHaveBeenCalledWith({
      conversation_id: 42,
      score: 'rated',
    });
    expect(items(wrapper)).toHaveLength(2);
    expect(items(wrapper)[0].text()).toContain('8,5');
    expect(items(wrapper)[0].text()).toContain('28/12/2026 · Pessoa Exemplo');
    expect(items(wrapper)[0].text()).toContain('Resumo 9');
    expect(items(wrapper)[1].text()).toContain('Ligação · 28/12/2026 · IA');
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'activity_log_rating',
      params: { reviewId: 9 },
    });

    const all = wrapper.find('[data-testid="conversation-ratings-all"]');
    expect(all.text()).toBe('Mostrar mais 2 avaliações');
    await all.trigger('click');
    expect(items(wrapper)).toHaveLength(4);
    expect(
      wrapper.find('[data-testid="conversation-ratings-all"]').exists()
    ).toBe(false);
  });

  it('says why there is no score', async () => {
    answers({
      unrated: [rating(5, { status: 'no_customer', score: null })],
    });
    const wrapper = await mountSection();

    expect(empty(wrapper).text()).toBe(
      'Sem nota em 28/12/2026: O cliente não escreveu neste atendimento, então ele não recebe nota.'
    );
    expect(wrapper.text()).not.toContain('Equipe de IA');
  });

  it('says there is none yet, and where to choose for administrators', async () => {
    answers({});
    const admin = await mountSection();
    expect(empty(admin).text()).toBe('Esta conversa ainda não tem nota.');
    expect(admin.text()).toContain('Equipe de IA › Curador');

    state.role = 'agent';
    const attendant = await mountSection();
    expect(empty(attendant).text()).toBe(
      'Nenhuma avaliação sua nesta conversa.'
    );
    expect(attendant.text()).not.toContain('Equipe de IA');
  });

  it('tells an attendant when the scores are not shared', async () => {
    state.role = 'agent';
    CrmAiAuditAPI.reviews.mockRejectedValue({ response: { status: 401 } });
    const wrapper = await mountSection();

    expect(empty(wrapper).text()).toBe('Só administradores veem as notas.');
    expect(
      wrapper.findComponent({ name: 'ConversationAiAnalysis' }).exists()
    ).toBe(true);
  });

  it('tries again after a failure', async () => {
    CrmAiAuditAPI.reviews.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountSection();
    answers({ rated: [rating(9)] });

    await wrapper
      .find('[data-testid="conversation-ratings-retry"]')
      .trigger('click');
    await flushPromises();

    expect(items(wrapper)).toHaveLength(1);
  });

  it('shows only the conversation opened last', async () => {
    let answerFirst;
    CrmAiAuditAPI.reviews.mockReturnValueOnce(
      new Promise(resolve => {
        answerFirst = resolve;
      })
    );
    const wrapper = await mountSection();
    answers({ rated: [rating(2)] });
    await wrapper.setProps({ conversationId: 43 });
    await flushPromises();
    answerFirst({ data: { payload: [rating(1)] } });
    await flushPromises();

    expect(items(wrapper)).toHaveLength(1);
    expect(items(wrapper)[0].text()).toContain('Resumo 2');
  });
});
