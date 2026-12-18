import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAdsAPI from 'dashboard/api/crmAds';
import { downloadCsvFile } from 'dashboard/helper/downloadHelper';
import AdsReport from '../AdsReport.vue';
import { chartDays } from '../helpers';

const alert = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmAds', () => ({
  default: { report: vi.fn(), reportCsv: vi.fn() },
}));
vi.mock('dashboard/helper/downloadHelper', () => ({
  downloadCsvFile: vi.fn(),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    template: '<header><slot name="tabs" /><slot name="actions" /></header>',
  },
}));
vi.mock('shared/components/charts/BarChart.vue', () => ({
  default: {
    name: 'BarChart',
    props: ['data', 'ariaLabel', 'formatValue'],
    template: '<div data-chart />',
  },
}));

withFullI18n('pt_BR');

// Fictitious numbers only.
const metrics = (over = {}) => ({
  spend: 100,
  impressions: 1000,
  clicks: 50,
  conversations: 10,
  leads: 4,
  sales: 2,
  sales_without_value: 0,
  sales_other_currency: 0,
  revenue: 350,
  return: 3.5,
  cost_per_conversation: 10,
  cost_per_lead: 25,
  cost_per_sale: 50,
  ...over,
});
const noReturn = metrics({
  conversations: 0,
  leads: 0,
  sales: 0,
  revenue: 0,
  return: null,
  cost_per_conversation: null,
  cost_per_lead: null,
  cost_per_sale: null,
});
const adAccount = (over = {}) => ({
  id: 3,
  platform: 'meta',
  name: 'Conta Exemplo',
  external_id: '1000000000000001',
  currency: 'BRL',
  time_zone: 'America/Sao_Paulo',
  time_zone_differs: false,
  enabled: true,
  sync_status: 'ok',
  last_synced_at: '2026-12-18T12:00:00Z',
  retry_at: null,
  history_loaded: true,
  history_from: '2025-12-18',
  ...over,
});
const data = (over = {}) => ({
  from: '2026-11-19',
  to: '2026-12-18',
  time_zone: 'America/Sao_Paulo',
  currency: 'BRL',
  currencies: ['BRL'],
  platform: null,
  platforms: ['meta'],
  ad_account_id: null,
  ad_accounts: [adAccount()],
  totals: metrics(),
  campaigns: [
    {
      id: 'c1',
      name: 'Campanha Exemplo',
      platform: 'meta',
      crm_ad_id: null,
      ...metrics(),
      adsets: [
        {
          id: 's1',
          name: 'Conjunto Exemplo',
          ...metrics(),
          ads: [
            {
              id: 'a1',
              name: 'Anúncio com conversa',
              crm_ad_id: 9,
              ...metrics(),
            },
            {
              id: 'a2',
              name: 'Anúncio sem conversa',
              crm_ad_id: null,
              ...noReturn,
            },
          ],
        },
      ],
    },
  ],
  unlinked: null,
  daily: [{ date: '2026-12-18', spend: 100, sales: 2, revenue: 350 }],
  ...over,
});

const mountReport = async (over = {}) => {
  CrmAdsAPI.report.mockResolvedValueOnce({ data: data(over) });
  const wrapper = mount(AdsReport, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};
const button = (wrapper, label) =>
  wrapper.findAll('button').find(item => item.text() === label);
// Intl puts a no-break space after R$.
const text = node => node.text().replace(/\u00a0/g, ' ');

describe('Ads report', () => {
  beforeEach(() => {
    CrmAdsAPI.report.mockReset();
    CrmAdsAPI.reportCsv.mockReset();
    downloadCsvFile.mockReset();
    alert.mockReset();
  });

  it('shows the totals and when the spend was read', async () => {
    const wrapper = await mountReport({
      totals: metrics({ sales_without_value: 1, sales_other_currency: 2 }),
    });

    expect(CrmAdsAPI.report).toHaveBeenCalledWith(
      { days: 30 },
      expect.any(AbortSignal)
    );
    const totals = text(wrapper.find('[data-testid="ads-report-totals"]'));
    expect(totals).toContain('R$ 100,00');
    expect(totals).toContain('3,5x');
    expect(totals).toContain('valor vendido ÷ gasto');
    expect(totals).toContain('1 sem valor no cartão');
    expect(wrapper.text()).toContain('Vendas em outra moeda: 2.');
    expect(wrapper.find('[data-testid="ads-updated"]').text()).toContain(
      'Gasto atualizado em'
    );
    expect(wrapper.find('[data-testid="ads-account"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ads-currency"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ads-platform"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('opens a campaign down to the ads, also the ones without conversations', async () => {
    const wrapper = await mountReport();
    expect(wrapper.findAll('[data-testid="ads-ad"]')).toHaveLength(0);

    const toggle = wrapper.find('[data-testid="ads-campaign"] button');
    expect(toggle.attributes('aria-expanded')).toBe('false');
    await toggle.trigger('click');

    expect(toggle.attributes('aria-expanded')).toBe('true');
    const ads = wrapper.findAll('[data-testid="ads-ad"]');
    expect(ads).toHaveLength(2);
    expect(ads[0].findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'crm_ad',
      params: { adId: 9 },
    });
    expect(ads[1].findComponent(RouterLinkStub).exists()).toBe(false);
    expect(text(ads[1].find('[data-testid="metric-spend"]'))).toContain(
      'R$ 100,00'
    );
    expect(ads[1].find('[data-testid="metric-return"]').text()).toContain('–');
    wrapper.unmount();
  });

  it('asks for the chosen dates, ad account and currency', async () => {
    const accounts = [
      adAccount(),
      adAccount({ id: 4, name: 'Conta em dólar', currency: 'USD' }),
    ];
    const wrapper = await mountReport({
      ad_accounts: accounts,
      currencies: ['BRL', 'USD'],
    });
    CrmAdsAPI.report.mockResolvedValue({
      data: data({
        ad_accounts: accounts,
        currencies: ['BRL', 'USD'],
        currency: 'USD',
      }),
    });
    const lastParams = () => CrmAdsAPI.report.mock.lastCall[0];

    await button(wrapper, 'USD').trigger('click');
    await flushPromises();
    expect(lastParams()).toEqual({ days: 30, currency: 'USD' });

    await button(wrapper, 'Datas').trigger('click');
    await flushPromises();
    expect(lastParams()).toEqual({
      from: '2026-11-19',
      to: '2026-12-18',
      currency: 'USD',
    });

    await wrapper.find('select').setValue(4);
    await flushPromises();
    expect(lastParams()).toEqual({
      from: '2026-11-19',
      to: '2026-12-18',
      ad_account_id: 4,
    });
    wrapper.unmount();
  });

  it('tells what is wrong with the reading of an ad account', async () => {
    const wrapper = await mountReport({
      ad_accounts: [
        adAccount({
          sync_status: 'access_lost',
          history_from: '2026-12-01',
          time_zone: 'America/New_York',
          time_zone_differs: true,
        }),
      ],
    });
    expect(wrapper.text()).toContain('não deixa mais ler esta conta');
    expect(wrapper.text()).toContain('gasto lido a partir de');
    expect(wrapper.text()).toContain('America/New_York');
    wrapper.unmount();

    const pending = await mountReport({
      ad_accounts: [
        adAccount({ sync_status: 'pending', last_synced_at: null }),
      ],
      campaigns: [],
    });
    expect(pending.find('[data-testid="ads-updated"]').text()).toContain(
      'ainda não foi lido'
    );
    expect(pending.text()).toContain('Nenhum gasto nem conversa de anúncio');
    pending.unmount();
  });

  it('filters by platform and tells which one each campaign is from', async () => {
    const both = {
      platforms: ['meta', 'google'],
      ad_accounts: [
        adAccount(),
        adAccount({
          id: 5,
          platform: 'google',
          name: 'Conta Google',
          sync_status: 'error',
        }),
      ],
      campaigns: [
        ...data().campaigns,
        {
          ...data().campaigns[0],
          id: 'c1',
          name: 'Campanha Google',
          platform: 'google',
        },
        {
          ...data().campaigns[0],
          id: 'c9',
          name: 'Máximo desempenho',
          platform: 'google',
          crm_ad_id: 15,
          adsets: [],
        },
      ],
    };
    const wrapper = await mountReport(both);
    const campaigns = wrapper.findAll('[data-testid="ads-campaign"]');
    expect(campaigns[0].text()).toContain('Campanha · Meta');
    expect(campaigns[1].text()).toContain('Campanha · Google');
    expect(wrapper.text()).toContain('a última leitura do Google');

    await campaigns[1].find('button').trigger('click');
    expect(campaigns[1].find('[data-testid="ads-adset"]').text()).toContain(
      'Grupo de anúncios'
    );
    // Google only gives the total of this one: nothing to open, one link.
    expect(campaigns[2].find('button').exists()).toBe(false);
    expect(
      campaigns[2].findComponent(RouterLinkStub).props('to').params
    ).toEqual({ adId: 15 });

    CrmAdsAPI.report.mockResolvedValue({
      data: data({ ...both, platform: 'google' }),
    });
    await wrapper.find('select').setValue(3);
    await flushPromises();
    await button(wrapper, 'Google').trigger('click');
    await flushPromises();
    expect(CrmAdsAPI.report.mock.lastCall[0]).toEqual({
      days: 30,
      platform: 'google',
    });
    wrapper.unmount();
  });

  it('lists apart the ads outside the chosen accounts', async () => {
    const wrapper = await mountReport({
      unlinked: {
        ads: [{ id: 'p1', name: null, crm_ad_id: 12, ...metrics() }],
        ...metrics(),
      },
    });
    const section = wrapper.find('[data-testid="ads-unlinked"]');
    expect(section.text()).toContain('ficam fora dos totais');
    expect(section.findComponent(RouterLinkStub).props('to').params).toEqual({
      adId: 12,
    });
    wrapper.unmount();
  });

  it('says when there is no ad account', async () => {
    const wrapper = await mountReport({ ad_accounts: [] });
    expect(wrapper.emitted('noAdAccounts')).toHaveLength(1);
    wrapper.unmount();
  });

  it('downloads the spreadsheet of the same period', async () => {
    const wrapper = await mountReport();
    CrmAdsAPI.reportCsv.mockResolvedValueOnce({ data: 'csv' });
    await wrapper.find('[data-testid="ads-export"]').trigger('click');
    await flushPromises();
    expect(CrmAdsAPI.reportCsv).toHaveBeenCalledWith({ days: 30 });
    expect(downloadCsvFile).toHaveBeenCalledWith(
      'anuncios-2026-11-19-2026-12-18.csv',
      'csv'
    );

    CrmAdsAPI.reportCsv.mockRejectedValueOnce(new Error('x'));
    await wrapper.find('[data-testid="ads-export"]').trigger('click');
    await flushPromises();
    expect(alert).toHaveBeenCalledTimes(1);
    wrapper.unmount();
  });

  it('never keeps the old numbers when another period fails', async () => {
    const wrapper = await mountReport();
    CrmAdsAPI.report.mockRejectedValueOnce(new Error('x'));
    await button(wrapper, '7 dias').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-testid="ads-report-totals"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[role="alert"]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('writes short values beside the chart and the full amount over a bar', async () => {
    const wrapper = await mountReport();
    const format = wrapper
      .findComponent({ name: 'BarChart' })
      .props('formatValue');
    const plain = value => value.replace(/\u00a0/g, ' ');
    expect(plain(format(200000, undefined, undefined))).toBe('200 mil');
    expect(plain(format(2500000, undefined, undefined))).toBe('2,5 mi');
    expect(plain(format(200000, {}, {}))).toBe('R$ 200.000,00');
    wrapper.unmount();
  });

  it('says which days it used when the dates cover more than 366 days', async () => {
    const wrapper = await mountReport();
    const notice = () => wrapper.find('[data-testid="ads-cut-period"]');
    CrmAdsAPI.report.mockResolvedValue({ data: data() });
    await button(wrapper, 'Datas').trigger('click');
    await flushPromises();
    expect(notice().exists()).toBe(false);

    CrmAdsAPI.report.mockResolvedValue({ data: data({ from: '2025-12-18' }) });
    await wrapper.find('input[type="date"]').setValue('2025-01-01');
    await flushPromises();
    expect(notice().text()).toMatch(/até 366 dias.*18.*2025.*18.*2026/);
    wrapper.unmount();
  });

  it('opens when no ad account has the currency of the report', async () => {
    const wrapper = await mountReport({
      ad_accounts: [adAccount({ currency: null })],
    });
    expect(wrapper.find('[data-testid="ads-updated"]').text()).toContain(
      'ainda não foi lido'
    );
    wrapper.unmount();
  });

  it('groups a long period by week in the chart', () => {
    const days = Array.from({ length: 100 }, (_, index) => ({
      date: `day-${index}`,
      spend: 0.1,
      revenue: 1,
    }));
    const weeks = chartDays(days);
    expect(weeks).toHaveLength(15);
    expect(weeks[1]).toEqual({ date: 'day-7', spend: 0.7, revenue: 7 });
    expect(chartDays(days.slice(0, 92))).toHaveLength(92);
  });
});
