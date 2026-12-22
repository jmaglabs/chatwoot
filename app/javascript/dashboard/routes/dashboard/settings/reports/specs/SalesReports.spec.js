import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import SalesReportsAPI from 'dashboard/api/salesReports';
import SalesReports from '../SalesReports.vue';

vi.mock('dashboard/api/salesReports', () => ({ default: { get: vi.fn() } }));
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
  totals: {
    created: 14,
    open: 9,
    won: 2,
    lost: 1,
    win_rate: 66.7,
    avg_time_to_win: 172800,
  },
  funnels_count: 1,
  funnels: [
    {
      id: 5,
      name: 'Vendas',
      created: 14,
      open: 9,
      won: 2,
      lost: 1,
      win_rate: 66.7,
      avg_time_to_win: 172800,
      bottleneck_stage_id: 11,
      stages: [
        {
          id: 10,
          name: 'Novo',
          color: '#3B82F6',
          kind: 'open',
          count: 6,
          conversion_rate: 50,
          avg_time_in_stage: 3600,
        },
        {
          id: 11,
          name: 'Proposta',
          color: '#F59E0B',
          kind: 'open',
          count: 3,
          conversion_rate: null,
          avg_time_in_stage: 86400,
        },
        {
          id: 12,
          name: 'Ganho',
          color: '#10B981',
          kind: 'won',
          count: 2,
          conversion_rate: null,
          avg_time_in_stage: null,
        },
      ],
    },
  ],
  leads: {
    total: 8,
    with_deal: 4,
    won: 2,
    by_origin: { rule: 5, manual: 1, lead_source: 2 },
    by_rule: [
      { id: 1, name: 'Anúncio do Instagram', count: 4 },
      { id: null, name: null, count: 1 },
    ],
    by_source: [{ id: 2, name: 'Formulário do site', count: 2 }],
  },
  ads: null,
  daily: [
    { date: '2026-12-16', leads: 3, created: 2, won: 0 },
    { date: '2026-12-17', leads: 1, created: 0, won: 1 },
  ],
  ...overrides,
});

const mountPage = () =>
  mount(SalesReports, {
    global: { stubs: { RouterLink: RouterLinkStub, BackButton: true } },
  });

describe('Sales report', () => {
  beforeEach(() => SalesReportsAPI.get.mockReset());

  it('shows the funnel totals, the chart and each stage', async () => {
    SalesReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    expect(SalesReportsAPI.get).toHaveBeenCalledWith(
      expect.objectContaining({ days: 30 }),
      expect.anything()
    );
    expect(wrapper.find('[data-testid="stat-created"]').text()).toContain('14');
    expect(wrapper.find('[data-testid="stat-win_rate"]').text()).toContain(
      '66,7%'
    );
    expect(wrapper.find('[data-testid="stat-time_to_win"]').text()).toContain(
      '2 d'
    );
    expect(
      wrapper.findComponent({ name: 'BarChart' }).props('data').categories
    ).toEqual(['16/12', '17/12']);
    expect(wrapper.find('[data-testid="sales-daily-legend"]').text()).toMatch(
      /Leads.*Cards novos.*Ganhos/
    );

    const stages = wrapper.findAll('[data-testid="funnel-stage"]');
    expect(stages).toHaveLength(3);
    expect(stages[0].text()).toContain('50% avançam');
    expect(stages[0].text()).toContain('1 h em média na etapa');
    // The bottleneck is the open stage where cards stay the longest.
    expect(stages[1].find('[data-testid="funnel-bottleneck"]').exists()).toBe(
      true
    );
    expect(stages[0].find('[data-testid="funnel-bottleneck"]').exists()).toBe(
      false
    );
    const link = wrapper
      .findAllComponents(RouterLinkStub)
      .find(item => item.props('to').name === 'crm_funnel');
    expect(link.props('to').params).toEqual({ funnelId: 5 });
  });

  it('shows where the leads came from, with removed rules named as such', async () => {
    SalesReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    const leads = wrapper.find('[data-testid="sales-leads"]');
    expect(leads.find('[data-testid="stat-leads_with_deal"]').text()).toContain(
      '50% dos leads'
    );
    expect(leads.find('[data-testid="stat-origin_rule"]').text()).toContain(
      '5'
    );
    expect(leads.text()).toContain('Anúncio do Instagram');
    expect(leads.text()).toContain('Regra removida');
    expect(leads.text()).toContain('Formulário do site');
  });

  it('shows who became a customer and the open leads now', async () => {
    SalesReportsAPI.get.mockResolvedValue({
      data: report({
        leads: {
          ...report().leads,
          by_origin: { rule: 5, manual: 1, lead_source: 1, prospector: 1 },
          customers: 2,
          customers_by_origin: { rule: 1, prospector: 1 },
          pipeline: {
            open: 6,
            overdue: 2,
            without_next_step: 3,
            estimated_cents: 1250000,
            closing_cents: 500000,
          },
        },
      }),
    });
    const wrapper = mountPage();
    await flushPromises();

    const stat = key => wrapper.get(`[data-testid="stat-${key}"]`).text();
    expect(stat('leads_customers')).toContain('2');
    expect(stat('leads_customers')).toContain('25% dos leads');
    expect(stat('origin_prospector')).toContain('1 virou cliente');
    expect(stat('origin_manual')).not.toContain('cliente');
    expect(stat('pipeline_overdue')).toContain('2');
    expect(stat('pipeline_without_next_step')).toContain('3');
    expect(stat('pipeline_estimated')).toContain('12.500,00');
    expect(stat('pipeline_closing')).toContain('5.000,00');
  });

  it('works with an older answer without customers nor open leads', async () => {
    SalesReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    expect(
      wrapper.get('[data-testid="stat-leads_customers"]').text()
    ).toContain('0');
    expect(wrapper.find('[data-testid="sales-pipeline"]').exists()).toBe(false);
  });

  it('explains how the ads fill up when there is no click yet', async () => {
    SalesReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    const ads = wrapper.find('[data-testid="sales-ads"]');
    expect(ads.text()).toContain('Nenhum clique de anúncio ainda');
    expect(ads.find('[data-testid="stat-ads_clicks"]').exists()).toBe(false);
  });

  it('shows the ad numbers when there are clicks', async () => {
    SalesReportsAPI.get.mockResolvedValue({
      data: report({
        ads: { ads: 2, clicks: 9, contacts: 7, leads: 3, deals: 2, won: 1 },
      }),
    });
    const wrapper = mountPage();
    await flushPromises();

    const ads = wrapper.find('[data-testid="sales-ads"]');
    expect(ads.find('[data-testid="stat-ads_clicks"]').text()).toContain('9');
    expect(ads.find('[data-testid="stat-ads_won"]').text()).toContain('1');
    expect(ads.text()).toContain(
      'O gasto e o retorno ficam na página Anúncios'
    );
  });

  it('points to the funnels when the account has none', async () => {
    SalesReportsAPI.get.mockResolvedValue({
      data: report({ funnels_count: 0, funnels: [] }),
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Nenhum funil ainda');
    expect(wrapper.find('[data-testid="stat-created"]').exists()).toBe(false);
  });

  it('reloads with the chosen period and offers a retry on error', async () => {
    SalesReportsAPI.get.mockRejectedValueOnce(new Error('falhou'));
    const wrapper = mountPage();
    await flushPromises();
    expect(wrapper.find('[role="alert"]').exists()).toBe(true);

    SalesReportsAPI.get.mockResolvedValue({ data: report({ days: 7 }) });
    const tabs = wrapper.findAll('button');
    await tabs.find(button => button.text() === '7 dias').trigger('click');
    await flushPromises();
    expect(SalesReportsAPI.get).toHaveBeenLastCalledWith(
      expect.objectContaining({ days: 7 }),
      expect.anything()
    );
    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
  });

  it('hides the old numbers and warns under the tabs when a new period fails', async () => {
    SalesReportsAPI.get.mockResolvedValueOnce({ data: report() });
    const wrapper = mountPage();
    await flushPromises();
    expect(wrapper.find('[data-testid="stat-created"]').exists()).toBe(true);

    SalesReportsAPI.get.mockRejectedValueOnce(new Error('falhou'));
    const tab90 = wrapper
      .findAll('button')
      .find(button => button.text() === '90 dias');
    await tab90.trigger('click');
    await flushPromises();

    expect(SalesReportsAPI.get).toHaveBeenLastCalledWith(
      expect.objectContaining({ days: 90 }),
      expect.anything()
    );
    expect(wrapper.find('[data-testid="stat-created"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="sales-leads"]').exists()).toBe(false);
    const error = wrapper.find('[data-testid="report-load-error"]');
    // The warning sits right under the period tabs, not at the end of the page.
    expect(error.element.previousElementSibling.contains(tab90.element)).toBe(
      true
    );

    SalesReportsAPI.get.mockResolvedValueOnce({ data: report({ days: 90 }) });
    await error.find('button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-testid="report-load-error"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="stat-created"]').exists()).toBe(true);
  });

  it('shows spend and return per currency when the API sends them', async () => {
    SalesReportsAPI.get.mockResolvedValueOnce({
      data: report({
        ad_spend: [
          { currency: 'BRL', spend: 200, revenue: 500, return: 2.5, sales: 3 },
          { currency: 'USD', spend: 0, revenue: 0, return: null, sales: 0 },
        ],
      }),
    });
    const wrapper = mount(SalesReports, {
      global: { stubs: { RouterLink: RouterLinkStub } },
    });
    await flushPromises();
    const rows = wrapper.findAll('[data-testid="sales-ad-spend"]');
    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('200,00');
    expect(rows[0].text()).toContain('2,5x');
    expect(wrapper.text()).toContain('último anúncio clicado');
    wrapper.unmount();
  });
});
