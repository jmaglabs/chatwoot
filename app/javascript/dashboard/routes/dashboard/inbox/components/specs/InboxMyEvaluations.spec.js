import { mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import MyEvaluationsAPI from 'dashboard/api/myEvaluations';
import InboxMyEvaluations from '../InboxMyEvaluations.vue';

withFullI18n('pt_BR');

const account = vi.hoisted(() => ({ feature: true }));

vi.mock('dashboard/api/myEvaluations', () => ({
  default: { get: vi.fn() },
}));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
    isCloudFeatureEnabled: () => account.feature,
  }),
}));

// Fictional data only.
const rating = (id, extra = {}) => ({
  id,
  date: '2026-12-10',
  score: 7,
  channel: 'conversation',
  conversation_id: 100 + id,
  contact_name: `Contato Teste ${id}`,
  inbox_name: 'Caixa Teste',
  summary: `Resumo ${id}`,
  ...extra,
});

const PAYLOAD = {
  available: true,
  recent: { count: 12, average: 6.7, days: 30 },
  total: { count: 40, average: 7.4 },
  ratings: [rating(2), rating(1, { channel: 'call' })],
  meta: { count: 15, page: 1, pages: 3, per_page: 5 },
  coaching: {
    state: 'ready',
    suggestions: [{ title: 'Confirme o pedido', text: 'Repita o combinado.' }],
    generated_at: '2026-12-10T12:00:00Z',
    min_ratings: 3,
  },
};

const respond = (extra = {}) =>
  Promise.resolve({ data: { ...PAYLOAD, ...extra } });

const mountBlock = async (props = {}) => {
  const wrapper = mount(InboxMyEvaluations, {
    props,
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

const linkTo = (wrapper, attribute) =>
  wrapper
    .findAllComponents(RouterLinkStub)
    .find(link => link.attributes(attribute) !== undefined)
    ?.props('to');

describe('InboxMyEvaluations', () => {
  beforeEach(() => {
    account.feature = true;
    MyEvaluationsAPI.get.mockReset();
    MyEvaluationsAPI.get.mockImplementation(() => respond());
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('shows the averages, the suggestions and the latest ratings', async () => {
    const wrapper = await mountBlock();

    expect(MyEvaluationsAPI.get).toHaveBeenCalledWith(1);
    const average = wrapper.get('[data-evaluations-average]').text();
    expect(average).toContain('Média dos últimos 30 dias');
    expect(average).toContain('6,7');
    expect(average).toContain('12 avaliações');
    expect(average).toContain('Desde o começo: 7,4');
    expect(wrapper.text()).toContain('Confirme o pedido');
    expect(wrapper.text()).toContain('Repita o combinado.');
    const rows = wrapper.findAll('[data-evaluations-row]');
    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('Conversa #102 · Contato Teste 2');
    expect(rows[1].text()).toContain('Ligação · Contato Teste 1');
    expect(linkTo(wrapper, 'data-evaluations-row')).toEqual({
      name: 'activity_log_rating',
      params: { reviewId: 2 },
    });
    expect(linkTo(wrapper, 'data-evaluations-see-all').name).toBe(
      'activity_log_my_ratings'
    );
  });

  it('goes through the pages of the latest ratings', async () => {
    const wrapper = await mountBlock();
    MyEvaluationsAPI.get.mockImplementation(() =>
      respond({
        ratings: [rating(9)],
        meta: { count: 15, page: 2, pages: 3, per_page: 5 },
      })
    );

    expect(
      wrapper.get('[data-evaluations-previous]').attributes('disabled')
    ).toBeDefined();
    await wrapper.get('[data-evaluations-next]').trigger('click');
    await flushPromises();

    expect(MyEvaluationsAPI.get).toHaveBeenLastCalledWith(2);
    expect(wrapper.text()).toContain('Página 2 de 3');
    expect(wrapper.text()).toContain('Contato Teste 9');
  });

  it('shows all of them when there is none in the last 30 days', async () => {
    MyEvaluationsAPI.get.mockImplementation(() =>
      respond({ recent: { count: 0, average: null, days: 30 } })
    );
    const wrapper = await mountBlock();

    const average = wrapper.get('[data-evaluations-average]').text();
    expect(average).toContain('Sua média');
    expect(average).toContain('7,4');
    expect(wrapper.find('[data-evaluations-total]').exists()).toBe(false);
  });

  it('asks again while the AI writes, and stops when it is done', async () => {
    vi.useFakeTimers();
    MyEvaluationsAPI.get.mockImplementation(() =>
      respond({
        coaching: {
          state: 'writing',
          suggestions: [],
          generated_at: null,
          min_ratings: 3,
        },
      })
    );
    const wrapper = await mountBlock();
    expect(wrapper.find('[data-evaluations-writing]').exists()).toBe(true);

    MyEvaluationsAPI.get.mockImplementation(() => respond());
    await vi.advanceTimersByTimeAsync(5000);
    await flushPromises();

    expect(MyEvaluationsAPI.get).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-evaluations-writing]').exists()).toBe(false);
    expect(wrapper.text()).toContain('Confirme o pedido');

    await vi.advanceTimersByTimeAsync(60000);
    expect(MyEvaluationsAPI.get).toHaveBeenCalledTimes(2);
  });

  it('gives up asking after a minute', async () => {
    vi.useFakeTimers();
    MyEvaluationsAPI.get.mockImplementation(() =>
      respond({
        coaching: {
          state: 'writing',
          suggestions: [],
          generated_at: null,
          min_ratings: 3,
        },
      })
    );
    const wrapper = await mountBlock();

    await vi.advanceTimersByTimeAsync(10 * 60000);

    expect(MyEvaluationsAPI.get).toHaveBeenCalledTimes(13);
    expect(wrapper.find('[data-evaluations-writing]').exists()).toBe(false);
    expect(wrapper.get('[data-evaluations-slow]').text()).toContain(
      'A IA ainda está escrevendo'
    );
  });

  it('stops the spinner when asking again fails', async () => {
    vi.useFakeTimers();
    MyEvaluationsAPI.get.mockImplementation(() =>
      respond({
        coaching: {
          state: 'writing',
          suggestions: [],
          generated_at: null,
          min_ratings: 3,
        },
      })
    );
    const wrapper = await mountBlock();

    MyEvaluationsAPI.get.mockImplementation(() => Promise.reject(new Error()));
    await vi.advanceTimersByTimeAsync(5000);
    await flushPromises();

    expect(wrapper.find('[data-evaluations-writing]').exists()).toBe(false);
    expect(wrapper.find('[data-evaluations-slow]').exists()).toBe(true);
    expect(wrapper.findAll('[data-evaluations-row]')).toHaveLength(2);
  });

  it('keeps the pages usable while it asks again', async () => {
    vi.useFakeTimers();
    MyEvaluationsAPI.get.mockImplementation(() =>
      respond({
        coaching: {
          state: 'writing',
          suggestions: [],
          generated_at: null,
          min_ratings: 3,
        },
      })
    );
    const wrapper = await mountBlock();

    MyEvaluationsAPI.get.mockImplementation(() => new Promise(() => {}));
    await vi.advanceTimersByTimeAsync(5000);

    expect(MyEvaluationsAPI.get).toHaveBeenCalledTimes(2);
    expect(
      wrapper.get('[data-evaluations-next]').attributes('disabled')
    ).toBeUndefined();
    expect(wrapper.get('[data-evaluations-latest] ul').classes()).not.toContain(
      'opacity-60'
    );
  });

  it.each([
    ['few', 'As sugestões aparecem a partir de 3 avaliações.'],
    ['unavailable', 'A IA não conseguiu escrever as sugestões agora.'],
  ])('says why there is no suggestion (%s)', async (state, text) => {
    MyEvaluationsAPI.get.mockImplementation(() =>
      respond({
        coaching: {
          state,
          suggestions: [],
          generated_at: null,
          min_ratings: 3,
        },
      })
    );
    const wrapper = await mountBlock();

    expect(wrapper.text()).toContain(text);
  });

  it('says there is no rating yet', async () => {
    MyEvaluationsAPI.get.mockImplementation(() =>
      respond({ total: { count: 0, average: null }, ratings: [] })
    );
    const wrapper = await mountBlock();

    expect(wrapper.get('[data-evaluations-empty]').text()).toBe(
      'Você ainda não tem avaliações da IA.'
    );
    expect(wrapper.find('[data-evaluations-see-all]').exists()).toBe(false);
  });

  it('is not there for who may not see the ratings', async () => {
    MyEvaluationsAPI.get.mockResolvedValue({ data: { available: false } });
    const hidden = await mountBlock();
    expect(hidden.find('[data-my-evaluations]').exists()).toBe(false);

    MyEvaluationsAPI.get.mockRejectedValue({ response: { status: 403 } });
    const refused = await mountBlock();
    expect(refused.find('[data-my-evaluations]').exists()).toBe(false);
  });

  it('asks nothing without the AI agents', async () => {
    account.feature = false;
    const wrapper = await mountBlock();

    expect(MyEvaluationsAPI.get).not.toHaveBeenCalled();
    expect(wrapper.find('[data-my-evaluations]').exists()).toBe(false);
  });

  it('offers to try again after an error, and reloads on demand', async () => {
    MyEvaluationsAPI.get.mockRejectedValueOnce(new Error('boom'));
    const wrapper = await mountBlock();
    expect(wrapper.find('[data-evaluations-error]').exists()).toBe(true);

    await wrapper.get('[data-evaluations-error] button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-evaluations-average]').exists()).toBe(true);

    await wrapper.setProps({ reloadKey: 1 });
    await flushPromises();
    expect(MyEvaluationsAPI.get).toHaveBeenCalledTimes(3);
  });
});
