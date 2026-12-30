import { mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import NotificationsAPI from 'dashboard/api/notifications';
import MyPerformanceAPI from 'dashboard/api/myPerformance';
import InboxSummaryPanel from '../InboxSummaryPanel.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/api/notifications', () => ({
  default: { getSummary: vi.fn() },
}));

vi.mock('dashboard/api/myPerformance', () => ({
  default: {
    get: vi.fn().mockResolvedValue({ data: null }),
    getRatings: vi.fn(),
  },
}));

const SUMMARY = {
  unread: { total: 9, conversations: 5, emails: 3, mentions: 1 },
  assigned_to_me: 4,
  waiting: {
    count: 2,
    oldest_since: new Date(Date.now() - 3 * 3600 * 1000).toISOString(),
    buckets: [],
  },
  ai_alerts: 1,
  followups_today: 0,
};

const mountPanel = async (props = {}) => {
  const wrapper = mount(InboxSummaryPanel, {
    props,
    global: {
      stubs: {
        Icon: true,
        Dialog: true,
        RouterLink: RouterLinkStub,
        // Reads the account from the store; it has a spec of its own.
        InboxMyEvaluations: true,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const tile = (wrapper, key) => wrapper.get(`[data-summary-tile="${key}"]`);
const linkOf = (wrapper, key) =>
  wrapper
    .findAllComponents(RouterLinkStub)
    .find(link => link.attributes('data-summary-tile') === key)
    ?.props('to');

describe('InboxSummaryPanel', () => {
  beforeEach(() => {
    NotificationsAPI.getSummary.mockReset();
    MyPerformanceAPI.get.mockClear();
    NotificationsAPI.getSummary.mockResolvedValue({ data: SUMMARY });
  });

  it('shows the numbers that need attention', async () => {
    const wrapper = await mountPanel();

    expect(wrapper.findAll('[data-summary-tile]')).toHaveLength(8);
    expect(tile(wrapper, 'conversations').text()).toContain('Conversas');
    expect(tile(wrapper, 'conversations').text()).toContain('5');
    expect(tile(wrapper, 'emails').text()).toContain('3');
    expect(tile(wrapper, 'ai_alerts').text()).toContain('Alertas da IA');
    expect(tile(wrapper, 'waiting').text()).toContain('mais antiga: 3 h');
    expect(tile(wrapper, 'followups').text()).toContain('0');
  });

  it('opens the list with the filter of the card', async () => {
    const wrapper = await mountPanel();

    await tile(wrapper, 'followups').trigger('click');
    await tile(wrapper, 'emails').trigger('click');

    expect(wrapper.emitted('select')).toEqual([
      [{ tab: 'all', reasons: ['followup_today'] }],
      [{ tab: 'emails', reasons: [] }],
    ]);
  });

  it('opens the Conversas page from the cards that count conversations', async () => {
    const wrapper = await mountPanel();

    expect(linkOf(wrapper, 'unread')).toEqual({
      name: 'home',
      query: { summary: 'unread' },
    });
    expect(linkOf(wrapper, 'conversations')).toEqual({
      name: 'home',
      query: { summary: 'unread' },
    });
    expect(linkOf(wrapper, 'waiting')).toEqual({
      name: 'conversation_waiting',
    });
    expect(linkOf(wrapper, 'assigned')).toEqual({
      name: 'home',
      query: { summary: 'mine' },
    });
    expect(tile(wrapper, 'waiting').attributes('aria-label')).toBe(
      'Aguardando resposta: 2, mais antiga: 3 h. Abrir a página'
    );
    await tile(wrapper, 'waiting').trigger('click');
    expect(wrapper.emitted('select')).toBeUndefined();
  });

  it('links the cards of other pages to the page already filtered', async () => {
    NotificationsAPI.getSummary.mockResolvedValue({
      data: { ...SUMMARY, missed_calls: 3, ai_failures: 0 },
    });
    const wrapper = await mountPanel();

    expect(
      ['ai_alerts', 'missed_calls', 'ai_failures'].map(key =>
        linkOf(wrapper, key)
      )
    ).toEqual([
      { name: 'crm_attendance', query: { tab: 'guidance' } },
      { name: 'call_log', query: { situation: 'unreturned', period: 'week' } },
      { name: 'crm_ai_runs', query: { failures: '1' } },
    ]);
    const missed = tile(wrapper, 'missed_calls');
    expect(missed.text()).toContain('3');
    expect(missed.attributes('aria-label')).toBe(
      'Ligações perdidas: 3, sem retorno, 7 dias. Abrir a página'
    );
    expect(missed.attributes('aria-pressed')).toBeUndefined();
    await missed.trigger('click');
    expect(wrapper.emitted('select')).toBeUndefined();
  });

  it('opens the conversations whose WhatsApp window is about to close', async () => {
    NotificationsAPI.getSummary.mockResolvedValue({
      data: { ...SUMMARY, whatsapp_window: 2 },
    });
    const wrapper = await mountPanel();
    const card = tile(wrapper, 'whatsapp_window');

    expect(card.attributes('aria-label')).toBe(
      'Janela do WhatsApp: 2, fecham em até 1 h. Abrir a página'
    );
    expect(linkOf(wrapper, 'whatsapp_window')).toEqual({
      name: 'conversation_whatsapp_window',
    });
  });

  it('fills the last row with all the cards', async () => {
    NotificationsAPI.getSummary.mockResolvedValue({
      data: { ...SUMMARY, whatsapp_window: 2, missed_calls: 3, ai_failures: 0 },
    });
    const wrapper = await mountPanel();

    expect(wrapper.findAll('[data-summary-tile]')).toHaveLength(11);
    expect(tile(wrapper, 'ai_failures').classes()).toContain('last:col-span-2');
    expect(
      tile(wrapper, 'ai_failures').element.parentElement.className
    ).toContain('lg:grid-cols-6');
  });

  it('leaves out the cards without a number', async () => {
    NotificationsAPI.getSummary.mockResolvedValue({
      data: {
        ...SUMMARY,
        whatsapp_window: null,
        ai_alerts: null,
        missed_calls: null,
        ai_failures: null,
      },
    });
    const wrapper = await mountPanel();

    ['whatsapp_window', 'ai_alerts', 'missed_calls', 'ai_failures'].forEach(
      key =>
        expect(wrapper.find(`[data-summary-tile="${key}"]`).exists()).toBe(
          false
        )
    );
  });

  it('shows the number of the Webmail for who has email accounts', async () => {
    const wrapper = await mountPanel({ webmailUnread: 120 });
    const emails = tile(wrapper, 'emails');

    expect(emails.text()).toContain('120');
    expect(emails.text()).toContain('não lidos no Webmail');
    expect(linkOf(wrapper, 'emails')).toEqual({
      name: 'webmail_dashboard',
    });
  });

  it('says "não lidas" on the cards that count only unread', async () => {
    const wrapper = await mountPanel();

    ['conversations', 'mentions'].forEach(key => {
      expect(wrapper.get(`[data-summary-hint="${key}"]`).text()).toBe(
        'não lidas'
      );
    });
    expect(tile(wrapper, 'conversations').attributes('aria-label')).toContain(
      ', não lidas. Abrir a página'
    );
    expect(tile(wrapper, 'mentions').attributes('aria-label')).toContain(
      ', não lidas. Mostrar na lista'
    );
    expect(wrapper.get('[data-summary-hint="emails"]').text()).toBe(
      'avisos não lidos'
    );
    expect(tile(wrapper, 'unread').text()).toContain('Não lidas');
    expect(tile(wrapper, 'assigned').text()).not.toMatch(/não lid/i);
  });

  it('marks the card of the filter in use', async () => {
    const wrapper = await mountPanel({
      view: { tab: 'all', reasons: ['followup_today'], inboxId: null },
    });

    expect(tile(wrapper, 'followups').attributes('aria-pressed')).toBe('true');
    expect(tile(wrapper, 'emails').attributes('aria-pressed')).toBe('false');
  });

  it('goes back to "Tudo" from the marked card or the header', async () => {
    const wrapper = await mountPanel({
      view: { tab: 'mentions', reasons: [], inboxId: null },
    });

    expect(tile(wrapper, 'mentions').attributes('aria-label')).toContain(
      'ative de novo para mostrar tudo'
    );
    expect(wrapper.find('[data-view-all]').exists()).toBe(false);
    await tile(wrapper, 'mentions').trigger('click');
    await wrapper.get('[data-show-all]').trigger('click');

    expect(wrapper.emitted('select')).toEqual([
      [{ tab: 'all', reasons: [] }],
      [{ tab: 'all', reasons: [] }],
    ]);
  });

  it('says when nothing is filtered, open or hidden', async () => {
    const view = { tab: 'all', reasons: [], inboxId: null };
    const wrapper = await mountPanel({ view });

    expect(wrapper.get('[data-view-all]').text()).toBe('Mostrando tudo');
    expect(
      wrapper.find('[data-summary-tile][aria-pressed="true"]').exists()
    ).toBe(false);
    await wrapper.setProps({ collapsed: true });
    expect(wrapper.get('[data-view-all]').text()).toBe('Mostrando tudo');
  });

  it('does not load anything while hidden and asks to show it', async () => {
    const wrapper = await mountPanel({ collapsed: true });

    expect(NotificationsAPI.getSummary).not.toHaveBeenCalled();
    expect(MyPerformanceAPI.get).not.toHaveBeenCalled();
    expect(wrapper.find('[data-summary-tile]').exists()).toBe(false);
    expect(wrapper.find('[data-my-performance]').exists()).toBe(false);
    const toggle = wrapper.get('[data-summary-toggle]');
    expect(toggle.attributes('aria-expanded')).toBe('false');
    await toggle.trigger('click');
    expect(wrapper.emitted('toggle')).toHaveLength(1);
  });

  it('offers to try again when the numbers fail to load', async () => {
    NotificationsAPI.getSummary.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountPanel();

    expect(wrapper.get('[data-summary-error]').text()).toContain(
      'Não foi possível carregar o resumo.'
    );
    // The cards stay: they are the filter row of the page.
    expect(tile(wrapper, 'unread').text()).toContain('–');
    await wrapper.get('[data-summary-error] button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-summary-error]').exists()).toBe(false);
    expect(tile(wrapper, 'unread').text()).toContain('9');
  });

  it('shows "Meu desempenho" and reloads it with the refresh button only', async () => {
    const wrapper = await mountPanel({ refreshKey: 1 });

    expect(wrapper.find('[data-my-performance]').exists()).toBe(true);
    expect(MyPerformanceAPI.get).toHaveBeenCalledTimes(1);
    await wrapper.get('[data-summary-refresh]').trigger('click');
    await flushPromises();
    expect(MyPerformanceAPI.get).toHaveBeenCalledTimes(2);
    expect(NotificationsAPI.getSummary).toHaveBeenCalledTimes(2);
  });

  it('reloads after new notifications, once', async () => {
    vi.useFakeTimers();
    try {
      const wrapper = await mountPanel({ refreshKey: 1 });
      await wrapper.setProps({ refreshKey: 2 });
      await wrapper.setProps({ refreshKey: 3 });
      vi.advanceTimersByTime(1500);
      await flushPromises();

      expect(NotificationsAPI.getSummary).toHaveBeenCalledTimes(2);
    } finally {
      vi.useRealTimers();
    }
  });
});
