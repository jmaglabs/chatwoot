import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CallReportsAPI from 'dashboard/api/callReports';
import CallReports from '../CallReports.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
vi.mock('dashboard/api/callReports', () => ({ default: { get: vi.fn() } }));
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

// Fictitious numbers only.
const report = (overrides = {}) => ({
  days: 30,
  since: '2026-11-17T12:00:00Z',
  ever: true,
  totals: {
    calls: 10,
    inbound: 7,
    outbound: 3,
    answered: 6,
    missed: 3,
    rejected: 1,
    failed: 0,
    answer_rate: 60,
    live_now: 0,
    avg_duration: 150,
    total_duration: 900,
  },
  inbound: { calls: 7, answered: 4, missed: 3, rejected: 0 },
  outbound: { calls: 3, answered: 2, missed: 0, rejected: 1 },
  agents: [
    {
      id: 3,
      name: 'Ana',
      calls: 5,
      answered: 4,
      outbound: 1,
      total_duration: 600,
      avg_duration: 150,
    },
  ],
  daily: [
    { date: '2026-12-16', inbound: 3, outbound: 1, missed: 1 },
    { date: '2026-12-17', inbound: 4, outbound: 2, missed: 2 },
  ],
  ...overrides,
});

const mountPage = () =>
  mount(CallReports, {
    global: { stubs: { RouterLink: RouterLinkStub, BackButton: true } },
  });

describe('Calls report', () => {
  beforeEach(() => {
    CallReportsAPI.get.mockReset();
    denied.clear();
  });

  it('leads to the list of all calls', async () => {
    CallReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    const link = wrapper
      .findAllComponents(RouterLinkStub)
      .find(item => item.text() === 'Ver todas as ligações');
    expect(link.props('to')).toMatchObject({ name: 'call_log' });
  });

  it('does not lead to the list without access to it', async () => {
    denied.add('call_view');
    CallReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).not.toContain('Ver todas as ligações');
  });

  it('shows volume, unanswered calls, length and the daily chart', async () => {
    CallReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    expect(CallReportsAPI.get).toHaveBeenCalledWith(
      expect.objectContaining({ days: 30 }),
      expect.anything()
    );
    expect(wrapper.find('[data-testid="stat-calls"]').text()).toContain(
      '7 recebidas · 3 feitas'
    );
    expect(wrapper.find('[data-testid="stat-answered"]').text()).toContain(
      '60% das encerradas'
    );
    expect(wrapper.find('[data-testid="stat-missed"]').text()).toContain('3');
    expect(wrapper.find('[data-testid="stat-avg_duration"]').text()).toContain(
      '2 min'
    );
    // Failures and live calls show only when there is one.
    expect(wrapper.find('[data-testid="stat-failed"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="stat-live_now"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="report-daily-legend"]').text()).toMatch(
      /Recebidas.*Feitas.*Sem resposta/
    );
  });

  it('splits received and made calls and lists who took them', async () => {
    CallReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    const rows = wrapper.findAll('[data-testid="breakdown-row"]');
    expect(rows[0].text()).toContain('o cliente ligou');
    expect(rows[1].text()).toContain('a equipe ligou');
    expect(rows[2].text()).toContain('Ana');
  });

  it('paints failures red and live calls amber', async () => {
    CallReportsAPI.get.mockResolvedValue({
      data: report({
        totals: { ...report().totals, failed: 2, live_now: 1 },
      }),
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-testid="stat-failed"]').html()).toContain(
      'text-n-ruby-11'
    );
    expect(wrapper.find('[data-testid="stat-live_now"]').html()).toContain(
      'text-n-amber-11'
    );
  });

  it('explains how to turn calls on when the account never had one', async () => {
    CallReportsAPI.get.mockResolvedValue({
      data: report({ ever: false, agents: [] }),
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Nenhuma ligação ainda');
    expect(wrapper.find('[data-testid="stat-calls"]').exists()).toBe(false);
    // No period tabs: there is nothing to filter yet.
    expect(
      wrapper.findAll('button').some(button => button.text() === '7 dias')
    ).toBe(false);
    const link = wrapper
      .findAllComponents(RouterLinkStub)
      .find(item => item.props('to').name === 'settings_inbox_list');
    expect(link).toBeTruthy();
  });

  it('hides the old numbers and warns under the tabs when a new period fails', async () => {
    CallReportsAPI.get.mockResolvedValueOnce({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    CallReportsAPI.get.mockRejectedValueOnce(new Error('falhou'));
    const tab90 = wrapper
      .findAll('button')
      .find(button => button.text() === '90 dias');
    await tab90.trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-testid="stat-calls"]').exists()).toBe(false);
    const error = wrapper.find('[data-testid="report-load-error"]');
    expect(error.element.previousElementSibling.contains(tab90.element)).toBe(
      true
    );

    CallReportsAPI.get.mockResolvedValueOnce({ data: report({ days: 90 }) });
    await error.find('button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-testid="stat-calls"]').exists()).toBe(true);
  });

  it('counts the calls of each path of the call menu', async () => {
    CallReportsAPI.get.mockResolvedValue({
      data: report({
        menu_options: [
          {
            path: '1 · Vendas',
            calls: 4,
            answered: 3,
            missed: 1,
            voicemail: 1,
            forwarded: 0,
          },
          {
            path: null,
            calls: 1,
            answered: 0,
            missed: 1,
            voicemail: 0,
            forwarded: 0,
          },
        ],
      }),
    });
    const wrapper = mountPage();
    await flushPromises();
    const section = wrapper.find('[data-testid="calls-menu-options"]');
    expect(section.text()).toContain('Por opção do menu');
    const rows = section.findAll('[data-testid="breakdown-row"]');
    expect(rows[0].text()).toContain('1 · Vendas');
    expect(rows[0].text()).toContain('Recados');
    expect(rows[0].text()).not.toContain('Encaminhadas');
    expect(rows[1].text()).toContain('Sem escolha');
  });

  it('has no menu section without calls through a menu', async () => {
    CallReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();
    expect(wrapper.find('[data-testid="calls-menu-options"]').exists()).toBe(
      false
    );
  });
});
