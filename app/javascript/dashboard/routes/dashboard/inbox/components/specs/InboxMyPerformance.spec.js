import { defineComponent, h } from 'vue';
import { mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import MyPerformanceAPI from 'dashboard/api/myPerformance';
import InboxMyPerformance from '../InboxMyPerformance.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/api/myPerformance', () => ({
  default: { get: vi.fn(), getRatings: vi.fn() },
}));

// Fictional data only.
const rating = (id, value, feedback, conversationId) => ({
  id,
  rating: value,
  feedback_message: feedback,
  created_at: Date.UTC(2026, 11, 10 + id, 12) / 1000,
  conversation_id: conversationId,
  contact: { id: 100 + id, name: `Contato Teste ${id}` },
});

const SUMMARY = {
  period: '7d',
  csat: { average: 3.7, satisfied_percent: 67, count: 3 },
  latest_ratings: [
    rating(3, 2, null, 31),
    rating(2, 4, 'Atendimento rápido', 22),
    rating(1, 5, 'Muito bom', 13),
  ],
  resolved_count: 4,
  avg_first_response_time: 90,
  avg_resolution_time: 3600,
  open_assigned_count: 2,
};

const EMPTY = {
  period: '24h',
  csat: { average: null, satisfied_percent: null, count: 0 },
  latest_ratings: [],
  resolved_count: 0,
  avg_first_response_time: null,
  avg_resolution_time: null,
  open_assigned_count: 0,
};

const openDialog = vi.fn();
const DialogStub = defineComponent({
  props: { title: { type: String, default: '' } },
  setup(props, { slots, expose }) {
    expose({ open: openDialog, close: vi.fn() });
    return () => h('div', { 'data-dialog': props.title }, slots.default?.());
  },
});

const mountBlock = async (props = {}) => {
  const wrapper = mount(InboxMyPerformance, {
    props,
    global: {
      stubs: { Dialog: DialogStub, RouterLink: RouterLinkStub },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('InboxMyPerformance', () => {
  beforeEach(() => {
    openDialog.mockClear();
    MyPerformanceAPI.get.mockReset();
    MyPerformanceAPI.getRatings.mockReset();
    MyPerformanceAPI.get.mockResolvedValue({ data: SUMMARY });
  });

  it('shows the CSAT and the numbers of the user for 7 days', async () => {
    const wrapper = await mountBlock();

    expect(MyPerformanceAPI.get).toHaveBeenCalledWith('7d');
    expect(wrapper.text()).toContain('Meu desempenho');
    expect(wrapper.text()).toContain('Só os seus números');
    const csat = wrapper.get('[data-my-csat]');
    expect(csat.text()).toContain('3,7');
    expect(csat.text()).toContain('/5');
    expect(csat.get('[role="img"]').attributes('aria-label')).toBe(
      'Nota média 3,7 de 5'
    );
    expect(wrapper.get('[data-my-satisfied]').text()).toMatch(
      /67% satisfeitos\s*·\s*3 avaliações/
    );
    expect(wrapper.get('[data-my-number="resolved"]').text()).toContain('4');
    expect(wrapper.get('[data-my-number="open_now"]').text()).toContain(
      'Abertas comigo agora'
    );
    expect(wrapper.get('[data-my-number="open_now"]').text()).toContain('2');
    expect(
      wrapper.get('[data-my-number="first_response"]').text()
    ).not.toContain('–');
    expect(
      wrapper.get('[data-my-period="7d"]').attributes('aria-pressed')
    ).toBe('true');
  });

  it('shows the calls only for who can use them', async () => {
    const wrapper = await mountBlock();
    expect(wrapper.find('[data-my-number="calls_answered"]').exists()).toBe(
      false
    );

    MyPerformanceAPI.get.mockResolvedValueOnce({
      data: { ...SUMMARY, calls: { answered: 5, talk_time: 754 } },
    });
    await wrapper.get('[data-my-period="30d"]').trigger('click');
    await flushPromises();

    const answered = wrapper.get('[data-my-number="calls_answered"]');
    expect(answered.text()).toContain('Ligações atendidas');
    expect(answered.text()).toContain('5');
    const talkTime = wrapper.get('[data-my-number="talk_time"]');
    expect(talkTime.text()).toContain('Tempo falado');
    expect(talkTime.text()).toContain('12 min');
  });

  it('lists the latest ratings with comment, contact and conversation', async () => {
    const wrapper = await mountBlock();
    const items = wrapper.findAll('[data-my-rating]');

    expect(items).toHaveLength(3);
    expect(items[0].text()).toContain('Sem comentário');
    expect(items[0].text()).toContain('Contato Teste 3');
    expect(items[0].get('[role="img"]').attributes('aria-label')).toBe(
      'Nota 2 de 5'
    );
    expect(items[1].text()).toContain('Atendimento rápido');
    expect(items[1].findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'inbox_conversation',
      params: { conversation_id: 22 },
    });
    expect(items[1].get('a').text()).toBe('#22');
  });

  it('reloads for the chosen period', async () => {
    const wrapper = await mountBlock();
    MyPerformanceAPI.get.mockResolvedValueOnce({ data: EMPTY });

    await wrapper.get('[data-my-period="24h"]').trigger('click');
    await flushPromises();

    expect(MyPerformanceAPI.get).toHaveBeenLastCalledWith('24h');
    expect(
      wrapper.get('[data-my-period="24h"]').attributes('aria-pressed')
    ).toBe('true');
    expect(wrapper.get('[data-my-empty]').text()).toBe(
      'Você ainda não recebeu avaliações neste período.'
    );
  });

  it('shows a friendly empty state without ratings', async () => {
    MyPerformanceAPI.get.mockResolvedValue({ data: EMPTY });
    const wrapper = await mountBlock();

    expect(wrapper.get('[data-my-empty]').exists()).toBe(true);
    expect(wrapper.find('[data-my-see-all]').exists()).toBe(false);
    expect(wrapper.find('[data-my-satisfied]').exists()).toBe(false);
    expect(wrapper.get('[data-my-csat]').text()).toContain(
      'Você ainda não recebeu avaliações neste período.'
    );
    expect(wrapper.find('[data-my-ratings]').exists()).toBe(false);
    expect(wrapper.get('[data-my-number="resolution"]').text()).not.toContain(
      'undefined'
    );
  });

  it('lists every rating of the period in "Ver todas"', async () => {
    MyPerformanceAPI.getRatings
      .mockResolvedValueOnce({
        data: {
          count: 3,
          page: 1,
          ratings: [rating(3, 2, null, 31), rating(2, 4, 'Ok', 22)],
        },
      })
      .mockResolvedValueOnce({
        data: { count: 3, page: 2, ratings: [rating(1, 5, 'Top', 13)] },
      });
    const wrapper = await mountBlock();

    await wrapper.get('[data-my-see-all]').trigger('click');
    await flushPromises();

    expect(openDialog).toHaveBeenCalled();
    expect(wrapper.get('[data-dialog]').attributes('data-dialog')).toBe(
      'Minhas avaliações · 7 dias'
    );
    expect(MyPerformanceAPI.getRatings).toHaveBeenCalledWith('7d', 1);
    const dialog = wrapper.get('[data-my-all-ratings]');
    expect(dialog.findAll('li')).toHaveLength(2);
    await wrapper.get('[data-my-load-more]').trigger('click');
    await flushPromises();
    expect(MyPerformanceAPI.getRatings).toHaveBeenLastCalledWith('7d', 2);
    expect(wrapper.get('[data-my-all-ratings]').findAll('li')).toHaveLength(3);
    expect(wrapper.find('[data-my-load-more]').exists()).toBe(false);
  });

  it('offers to try again when the numbers fail to load', async () => {
    MyPerformanceAPI.get.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountBlock();

    expect(wrapper.get('[data-my-error]').text()).toContain(
      'Não foi possível carregar seus números.'
    );
    expect(wrapper.get('[data-my-number="resolved"]').text()).toContain('–');
    await wrapper.get('[data-my-error] button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-my-error]').exists()).toBe(false);
    expect(wrapper.get('[data-my-csat]').text()).toContain('3,7');
  });

  it('reloads when the summary asks for it', async () => {
    const wrapper = await mountBlock({ reloadKey: 0 });

    await wrapper.setProps({ reloadKey: 1 });
    await flushPromises();

    expect(MyPerformanceAPI.get).toHaveBeenCalledTimes(2);
  });
});
