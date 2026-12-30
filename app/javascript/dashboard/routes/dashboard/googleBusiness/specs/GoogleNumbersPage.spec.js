import { flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import { store, refusal } from '../../settings/googleBusiness/specs/fixtures';
import { mountSocialPage } from '../../social/specs/support';
import GoogleNumbersPage from '../GoogleNumbersPage.vue';
import { useStores } from './profilePages';

// The tabs have their own spec.
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { props: ['group'], template: '<nav />' },
}));

withFullI18n('pt_BR');

const totals = (over = {}) => ({
  views_search: 1200,
  views_maps: 300,
  calls: 12,
  directions: 8,
  website: 5,
  messages: 0,
  bookings: 0,
  menu: 0,
  ...over,
});
const numbers = (over = {}) => ({
  data: {
    days: 30,
    from: '2026-11-28',
    to: '2026-12-27',
    totals: totals(),
    previous: totals({ views_search: 900, bookings: 2 }),
    daily: [{ date: '2026-12-27', ...totals() }],
    ...over,
  },
});
const words = keywords => ({
  data: { from: '2026-09-01', to: '2026-11-01', keywords },
});

let page;
const open = async query => {
  page = await mountSocialPage(
    GoogleNumbersPage,
    'google_business_numbers',
    query
  );
};
const button = text =>
  page.wrapper.findAll('button').find(item => item.text() === text);

describe('GoogleNumbersPage', () => {
  beforeEach(() => {
    useStores();
    vi.spyOn(GoogleBusinessAPI, 'getPerformance')
      .mockReset()
      .mockResolvedValue(numbers());
    vi.spyOn(GoogleBusinessAPI, 'getKeywords')
      .mockReset()
      .mockResolvedValue(
        words([
          { term: 'loja perto de mim', count: 1500, below: false },
          { term: 'loja aberta agora', count: 15, below: true },
        ])
      );
  });
  afterEach(() => page.wrapper.unmount());

  it('shows the numbers with the ones before and what people searched for', async () => {
    await open();
    expect(GoogleBusinessAPI.getPerformance.mock.lastCall).toEqual([
      5,
      { days: 30, signal: expect.any(AbortSignal) },
    ]);
    expect(page.byTest('google-numbers-dates').text()).toContain(
      'De 28/11/2026 a 27/12/2026.'
    );
    expect(page.byTest('stat-views_search').text()).toMatch(
      /Viram na Busca\s*1\.200\s*900 nos 30 dias anteriores/
    );
    // Only what the business has.
    expect(page.byTest('stat-bookings').exists()).toBe(true);
    expect(page.byTest('stat-menu').exists()).toBe(false);
    const [common, rare] = page.allByTest('google-keyword');
    expect(common.text()).toMatch(/loja perto de mim\s*1\.500/);
    expect(rare.text()).toMatch(/loja aberta agora\s*menos de 15/);
  });

  it('changes the period without asking for the searches again', async () => {
    await open();
    await button('7 dias').trigger('click');
    await flushPromises();
    expect(GoogleBusinessAPI.getPerformance.mock.lastCall[1].days).toBe(7);
    expect(GoogleBusinessAPI.getKeywords).toHaveBeenCalledTimes(1);
  });

  it('starts again for another profile, kept in the address', async () => {
    await open();
    await page.wrapper.find('select').setValue(6);
    await flushPromises();
    expect(page.router.currentRoute.value.query).toEqual({ profile: '6' });
    expect(GoogleBusinessAPI.getPerformance.mock.lastCall[0]).toBe(6);
    expect(GoogleBusinessAPI.getKeywords.mock.lastCall[0]).toBe(6);
  });

  it('says when Google counted nothing', async () => {
    const none = Object.fromEntries(
      Object.keys(totals()).map(metric => [metric, 0])
    );
    GoogleBusinessAPI.getPerformance.mockResolvedValue(
      numbers({ totals: none, previous: none, daily: [] })
    );
    GoogleBusinessAPI.getKeywords.mockResolvedValue(words([]));
    await open();
    expect(page.wrapper.text()).toContain(
      'O Google não contou nada neste período.'
    );
    expect(page.byTest('google-keywords').text()).toContain(
      'O Google não mostrou buscas deste perfil.'
    );
  });

  it('keeps one part when the other fails', async () => {
    GoogleBusinessAPI.getPerformance.mockRejectedValueOnce(
      refusal('O Google pediu para esperar.')
    );
    await open();
    expect(page.wrapper.find('[role="alert"]').text()).toBe(
      'O Google pediu para esperar.'
    );
    expect(page.allByTest('google-keyword')).toHaveLength(2);
    await button('Tentar de novo').trigger('click');
    await flushPromises();
    expect(page.byTest('stat-calls').exists()).toBe(true);
  });

  it('does not ask Google about a profile it lost', async () => {
    useStores([store({ id: 5, lost: true })]);
    await open();
    expect(GoogleBusinessAPI.getPerformance).not.toHaveBeenCalled();
    expect(page.byTest('google-profile-problem').text()).toContain(
      'não vê mais este perfil'
    );
    await button('Abrir a conexão').trigger('click');
    await flushPromises();
    expect(page.router.currentRoute.value.name).toBe(
      'google_business_settings'
    );
  });

  it('leads to the connection without a profile, and tells apart a failure', async () => {
    useStores([]);
    await open();
    expect(page.byTest('google-posts-no-profile').exists()).toBe(true);
    page.wrapper.unmount();

    GoogleBusinessAPI.getSettings.mockRejectedValue(new Error('offline'));
    await open();
    expect(page.byTest('google-posts-no-profile').exists()).toBe(false);
    expect(page.wrapper.find('[role="alert"]').text()).toContain(
      'Não deu para carregar'
    );
  });

  it('tells two stores of the same name by the address', async () => {
    useStores([
      store({ id: 5, title: 'Loja', address: 'Rua Um, 1' }),
      store({ id: 6, title: 'Loja', address: 'Rua Dois, 2' }),
    ]);
    await open();
    expect(page.wrapper.findAll('option').map(option => option.text())).toEqual(
      ['Loja (Rua Um, 1)', 'Loja (Rua Dois, 2)']
    );
  });
});
