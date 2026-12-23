import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleAdsAPI from 'dashboard/api/googleAds';
import GoogleAdsPage from '../Index.vue';

const { replace, route } = vi.hoisted(() => ({
  replace: vi.fn(),
  route: { query: {} },
}));

vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({ replace }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/googleAds', () => ({
  default: { getSettings: vi.fn(), authorize: vi.fn(), disconnect: vi.fn() },
}));
vi.mock('../../SettingsLayout.vue', () => ({
  default: {
    template: '<main><slot name="header" /><slot name="body" /></main>',
  },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: { props: ['title'], template: '<h1>{{ title }}</h1>' },
}));
vi.mock('../components/AdLinks.vue', () => ({
  default: { name: 'AdLinks', template: '<section />' },
}));
vi.mock('../../metaCapi/components/AdAccounts.vue', () => ({
  default: {
    name: 'AdAccounts',
    props: ['platform', 'ads', 'tokenConfigured', 'tokenStatus', 'formatDate'],
    emits: ['saved'],
    template: '<section />',
  },
}));

withFullI18n('pt_BR');

// Fictional data only: no real login and no call to Google.
const settings = (over = {}) => ({
  configured: true,
  callback_url: 'https://chat.example.com/google_ads/callback',
  connected: false,
  connected_at: null,
  connected_by: null,
  token_status: 'missing',
  token_error: null,
  ads: { accounts: [] },
  ...over,
});
const connected = (over = {}) =>
  settings({
    connected: true,
    connected_at: '2026-12-18T12:00:00Z',
    connected_by: 'Pessoa Exemplo',
    token_status: 'ok',
    ...over,
  });

const CREDENTIAL = {
  name: 'settings_integrations_credential',
  params: { group: 'ads', service: 'google_ads' },
};

const mountPage = async data => {
  if (data) GoogleAdsAPI.getSettings.mockResolvedValueOnce({ data });
  const wrapper = mount(GoogleAdsPage, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};
const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const loginRow = wrapper => find(wrapper, 'credential-status-google_ads');

describe('Google Ads settings', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    route.query = {};
  });

  it('only says the login is missing and takes to Integrações', async () => {
    const wrapper = await mountPage(settings());

    expect(find(wrapper, 'google-login').text()).toContain('Integrações');
    expect(loginRow(wrapper).attributes('data-state')).toBe('missing');
    expect(loginRow(wrapper).text()).toContain('Não configurado');
    expect(
      loginRow(wrapper).findComponent(RouterLinkStub).props('to')
    ).toMatchObject(CREDENTIAL);
    ['google-connect', 'google-disconnect', 'google-callback'].forEach(id =>
      expect(find(wrapper, id).exists()).toBe(false)
    );
    expect(GoogleAdsAPI.authorize).not.toHaveBeenCalled();
  });

  it('shows the login as connected, read only', async () => {
    const wrapper = await mountPage(connected());

    expect(loginRow(wrapper).attributes('data-state')).toBe('configured');
    expect(loginRow(wrapper).text()).toContain('Conectado');
    expect(GoogleAdsAPI.disconnect).not.toHaveBeenCalled();
  });

  it('says when Google refused the login', async () => {
    const wrapper = await mountPage(connected({ token_status: 'invalid' }));
    expect(loginRow(wrapper).attributes('data-state')).toBe('refused');
  });

  it('passes the login to the ad accounts', async () => {
    const wrapper = await mountPage(connected());

    const ads = wrapper.findComponent({ name: 'AdAccounts' });
    expect(ads.props()).toMatchObject({
      platform: 'google',
      tokenConfigured: true,
      tokenStatus: 'ok',
    });
    ads.vm.$emit('saved', connected({ token_status: 'invalid' }));
    await flushPromises();
    expect(loginRow(wrapper).attributes('data-state')).toBe('refused');
  });

  it('sends the answer of Google to the login in Integrações', async () => {
    route.query = { result: 'connected' };
    await mountPage();

    expect(replace).toHaveBeenCalledWith({
      ...CREDENTIAL,
      query: { result: 'connected' },
    });
    expect(GoogleAdsAPI.getSettings).not.toHaveBeenCalled();
  });

  it('offers to load again when it fails', async () => {
    GoogleAdsAPI.getSettings.mockRejectedValueOnce(new Error('x'));
    const wrapper = await mountPage();
    GoogleAdsAPI.getSettings.mockResolvedValueOnce({ data: settings() });
    await find(wrapper, 'google-retry').trigger('click');
    await flushPromises();
    expect(find(wrapper, 'google-login').exists()).toBe(true);
  });
});
