import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import ShortLinksAPI from 'dashboard/api/shortLinks';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import ShortLinksReportPage from '../pages/ShortLinksReportPage.vue';
import {
  LINKS_BASE,
  LIST_PATH,
  PageStub,
  REPORT_PATH,
  aLink,
  button,
  byId,
  linksRouter,
  linksStore,
  pending,
  speak,
} from './helpers';

vi.mock('dashboard/api/shortLinks', () => ({
  default: { report: vi.fn(), show: vi.fn() },
}));
// The chart draws on a canvas, which the test page does not have.
vi.mock('shared/components/charts/BarChart.vue', () => ({
  default: {
    name: 'BarChart',
    props: ['data', 'ariaLabel'],
    template: '<div data-chart />',
  },
}));

enableAutoUnmount(afterEach);

const ZONE = Intl.DateTimeFormat().resolvedOptions().timeZone;
const NOTE =
  'Robôs e as prévias que os aplicativos de mensagens geram ao receber um link não entram na contagem. O relatório não identifica quem clicou.';

// The seconds of a moment at the clock of who runs the specs, which is the
// clock the screen writes the dates with.
const at = (year, month, day, hour = 0) =>
  new Date(year, month - 1, day, hour).getTime() / 1000;

// A report as the API sends it. A real one has a line for each day.
const aReport = (changes = {}) => ({
  days: 30,
  since: at(2026, 12, 3),
  until: at(2027, 1, 1, 15),
  total: 45,
  by_day: [
    { date: '2026-12-30', clicks: 10 },
    { date: '2026-12-31', clicks: 30 },
    { date: '2027-01-01', clicks: 5 },
  ],
  sources: [
    { host: null, clicks: 25 },
    { host: 'instagram.com', clicks: 20 },
  ],
  devices: [
    { device: 'mobile', clicks: 5 },
    { device: 'desktop', clicks: 40 },
    { device: 'tablet', clicks: 0 },
    { device: 'other', clicks: 0 },
  ],
  links: [
    {
      id: 5,
      slug: 'promo',
      title: 'Promoção de inverno',
      short_url: `${LINKS_BASE}/promo`,
      clicks: 30,
    },
    {
      id: 6,
      slug: 'outro',
      title: null,
      short_url: `${LINKS_BASE}/outro`,
      clicks: 15,
    },
  ],
  campaigns: [{ name: 'inverno', clicks: 30 }],
  ...changes,
});

const noClicks = () =>
  aReport({
    total: 0,
    by_day: [
      { date: '2026-12-31', clicks: 0 },
      { date: '2027-01-01', clicks: 0 },
    ],
    sources: [],
    devices: [
      { device: 'mobile', clicks: 0 },
      { device: 'desktop', clicks: 0 },
      { device: 'tablet', clicks: 0 },
      { device: 'other', clicks: 0 },
    ],
    links: [],
    campaigns: [],
  });

const answer = payload => ({ data: { payload } });
const canceled = () =>
  Object.assign(new Error('canceled'), { name: 'CanceledError' });

const show = async ({ path = REPORT_PATH, locale = 'pt_BR' } = {}) => {
  speak(locale);
  const router = await linksRouter(path);
  const wrapper = mount(ShortLinksReportPage, {
    global: {
      plugins: [router, linksStore()],
      stubs: { CrmPageLayout: PageStub },
    },
  });
  await flushPromises();
  return { wrapper, router };
};

// What was asked from the server, without the signal that cancels it.
const asked = () =>
  ShortLinksAPI.report.mock.calls.map(([{ signal, ...params }]) => params);
const lastSignal = () => ShortLinksAPI.report.mock.calls.at(-1)[0].signal;

const card = (wrapper, key) => byId(wrapper, `stat-${key}`);
const cardOf = (wrapper, key) => [
  card(wrapper, key).get('dt').text(),
  card(wrapper, key).get('dd').text(),
];
const headings = wrapper => wrapper.findAll('h2').map(found => found.text());
const block = (wrapper, title) =>
  wrapper
    .findAll('section')
    .find(
      found => found.find('h2').exists() && found.get('h2').text() === title
    );
// The lines of a block: the name, what is under it and the number.
const lines = found =>
  found
    .findAll('[data-testid="breakdown-row"]')
    .map(row => [
      ...row.findAll('span').map(text => text.text()),
      row.get('dd').text(),
    ]);
const period = wrapper => wrapper.findComponent(TabBar);
const choosePeriod = async (wrapper, text) => {
  await button(wrapper, text).trigger('click');
  await flushPromises();
};

describe('ShortLinksReportPage', () => {
  beforeEach(() => {
    ShortLinksAPI.report.mockResolvedValue(answer(aReport()));
    ShortLinksAPI.show.mockResolvedValue(answer(aLink()));
  });

  describe('the report of every link', () => {
    it('asks for the last 30 days, at the clock of who reads', async () => {
      await show();

      expect(asked()).toEqual([{ days: 30, timezone: ZONE }]);
      expect(lastSignal()).toBeInstanceOf(AbortSignal);
      expect(ShortLinksAPI.show).not.toHaveBeenCalled();
    });

    it('names the screen and says which links it is about', async () => {
      const { wrapper } = await show();

      expect(wrapper.get('h1').text()).toBe('Relatório de cliques');
      expect(byId(wrapper, 'page-description').text()).toBe(
        'Quantas vezes os links foram abertos, de onde vieram os cliques e em que aparelho.'
      );
      expect(byId(wrapper, 'short-links-report-filter').exists()).toBe(false);
      expect(byId(wrapper, 'short-links-report-clear').exists()).toBe(false);
    });

    it('writes the first and the last day counted', async () => {
      const { wrapper } = await show();

      expect(byId(wrapper, 'short-links-report-dates').text()).toBe(
        'De 03/12/2026 até 01/01/2027'
      );
    });

    it('sums the clicks, the average of a day and the best day', async () => {
      const { wrapper } = await show();

      expect(cardOf(wrapper, 'total')).toEqual(['Cliques', '45']);
      // 45 clicks in the 30 days of the period.
      expect(cardOf(wrapper, 'average')).toEqual(['Média por dia', '1,5']);
      expect(card(wrapper, 'best').get('dt').text()).toBe('Melhor dia');
      expect(card(wrapper, 'best').get('dd').text()).toMatch(/^31 de dez\.?$/);
      expect(card(wrapper, 'best').get('span').text()).toBe('30 cliques');
    });

    it('takes the first of the days that tie as the best', async () => {
      ShortLinksAPI.report.mockResolvedValue(
        answer(
          aReport({
            total: 2,
            by_day: [
              { date: '2026-12-30', clicks: 0 },
              { date: '2026-12-31', clicks: 1 },
              { date: '2027-01-01', clicks: 1 },
            ],
          })
        )
      );
      const { wrapper } = await show();

      expect(card(wrapper, 'best').get('dd').text()).toMatch(/^31 de dez\.?$/);
      expect(card(wrapper, 'best').get('span').text()).toBe('1 clique');
    });

    it('writes the big numbers as the language does', async () => {
      ShortLinksAPI.report.mockResolvedValue(
        answer(
          aReport({
            total: 61234,
            by_day: [{ date: '2026-12-31', clicks: 1200 }],
            sources: [{ host: null, clicks: 61234 }],
          })
        )
      );
      const { wrapper } = await show();

      expect(card(wrapper, 'total').get('dd').text()).toBe('61.234');
      expect(card(wrapper, 'average').get('dd').text()).toBe('2.041,1');
      expect(card(wrapper, 'best').get('span').text()).toBe('1.200 cliques');
      expect(lines(block(wrapper, 'De onde vieram'))).toEqual([
        ['Direto ou por aplicativo', '61.234'],
      ]);
    });

    it('draws the clicks of each day', async () => {
      const { wrapper } = await show();
      const chart = wrapper.findComponent({ name: 'BarChart' });

      expect(byId(wrapper, 'report-daily').get('h3').text()).toBe(
        'Cliques por dia'
      );
      expect(chart.props('ariaLabel')).toBe('Cliques por dia');
      expect(chart.props('data').categories).toEqual([
        '30/12',
        '31/12',
        '01/01',
      ]);
      expect(chart.props('data').series).toEqual([
        expect.objectContaining({ label: 'Cliques', data: [10, 30, 5] }),
      ]);
    });

    it('shows the blocks in the order of the screen', async () => {
      const { wrapper } = await show();

      expect(headings(wrapper)).toEqual([
        'Links mais abertos',
        'Campanhas',
        'De onde vieram',
        'Aparelhos',
      ]);
    });

    it('lists the most opened links, by name or by ending', async () => {
      const { wrapper } = await show();
      const links = block(wrapper, 'Links mais abertos');

      expect(lines(links)).toEqual([
        ['Promoção de inverno', 'links.exemplo.com/promo', '30'],
        ['outro', 'links.exemplo.com/outro', '15'],
      ]);
      expect(links.get('dt').text()).toBe('Cliques');
    });

    it('lists the campaigns the clicks came from', async () => {
      const { wrapper } = await show();

      expect(lines(block(wrapper, 'Campanhas'))).toEqual([['inverno', '30']]);
    });

    it('leaves the campaigns out when no click came from one', async () => {
      ShortLinksAPI.report.mockResolvedValue(
        answer(aReport({ campaigns: [] }))
      );
      const { wrapper } = await show();

      expect(headings(wrapper)).toEqual([
        'Links mais abertos',
        'De onde vieram',
        'Aparelhos',
      ]);
    });

    it('tells where the clicks came from and what has no source', async () => {
      const { wrapper } = await show();
      const sources = block(wrapper, 'De onde vieram');

      expect(lines(sources)).toEqual([
        ['Direto ou por aplicativo', '25'],
        ['instagram.com', '20'],
      ]);
      expect(sources.get('p').text()).toBe(
        '“Direto ou por aplicativo” junta quem digitou o endereço, leu um QR code ou abriu por um aplicativo de mensagens: nesses casos a origem não é informada.'
      );
    });

    it('lists the devices that were used, the most used first', async () => {
      const { wrapper } = await show();

      expect(lines(block(wrapper, 'Aparelhos'))).toEqual([
        ['Computador', '40'],
        ['Celular', '5'],
      ]);
    });

    it('names every kind of device and skips one it does not know', async () => {
      ShortLinksAPI.report.mockResolvedValue(
        answer(
          aReport({
            devices: [
              { device: 'other', clicks: 1 },
              { device: 'tablet', clicks: 2 },
              { device: 'watch', clicks: 9 },
              { device: 'desktop', clicks: 3 },
              { device: 'mobile', clicks: 4 },
            ],
          })
        )
      );
      const { wrapper } = await show();

      expect(lines(block(wrapper, 'Aparelhos'))).toEqual([
        ['Celular', '4'],
        ['Computador', '3'],
        ['Tablet', '2'],
        ['Outro', '1'],
      ]);
    });

    it('ends with what the numbers leave out', async () => {
      const { wrapper } = await show();

      expect(wrapper.findAll('main > p').at(-1).text()).toBe(NOTE);
    });
  });

  describe('the period', () => {
    it('offers 7, 30 and 90 days, with 30 chosen', async () => {
      const { wrapper } = await show();
      const group = wrapper.get('[role="group"]');

      expect(group.attributes('aria-label')).toBe('Período');
      expect(group.findAll('button').map(found => found.text())).toEqual([
        '7 dias',
        '30 dias',
        '90 dias',
      ]);
      expect(period(wrapper).props('initialActiveTab')).toBe(1);
    });

    it('loads the report of the period chosen', async () => {
      const { wrapper } = await show();
      ShortLinksAPI.report.mockResolvedValue(
        answer(aReport({ days: 7, since: at(2026, 12, 26), total: 14 }))
      );

      await choosePeriod(wrapper, '7 dias');

      expect(asked()).toEqual([
        { days: 30, timezone: ZONE },
        { days: 7, timezone: ZONE },
      ]);
      expect(period(wrapper).props('initialActiveTab')).toBe(0);
      expect(byId(wrapper, 'short-links-report-dates').text()).toBe(
        'De 26/12/2026 até 01/01/2027'
      );
      expect(cardOf(wrapper, 'total')).toEqual(['Cliques', '14']);
      // 14 clicks in 7 days.
      expect(cardOf(wrapper, 'average')).toEqual(['Média por dia', '2']);
    });

    it('asks for 90 days too', async () => {
      const { wrapper } = await show();

      await choosePeriod(wrapper, '90 dias');

      expect(asked().at(-1)).toEqual({ days: 90, timezone: ZONE });
      expect(period(wrapper).props('initialActiveTab')).toBe(2);
    });

    it('hides the numbers of the other period while it loads', async () => {
      const { wrapper } = await show();
      const request = pending();
      ShortLinksAPI.report.mockReturnValue(request.promise);

      await choosePeriod(wrapper, '7 dias');

      expect(card(wrapper, 'total').exists()).toBe(false);
      expect(byId(wrapper, 'short-links-report-dates').exists()).toBe(false);
      expect(wrapper.get('[role="status"]').text()).toBe('Carregando a lista');

      request.answer(answer(aReport({ days: 7, total: 14 })));
      await flushPromises();

      expect(wrapper.find('[role="status"]').exists()).toBe(false);
      expect(cardOf(wrapper, 'total')).toEqual(['Cliques', '14']);
    });

    it('shows only the report of the last period chosen', async () => {
      const first = pending();
      const second = pending();
      ShortLinksAPI.report
        .mockReturnValueOnce(first.promise)
        .mockReturnValueOnce(second.promise);
      const { wrapper } = await show();
      const firstSignal = lastSignal();

      await choosePeriod(wrapper, '7 dias');

      expect(firstSignal.aborted).toBe(true);
      expect(lastSignal().aborted).toBe(false);

      second.answer(answer(aReport({ days: 7, total: 14 })));
      await flushPromises();
      first.fail(canceled());
      await flushPromises();

      expect(cardOf(wrapper, 'total')).toEqual(['Cliques', '14']);
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    });
  });

  describe('a period without clicks', () => {
    beforeEach(() => {
      ShortLinksAPI.report.mockResolvedValue(answer(noClicks()));
    });

    it('says so, in the place of the chart and of the blocks', async () => {
      const { wrapper } = await show();

      expect(byId(wrapper, 'short-links-report-empty').text()).toBe(
        'Nenhum clique neste período.'
      );
      expect(byId(wrapper, 'report-daily').exists()).toBe(false);
      expect(headings(wrapper)).toEqual([]);
    });

    it('keeps the dates, the cards at zero and the note', async () => {
      const { wrapper } = await show();

      expect(byId(wrapper, 'short-links-report-dates').text()).toBe(
        'De 03/12/2026 até 01/01/2027'
      );
      expect(cardOf(wrapper, 'total')).toEqual(['Cliques', '0']);
      expect(cardOf(wrapper, 'average')).toEqual(['Média por dia', '0']);
      expect(cardOf(wrapper, 'best')).toEqual(['Melhor dia', '—']);
      expect(card(wrapper, 'best').find('span').exists()).toBe(false);
      expect(wrapper.findAll('main > p').at(-1).text()).toBe(NOTE);
    });

    it('does not say so when there are clicks', async () => {
      ShortLinksAPI.report.mockResolvedValue(answer(aReport()));
      const { wrapper } = await show();

      expect(byId(wrapper, 'short-links-report-empty').exists()).toBe(false);
    });
  });

  describe('the report of one link', () => {
    const path = `${REPORT_PATH}?short_link_id=5`;

    it('asks for the clicks of the link and for the link itself', async () => {
      await show({ path });

      expect(asked()).toEqual([
        { days: 30, timezone: ZONE, short_link_id: '5' },
      ]);
      expect(ShortLinksAPI.show).toHaveBeenCalledTimes(1);
      expect(ShortLinksAPI.show).toHaveBeenCalledWith('5');
    });

    it('says which link it is and offers the report of all', async () => {
      const { wrapper } = await show({ path });
      const clear = byId(wrapper, 'short-links-report-clear');

      expect(
        byId(wrapper, 'short-links-report-filter').get('span').text()
      ).toBe('Link: Promoção de inverno');
      expect(clear.text()).toBe('Ver todos os links');
      expect(clear.attributes('href')).toBe(REPORT_PATH);
    });

    it('calls a link without name by its ending', async () => {
      ShortLinksAPI.show.mockResolvedValue(answer(aLink({ title: null })));
      const { wrapper } = await show({ path });

      expect(
        byId(wrapper, 'short-links-report-filter').get('span').text()
      ).toBe('Link: promo');
    });

    it('leaves out the blocks that compare links', async () => {
      const { wrapper } = await show({ path });

      expect(headings(wrapper)).toEqual(['De onde vieram', 'Aparelhos']);
      expect(cardOf(wrapper, 'total')).toEqual(['Cliques', '45']);
      expect(byId(wrapper, 'report-daily').exists()).toBe(true);
    });

    it('keeps the link when the period changes', async () => {
      const { wrapper } = await show({ path });

      await choosePeriod(wrapper, '7 dias');

      expect(asked().at(-1)).toEqual({
        days: 7,
        timezone: ZONE,
        short_link_id: '5',
      });
      expect(
        byId(wrapper, 'short-links-report-filter').get('span').text()
      ).toBe('Link: Promoção de inverno');
    });

    it('goes back to the report of all the links', async () => {
      const { wrapper, router } = await show({ path });

      await byId(wrapper, 'short-links-report-clear').trigger('click');
      await flushPromises();

      expect(router.currentRoute.value.fullPath).toBe(REPORT_PATH);
      expect(asked().at(-1)).toEqual({ days: 30, timezone: ZONE });
      expect(byId(wrapper, 'short-links-report-filter').exists()).toBe(false);
      expect(headings(wrapper)).toContain('Links mais abertos');
    });

    it('offers the report of all while the link loads', async () => {
      ShortLinksAPI.show.mockReturnValue(pending().promise);
      const { wrapper } = await show({ path });
      const filter = byId(wrapper, 'short-links-report-filter');

      expect(filter.find('span').exists()).toBe(false);
      expect(byId(wrapper, 'short-links-report-clear').exists()).toBe(true);
      expect(wrapper.get('[role="status"]').text()).toBe('Carregando a lista');
    });

    it('says that it could not load a link that is not there', async () => {
      ShortLinksAPI.show.mockRejectedValue(new Error('not found'));
      const { wrapper } = await show({ path });

      expect(wrapper.get('[role="alert"]').text()).toBe(
        'Não foi possível carregar o relatório.'
      );
      expect(card(wrapper, 'total').exists()).toBe(false);
      expect(byId(wrapper, 'short-links-report-clear').attributes('href')).toBe(
        REPORT_PATH
      );
    });

    it('stays with the link when the address has a campaign too', async () => {
      const { wrapper } = await show({ path: `${path}&campaign=inverno` });

      expect(asked()).toEqual([
        { days: 30, timezone: ZONE, short_link_id: '5' },
      ]);
      expect(
        byId(wrapper, 'short-links-report-filter').get('span').text()
      ).toBe('Link: Promoção de inverno');
    });
  });

  describe('the report of one campaign', () => {
    const path = `${REPORT_PATH}?campaign=inverno`;

    it('asks for the clicks of the links of the campaign', async () => {
      await show({ path });

      expect(asked()).toEqual([
        { days: 30, timezone: ZONE, campaign: 'inverno' },
      ]);
      expect(ShortLinksAPI.show).not.toHaveBeenCalled();
    });

    it('says which campaign it is and offers the report of all', async () => {
      const { wrapper } = await show({ path });

      expect(
        byId(wrapper, 'short-links-report-filter').get('span').text()
      ).toBe('Campanha: inverno');
      expect(byId(wrapper, 'short-links-report-clear').attributes('href')).toBe(
        REPORT_PATH
      );
    });

    it('keeps the links of the campaign and leaves the campaigns out', async () => {
      const { wrapper } = await show({ path });

      expect(headings(wrapper)).toEqual([
        'Links mais abertos',
        'De onde vieram',
        'Aparelhos',
      ]);
    });

    it('takes no campaign from an address with two of them', async () => {
      const { wrapper } = await show({
        path: `${REPORT_PATH}?campaign=inverno&campaign=verao`,
      });

      expect(asked()).toEqual([{ days: 30, timezone: ZONE }]);
      expect(byId(wrapper, 'short-links-report-filter').exists()).toBe(false);
    });
  });

  describe('when the report does not load', () => {
    it('shows the wheel until the answer comes', async () => {
      const request = pending();
      ShortLinksAPI.report.mockReturnValue(request.promise);
      const { wrapper } = await show();

      expect(wrapper.get('[role="status"]').text()).toBe('Carregando a lista');
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);

      request.answer(answer(aReport()));
      await flushPromises();

      expect(wrapper.find('[role="status"]').exists()).toBe(false);
      expect(cardOf(wrapper, 'total')).toEqual(['Cliques', '45']);
    });

    it('says so and tries again when asked', async () => {
      ShortLinksAPI.report.mockRejectedValueOnce(new Error('offline'));
      const { wrapper } = await show();

      expect(wrapper.get('[role="alert"]').text()).toBe(
        'Não foi possível carregar o relatório.'
      );
      expect(card(wrapper, 'total').exists()).toBe(false);
      // The period can still be changed.
      expect(period(wrapper).exists()).toBe(true);

      await button(wrapper, 'Tentar de novo').trigger('click');
      await flushPromises();

      expect(asked()).toEqual([
        { days: 30, timezone: ZONE },
        { days: 30, timezone: ZONE },
      ]);
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
      expect(cardOf(wrapper, 'total')).toEqual(['Cliques', '45']);
    });

    it('takes the numbers away when a later period fails', async () => {
      const { wrapper } = await show();
      ShortLinksAPI.report.mockRejectedValueOnce(new Error('offline'));

      await choosePeriod(wrapper, '7 dias');

      expect(wrapper.get('[role="alert"]').text()).toBe(
        'Não foi possível carregar o relatório.'
      );
      expect(card(wrapper, 'total').exists()).toBe(false);

      await button(wrapper, 'Tentar de novo').trigger('click');
      await flushPromises();

      expect(asked().at(-1)).toEqual({ days: 7, timezone: ZONE });
      expect(cardOf(wrapper, 'total')).toEqual(['Cliques', '45']);
    });
  });

  describe('the address of the screen', () => {
    it('loads again when the address gets a campaign', async () => {
      const { wrapper, router } = await show();

      await router.push(`${REPORT_PATH}?campaign=inverno`);
      await flushPromises();

      expect(asked()).toEqual([
        { days: 30, timezone: ZONE },
        { days: 30, timezone: ZONE, campaign: 'inverno' },
      ]);
      expect(
        byId(wrapper, 'short-links-report-filter').get('span').text()
      ).toBe('Campanha: inverno');
    });

    it('loads again for another account', async () => {
      const { router } = await show();

      await router.push('/app/accounts/2/short-links/report');
      await flushPromises();

      expect(asked()).toEqual([
        { days: 30, timezone: ZONE },
        { days: 30, timezone: ZONE },
      ]);
    });

    it('does not load when the person leaves to another screen', async () => {
      const { router } = await show();

      await router.push(LIST_PATH);
      await flushPromises();

      expect(ShortLinksAPI.report).toHaveBeenCalledTimes(1);
    });
  });

  describe('in English', () => {
    it('writes the screen, the dates and the numbers in English', async () => {
      ShortLinksAPI.report.mockResolvedValue(
        answer(
          aReport({
            total: 1234,
            by_day: [{ date: '2026-12-31', clicks: 1200 }],
          })
        )
      );
      const { wrapper } = await show({ locale: 'en' });

      expect(wrapper.get('h1').text()).toBe('Click report');
      expect(wrapper.get('[role="group"]').attributes('aria-label')).toBe(
        'Period'
      );
      expect(
        wrapper
          .get('[role="group"]')
          .findAll('button')
          .map(found => found.text())
      ).toEqual(['7 days', '30 days', '90 days']);
      expect(byId(wrapper, 'short-links-report-dates').text()).toBe(
        'From 12/03/2026 to 01/01/2027'
      );
      expect(cardOf(wrapper, 'total')).toEqual(['Clicks', '1,234']);
      expect(cardOf(wrapper, 'average')).toEqual(['Average per day', '41.1']);
      expect(cardOf(wrapper, 'best')).toEqual(['Best day', 'Dec 31']);
      expect(card(wrapper, 'best').get('span').text()).toBe('1,200 clicks');
      expect(headings(wrapper)).toEqual([
        'Most opened links',
        'Campaigns',
        'Where they came from',
        'Devices',
      ]);
      expect(lines(block(wrapper, 'Where they came from'))[0]).toEqual([
        'Direct or from an app',
        '25',
      ]);
      expect(lines(block(wrapper, 'Devices'))).toEqual([
        ['Computer', '40'],
        ['Phone', '5'],
      ]);
    });

    it('names the link or the campaign of the report', async () => {
      const one = await show({
        path: `${REPORT_PATH}?short_link_id=5`,
        locale: 'en',
      });
      expect(
        byId(one.wrapper, 'short-links-report-filter').get('span').text()
      ).toBe('Link: Promoção de inverno');
      expect(byId(one.wrapper, 'short-links-report-clear').text()).toBe(
        'See all links'
      );

      const other = await show({
        path: `${REPORT_PATH}?campaign=winter`,
        locale: 'en',
      });
      expect(
        byId(other.wrapper, 'short-links-report-filter').get('span').text()
      ).toBe('Campaign: winter');
    });

    it('says when there are no clicks or the report fails', async () => {
      ShortLinksAPI.report.mockResolvedValueOnce(answer(noClicks()));
      const empty = await show({ locale: 'en' });
      expect(byId(empty.wrapper, 'short-links-report-empty').text()).toBe(
        'No clicks in this period.'
      );

      ShortLinksAPI.report.mockRejectedValueOnce(new Error('offline'));
      const failed = await show({ locale: 'en' });
      expect(failed.wrapper.get('[role="alert"]').text()).toBe(
        'Could not load the report.'
      );
    });
  });
});
