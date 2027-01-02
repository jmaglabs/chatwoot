import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import ShortLinksAPI from 'dashboard/api/shortLinks';
import ShortLinksCampaignsPage from '../pages/ShortLinksCampaignsPage.vue';
import { SHORT_LINK_ROUTES } from '../shortLinks.routes';
import {
  CAMPAIGNS_PATH,
  LIST_PATH,
  PageStub,
  allById,
  button,
  linksRouter,
  linksStore,
  pending,
  speak,
} from './helpers';

vi.mock('dashboard/api/shortLinks', () => ({
  default: { campaigns: vi.fn() },
}));

enableAutoUnmount(afterEach);

const HOUR = 60 * 60;
// A little more than the hours asked, so the text does not change with the
// seconds the spec takes.
const hoursAgo = hours => Math.floor(Date.now() / 1000) - hours * HOUR - 60;
const ago = (locale, hours) =>
  new Intl.RelativeTimeFormat(locale, {
    style: 'short',
    numeric: 'always',
  }).format(-hours, 'hour');

// The campaigns as the API sends them: the one with more clicks first.
const winter = () => ({
  name: 'inverno',
  links_count: 3,
  clicks_count: 1234,
  last_clicked_at: hoursAgo(3),
});
const summer = () => ({
  name: 'verão 2027',
  links_count: 1,
  clicks_count: 0,
  last_clicked_at: null,
});
const found = payload => ({
  data: { payload, meta: { sources: ['instagram'], mediums: ['social'] } },
});

const show = async ({ path = CAMPAIGNS_PATH, locale = 'pt_BR' } = {}) => {
  speak(locale);
  const router = await linksRouter(path);
  const wrapper = mount(ShortLinksCampaignsPage, {
    global: {
      plugins: [router, linksStore()],
      stubs: { CrmPageLayout: PageStub },
    },
  });
  await flushPromises();
  return { wrapper, router };
};

const rows = wrapper => allById(wrapper, 'short-link-campaign-row');
const names = wrapper => rows(wrapper).map(row => row.get('span').text());
const labels = row => row.findAll('dt').map(label => label.text());
const numbers = row => row.findAll('dd').map(number => number.text());
const linksOf = row => row.get('[data-testid="short-link-campaign-links"]');
const reportOf = row => row.get('[data-testid="short-link-campaign-report"]');

describe('ShortLinksCampaignsPage', () => {
  beforeEach(() => {
    ShortLinksAPI.campaigns.mockResolvedValue(found([winter(), summer()]));
  });

  it('asks for the campaigns of the account', async () => {
    await show();

    expect(ShortLinksAPI.campaigns).toHaveBeenCalledTimes(1);
    expect(ShortLinksAPI.campaigns).toHaveBeenCalledWith({
      signal: expect.any(AbortSignal),
    });
  });

  it('names the screen and lists the campaigns as they came', async () => {
    const { wrapper } = await show();

    expect(wrapper.get('h1').text()).toBe('Campanhas');
    expect(wrapper.get('[data-testid="page-description"]').text()).toBe(
      'Os links agrupados pela campanha informada em cada um, com a soma dos cliques.'
    );
    expect(names(wrapper)).toEqual(['inverno', 'verão 2027']);
    expect(wrapper.get('ul').attributes('aria-busy')).toBe('false');
  });

  it('shows the links, the clicks and the last click of a campaign', async () => {
    const { wrapper } = await show();
    const [row] = rows(wrapper);

    expect(labels(row)).toEqual(['Links:', 'Cliques:', 'Último clique:']);
    expect(numbers(row)).toEqual(['3', '1.234', ago('pt-BR', 3)]);
  });

  it('says that a campaign was never clicked', async () => {
    const { wrapper } = await show();

    expect(numbers(rows(wrapper)[1])).toEqual(['1', '0', 'Nenhum ainda']);
  });

  it('leads to the links of each campaign', async () => {
    const { wrapper, router } = await show();
    const [first, second] = rows(wrapper).map(linksOf);

    expect(first.text()).toBe('Ver links');
    expect(first.attributes('aria-label')).toBe(
      'Ver os links da campanha inverno'
    );
    expect(first.attributes('href')).toBe(`${LIST_PATH}?campaign=inverno`);
    expect(second.attributes('aria-label')).toBe(
      'Ver os links da campanha verão 2027'
    );
    // A name with spaces and accents comes back whole from the address.
    expect(router.resolve(second.attributes('href'))).toMatchObject({
      name: SHORT_LINK_ROUTES.LIST,
      params: { accountId: '1' },
      query: { campaign: 'verão 2027' },
    });
  });

  it('leads to the report of each campaign', async () => {
    const { wrapper, router } = await show();
    const [first, second] = rows(wrapper).map(reportOf);

    expect(first.text()).toBe('Ver relatório');
    expect(first.attributes('aria-label')).toBe(
      'Ver o relatório da campanha inverno'
    );
    expect(first.attributes('href')).toBe(
      `${LIST_PATH}/report?campaign=inverno`
    );
    expect(second.attributes('aria-label')).toBe(
      'Ver o relatório da campanha verão 2027'
    );
    expect(router.resolve(second.attributes('href'))).toMatchObject({
      name: SHORT_LINK_ROUTES.REPORT,
      params: { accountId: '1' },
      query: { campaign: 'verão 2027' },
    });
  });

  it('opens the links of a campaign when its link is used', async () => {
    const { wrapper, router } = await show();

    await linksOf(rows(wrapper)[0]).trigger('click');
    await flushPromises();

    expect(router.currentRoute.value.name).toBe(SHORT_LINK_ROUTES.LIST);
    expect(router.currentRoute.value.query).toEqual({ campaign: 'inverno' });
  });

  it('explains how to have a campaign when there is none', async () => {
    ShortLinksAPI.campaigns.mockResolvedValue(found([]));
    const { wrapper } = await show();

    expect(rows(wrapper)).toHaveLength(0);
    expect(wrapper.find('ul').exists()).toBe(false);
    expect(wrapper.get('main').text()).toContain('Nenhuma campanha ainda');
    expect(wrapper.get('main').text()).toContain(
      'Ao criar ou editar um link, informe a campanha. Os links da mesma divulgação ficam juntos aqui, com a soma dos cliques.'
    );
  });

  it('shows the wheel until the campaigns come', async () => {
    const request = pending();
    ShortLinksAPI.campaigns.mockReturnValue(request.promise);
    const { wrapper } = await show();

    expect(wrapper.get('[role="status"]').text()).toBe('Carregando a lista');
    expect(rows(wrapper)).toHaveLength(0);
    expect(wrapper.get('main').text()).not.toContain('Nenhuma campanha ainda');

    request.answer(found([winter()]));
    await flushPromises();

    expect(wrapper.find('[role="status"]').exists()).toBe(false);
    expect(names(wrapper)).toEqual(['inverno']);
  });

  it('says that it could not load and tries again when asked', async () => {
    ShortLinksAPI.campaigns.mockRejectedValueOnce(new Error('offline'));
    const { wrapper } = await show();

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'Não foi possível carregar as campanhas.'
    );
    expect(rows(wrapper)).toHaveLength(0);

    await button(wrapper, 'Tentar de novo').trigger('click');
    await flushPromises();

    expect(ShortLinksAPI.campaigns).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(names(wrapper)).toEqual(['inverno', 'verão 2027']);
  });

  it('loads again for another account, with the list marked as busy', async () => {
    const { wrapper, router } = await show();
    const request = pending();
    ShortLinksAPI.campaigns.mockReturnValue(request.promise);

    await router.push('/app/accounts/2/short-links/campaigns');
    await flushPromises();

    expect(ShortLinksAPI.campaigns).toHaveBeenCalledTimes(2);
    expect(wrapper.get('ul').attributes('aria-busy')).toBe('true');

    request.answer(found([summer()]));
    await flushPromises();

    expect(wrapper.get('ul').attributes('aria-busy')).toBe('false');
    expect(names(wrapper)).toEqual(['verão 2027']);
  });

  it('puts the error in the place of the list when a later load fails', async () => {
    const { wrapper, router } = await show();
    ShortLinksAPI.campaigns.mockRejectedValueOnce(new Error('offline'));

    await router.push('/app/accounts/2/short-links/campaigns');
    await flushPromises();

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'Não foi possível carregar as campanhas.'
    );
    expect(rows(wrapper)).toHaveLength(0);
  });

  it('does not load when the person leaves to another screen', async () => {
    const { router } = await show();

    await router.push(LIST_PATH);
    await flushPromises();

    expect(ShortLinksAPI.campaigns).toHaveBeenCalledTimes(1);
  });

  it('writes the screen in English', async () => {
    const { wrapper } = await show({ locale: 'en' });
    const [row, never] = rows(wrapper);

    expect(wrapper.get('h1').text()).toBe('Campaigns');
    expect(labels(row)).toEqual(['Links:', 'Clicks:', 'Last click:']);
    expect(numbers(row)).toEqual(['3', '1,234', ago('en', 3)]);
    expect(numbers(never)).toEqual(['1', '0', 'None yet']);
    expect(linksOf(row).text()).toBe('See links');
    expect(linksOf(row).attributes('aria-label')).toBe(
      'See the links of the campaign inverno'
    );
    expect(reportOf(row).text()).toBe('See report');
    expect(reportOf(row).attributes('aria-label')).toBe(
      'See the report of the campaign inverno'
    );
  });

  it('writes the empty list and the error in English', async () => {
    ShortLinksAPI.campaigns.mockResolvedValueOnce(found([]));
    const empty = await show({ locale: 'en' });
    expect(empty.wrapper.get('main').text()).toContain('No campaigns yet');

    ShortLinksAPI.campaigns.mockRejectedValueOnce(new Error('offline'));
    const failed = await show({ locale: 'en' });
    expect(failed.wrapper.get('[role="alert"]').text()).toBe(
      'Could not load the campaigns.'
    );
  });
});
