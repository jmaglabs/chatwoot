import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import EmailReportsAPI from 'dashboard/api/emailReports';
import { setReportChannelScope } from 'dashboard/helper/reportChannelScope';
import LiveReports from '../LiveReports.vue';

vi.mock('dashboard/api/emailReports', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));

withFullI18n('pt_BR');

const stub = name => ({
  name,
  props: ['title'],
  template: `<div data-stub="${name}">{{ title }}</div>`,
});

const mountPage = () =>
  mount(LiveReports, {
    global: {
      stubs: {
        RouterLink: RouterLinkStub,
        ReportChannelScopeSwitch: true,
        StatsLiveReportsContainer: stub('stats'),
        ConversationHeatmapContainer: stub('traffic'),
        ResolutionHeatmapContainer: stub('resolutions'),
        AgentLiveReportContainer: stub('agents'),
        TeamLiveReportContainer: stub('teams'),
      },
    },
  });

const stubs = wrapper =>
  wrapper.findAll('[data-stub]').map(el => el.attributes('data-stub'));

describe('Overview report', () => {
  afterEach(() => setReportChannelScope('channels'));

  it('keeps the chat cards for "Canais"', () => {
    setReportChannelScope('channels');
    const wrapper = mountPage();
    expect(stubs(wrapper)).toEqual([
      'stats',
      'traffic',
      'resolutions',
      'agents',
      'teams',
    ]);
    expect(wrapper.find('[data-testid="email-live"]').exists()).toBe(false);
  });

  it('shows the email numbers for "E-mail", with the email traffic', async () => {
    setReportChannelScope('email');
    EmailReportsAPI.get.mockResolvedValue({
      data: {
        totals: { received: 4, sent: 3, failed: 0 },
        awaiting: { count: 1, oldest_waiting_since: new Date().toISOString() },
        by_inbox: [
          { id: 1, name: 'Contato', email: 'a@exemplo.test', awaiting: 1 },
          { id: 2, name: 'Vendas', email: 'b@exemplo.test', awaiting: 0 },
        ],
      },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(EmailReportsAPI.get).toHaveBeenCalledWith(
      expect.objectContaining({ days: 1 }),
      expect.anything()
    );
    expect(stubs(wrapper)).toEqual(['traffic', 'resolutions']);
    expect(wrapper.find('[data-stub="traffic"]').text()).toBe(
      'Tráfego de e-mail'
    );
    const live = wrapper.find('[data-testid="email-live"]');
    expect(live.text()).toContain('Nas últimas 24 horas');
    expect(
      wrapper.find('[data-testid="stat-awaiting"] dd').classes()
    ).toContain('text-n-amber-11');
    expect(wrapper.findAll('[data-testid="breakdown-row"]')).toHaveLength(2);
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: 'email_reports',
    });
  });
});
