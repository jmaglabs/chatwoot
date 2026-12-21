import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import EmailReportsAPI from 'dashboard/api/emailReports';
import EmailReports from '../EmailReports.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
vi.mock('dashboard/api/emailReports', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('shared/components/charts/BarChart.vue', () => ({
  default: {
    name: 'BarChart',
    props: ['data', 'ariaLabel'],
    template: '<div data-chart />',
  },
}));

withFullI18n('pt_BR');

const report = (overrides = {}) => ({
  days: 30,
  since: '2026-11-17T12:00:00Z',
  totals: {
    received: 12,
    sent: 9,
    failed: 1,
    threads: 5,
    first_response_avg: 600,
    first_response_count: 4,
    resolution_avg: 7500,
    resolution_count: 3,
  },
  awaiting: { count: 2, oldest_waiting_since: '2026-12-17T09:00:00Z' },
  by_inbox: [
    {
      id: 3,
      name: 'Contato',
      email: 'contato@exemplo.test',
      received: 12,
      sent: 9,
      awaiting: 2,
      first_response_avg: 600,
    },
  ],
  by_agent: [
    { id: 7, name: 'Ana', replies: 9, threads: 4, first_response_avg: null },
  ],
  daily: [
    { date: '2026-12-16', received: 3, sent: 1 },
    { date: '2026-12-17', received: 0, sent: 2 },
  ],
  ...overrides,
});

const inboxes = [
  { id: 3, name: 'Contato', channel_type: 'Channel::Email' },
  { id: 4, name: 'Vendas', channel_type: 'Channel::Email' },
  { id: 5, name: 'Site', channel_type: 'Channel::WebWidget' },
];

const mountPage = () => {
  const store = createStore({
    getters: { 'inboxes/getInboxes': () => inboxes },
    actions: { 'inboxes/get': vi.fn() },
  });
  return mount(EmailReports, {
    global: {
      plugins: [store],
      stubs: { RouterLink: RouterLinkStub, BackButton: true },
    },
  });
};

describe('Email report', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date('2026-12-17T12:00:00Z'));
    EmailReportsAPI.get.mockReset();
    denied.clear();
  });
  afterEach(() => vi.useRealTimers());

  it('shows the email numbers, what is waiting and the breakdowns', async () => {
    EmailReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    expect(EmailReportsAPI.get).toHaveBeenCalledWith(
      expect.objectContaining({ days: 30, inbox_id: undefined }),
      expect.anything()
    );
    const text = wrapper.text();
    expect(text).toContain('Esperando resposta agora');
    expect(text).toContain('2 conversas');
    expect(text).toContain('A mais antiga espera há 3 h.');
    expect(wrapper.find('[data-testid="stat-received"]').text()).toContain(
      '12'
    );
    expect(
      wrapper.find('[data-testid="stat-first_response"]').text()
    ).toContain('10 min');
    expect(wrapper.find('[data-testid="stat-resolution"]').text()).toContain(
      '2 h 5 min'
    );
    // A failure is red; with no failure the number stays neutral.
    expect(wrapper.find('[data-testid="stat-failed"] dd').classes()).toContain(
      'text-n-ruby-11'
    );
    expect(wrapper.find('[data-chart]').exists()).toBe(true);
    // Short dates fit the chart axis on a phone; the legend names the colors.
    expect(
      wrapper.findComponent({ name: 'BarChart' }).props('data').categories
    ).toEqual(['16/12', '17/12']);
    expect(wrapper.find('[data-testid="email-daily-legend"]').text()).toMatch(
      /Recebidos.*Enviados/
    );
    const rows = wrapper.findAll('[data-testid="breakdown-row"]');
    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('contato@exemplo.test');
    expect(rows[1].text()).toContain('Ana');
    expect(rows[1].text()).toContain('—');
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: 'webmail_dashboard',
    });
  });

  it('does not lead to the Webmail without access to it', async () => {
    denied.add('webmail_view');
    EmailReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.findComponent(RouterLinkStub).exists()).toBe(false);
  });

  it('offers only email inboxes in the filter and reloads with the choice', async () => {
    EmailReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    const options = wrapper.findAll('select option').map(o => o.text());
    expect(options).toEqual(['Todas as caixas de e-mail', 'Contato', 'Vendas']);
    await wrapper.find('select').setValue('4');
    await flushPromises();
    expect(EmailReportsAPI.get).toHaveBeenLastCalledWith(
      expect.objectContaining({ inbox_id: 4 }),
      expect.anything()
    );
  });

  it('tells when nothing is waiting and hides an empty chart', async () => {
    EmailReportsAPI.get.mockResolvedValue({
      data: report({
        awaiting: { count: 0, oldest_waiting_since: null },
        daily: [{ date: '2026-12-17', received: 0, sent: 0 }],
        totals: { ...report().totals, failed: 0 },
        by_agent: [],
      }),
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Nenhum e-mail esperando resposta.');
    expect(wrapper.find('[data-chart]').exists()).toBe(false);
    expect(
      wrapper.find('[data-testid="stat-failed"] dd').classes()
    ).not.toContain('text-n-ruby-11');
    expect(wrapper.text()).toContain(
      'Ninguém da equipe respondeu e-mails neste período.'
    );
  });

  it('explains how to start when the account has no email inbox', async () => {
    EmailReportsAPI.get.mockResolvedValue({
      data: report({ by_inbox: [], by_agent: [], daily: [] }),
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Nenhuma caixa de e-mail ainda');
    expect(wrapper.find('[data-testid="email-awaiting"]').exists()).toBe(false);
  });

  it('shows an error with a retry', async () => {
    EmailReportsAPI.get.mockRejectedValueOnce(new Error('boom'));
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Não foi possível carregar este relatório.'
    );
    EmailReportsAPI.get.mockResolvedValue({ data: report() });
    await wrapper
      .find('[data-testid="report-load-error"] button')
      .trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-testid="report-load-error"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="email-awaiting"]').exists()).toBe(true);
  });

  it('hides the old numbers and warns under the tabs when a new period fails', async () => {
    EmailReportsAPI.get.mockResolvedValueOnce({ data: report() });
    const wrapper = mountPage();
    await flushPromises();
    expect(wrapper.find('[data-testid="stat-received"]').exists()).toBe(true);

    EmailReportsAPI.get.mockRejectedValueOnce(new Error('boom'));
    const tab90 = wrapper
      .findAll('button')
      .find(button => button.text() === '90 dias');
    await tab90.trigger('click');
    await flushPromises();

    expect(EmailReportsAPI.get).toHaveBeenLastCalledWith(
      expect.objectContaining({ days: 90 }),
      expect.anything()
    );
    expect(wrapper.find('[data-testid="stat-received"]').exists()).toBe(false);
    const error = wrapper.find('[data-testid="report-load-error"]');
    expect(error.exists()).toBe(true);
    // The warning sits right under the filters, not at the end of the page.
    const errorElement = error.element;
    expect(errorElement.previousElementSibling.contains(tab90.element)).toBe(
      true
    );
  });
});
