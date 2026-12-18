import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleAdsAPI from 'dashboard/api/googleAds';
import GoogleAdsPage from '../Index.vue';

const { alert, replace, route } = vi.hoisted(() => ({
  alert: vi.fn(),
  replace: vi.fn(),
  route: { query: {} },
}));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({ replace }),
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
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    emits: ['confirm'],
    data: () => ({ isOpen: false }),
    methods: {
      open() {
        this.isOpen = true;
      },
      close() {
        this.isOpen = false;
      },
    },
    template:
      '<button v-if="isOpen" class="confirm" @click="$emit(\'confirm\')" />',
  },
}));

withFullI18n('pt_BR');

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

const mountPage = async data => {
  GoogleAdsAPI.getSettings.mockResolvedValueOnce({ data });
  const wrapper = mount(GoogleAdsPage);
  await flushPromises();
  return wrapper;
};
const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('Google Ads settings', () => {
  const { location } = window;

  beforeEach(() => {
    vi.clearAllMocks();
    route.query = {};
    delete window.location;
    window.location = { assign: vi.fn() };
  });
  afterEach(() => {
    window.location = location;
  });

  it('says the app of Google is missing and which address to register', async () => {
    const wrapper = await mountPage(settings({ configured: false }));

    expect(find(wrapper, 'google-not-configured').exists()).toBe(true);
    expect(find(wrapper, 'google-callback').text()).toContain(
      'https://chat.example.com/google_ads/callback'
    );
    expect(
      find(wrapper, 'google-connect').attributes('disabled')
    ).toBeDefined();
    expect(find(wrapper, 'google-disconnect').exists()).toBe(false);
  });

  it('goes to the page of Google to connect', async () => {
    GoogleAdsAPI.authorize.mockResolvedValue({
      data: { url: 'https://accounts.google.com/exemplo' },
    });
    const wrapper = await mountPage(settings());
    expect(wrapper.text()).toContain('Nunca cria, pausa ou muda um anúncio');
    await find(wrapper, 'google-connect').trigger('click');
    await flushPromises();

    expect(window.location.assign).toHaveBeenCalledWith(
      'https://accounts.google.com/exemplo'
    );
  });

  it('shows the reason when it cannot go to Google', async () => {
    GoogleAdsAPI.authorize.mockRejectedValue({
      response: { data: { message: 'Falta o app' } },
    });
    const wrapper = await mountPage(settings());
    await find(wrapper, 'google-connect').trigger('click');
    await flushPromises();

    expect(find(wrapper, 'google-error').text()).toBe('Falta o app');
    expect(window.location.assign).not.toHaveBeenCalled();
  });

  it.each([
    ['connected', 'Agora escolha as contas'],
    ['denied', 'Nada mudou'],
    ['incomplete', 'deixe marcada'],
    ['failed', 'não concluiu o login'],
    ['not_allowed', 'Só um administrador'],
  ])('tells how the visit to Google ended: %s', async (result, text) => {
    route.query = { result };
    const wrapper = await mountPage(connected());

    expect(find(wrapper, 'google-result').text()).toContain(text);
    expect(replace).toHaveBeenCalledWith({ query: {} });
  });

  it('ignores a result it does not know', async () => {
    route.query = { result: 'other' };
    const wrapper = await mountPage(settings());
    expect(find(wrapper, 'google-result').exists()).toBe(false);
  });

  it('shows who connected and passes the login to the ad accounts', async () => {
    const wrapper = await mountPage(connected());

    expect(find(wrapper, 'google-status').text()).toContain('Pessoa Exemplo');
    const ads = wrapper.findComponent({ name: 'AdAccounts' });
    expect(ads.props()).toMatchObject({
      platform: 'google',
      tokenConfigured: true,
      tokenStatus: 'ok',
    });

    ads.vm.$emit('saved', connected({ connected_by: 'Outra Pessoa' }));
    await flushPromises();
    expect(find(wrapper, 'google-status').text()).toContain('Outra Pessoa');
  });

  it('asks to connect again when Google refused the login', async () => {
    const refused = detail =>
      mountPage(connected({ token_status: 'invalid', token_error: detail }));
    const text =
      'O Google recusou o acesso: ele venceu ou foi retirado. Conecte de novo.';

    let wrapper = await refused(text);
    expect(find(wrapper, 'google-status').text()).toBe(text);
    expect(find(wrapper, 'google-refusal-detail').exists()).toBe(false);

    wrapper = await refused('Conta suspensa');
    expect(find(wrapper, 'google-refusal-detail').text()).toBe(
      'Conta suspensa'
    );
  });

  it('disconnects only after the confirmation', async () => {
    GoogleAdsAPI.disconnect.mockResolvedValue({ data: settings() });
    const wrapper = await mountPage(connected());
    await find(wrapper, 'google-disconnect').trigger('click');
    expect(GoogleAdsAPI.disconnect).not.toHaveBeenCalled();

    await wrapper.find('.confirm').trigger('click');
    await flushPromises();
    expect(GoogleAdsAPI.disconnect).toHaveBeenCalledTimes(1);
    expect(find(wrapper, 'google-status').exists()).toBe(false);
    expect(wrapper.find('.confirm').exists()).toBe(false);
  });

  it('offers to load again when it fails', async () => {
    GoogleAdsAPI.getSettings.mockRejectedValueOnce(new Error('x'));
    const wrapper = mount(GoogleAdsPage);
    await flushPromises();
    GoogleAdsAPI.getSettings.mockResolvedValueOnce({ data: settings() });
    await find(wrapper, 'google-retry').trigger('click');
    await flushPromises();
    expect(find(wrapper, 'google-login').exists()).toBe(true);
  });
});
