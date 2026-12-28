import { mount, flushPromises } from '@vue/test-utils';
import AdAccounts from '../components/AdAccounts.vue';
import GoogleAdsAPI from 'dashboard/api/googleAds';
import MetaCapiAPI from 'dashboard/api/metaCapi';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/metaCapi', () => ({
  default: { getAdAccounts: vi.fn(), saveAdAccounts: vi.fn() },
}));
vi.mock('dashboard/api/googleAds', () => ({
  default: { getAdAccounts: vi.fn(), saveAdAccounts: vi.fn() },
}));

const chosen = (overrides = {}) => ({
  external_id: '1',
  name: 'Clínica',
  currency: 'BRL',
  time_zone: 'America/Sao_Paulo',
  status: 'ok',
  error: null,
  last_synced_at: '2026-12-18T12:00:00Z',
  retry_at: null,
  history_loaded: true,
  ...overrides,
});
const listed = (id, overrides = {}) => ({
  external_id: id,
  name: `Conta ${id}`,
  currency: 'BRL',
  time_zone: 'America/Sao_Paulo',
  active: true,
  ...overrides,
});

const mountSection = (ads = {}, props = {}) =>
  mount(AdAccounts, {
    props: {
      ads: {
        permission: 'ok',
        required_permission: 'ads_read',
        accounts: [],
        ...ads,
      },
      tokenConfigured: true,
      tokenStatus: 'ok',
      formatDate: value => value,
      ...props,
    },
    global: { stubs: { Icon: true, Spinner: true } },
  });

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const openList = async wrapper => {
  await find(wrapper, 'meta-ads-choose').trigger('click');
  await flushPromises();
};

describe('AdAccounts', () => {
  beforeEach(() => vi.clearAllMocks());

  it('asks Meta nothing until the administrator opens the list', () => {
    const wrapper = mountSection();

    expect(find(wrapper, 'meta-ads-empty').exists()).toBe(true);
    expect(MetaCapiAPI.getAdAccounts).not.toHaveBeenCalled();
  });

  it.each([
    ['NO_TOKEN', {}, { tokenConfigured: false }],
    ['TOKEN_REFUSED', {}, { tokenStatus: 'invalid' }],
    ['NO_PERMISSION', { permission: 'missing' }, {}],
  ])('says what is missing: %s', (key, ads, props) => {
    const wrapper = mountSection(ads, props);

    expect(find(wrapper, 'meta-ads-blocker').text()).toBe(
      `META_CAPI.ADS.BLOCKERS.${key}`
    );
    expect(
      find(wrapper, 'meta-ads-choose').attributes('disabled')
    ).toBeDefined();
  });

  it('does not block a token that lacks only the Conversions API permissions', () => {
    const wrapper = mountSection({}, { tokenStatus: 'missing_permission' });

    expect(find(wrapper, 'meta-ads-blocker').exists()).toBe(false);
  });

  describe('with the Instagram login', () => {
    const login = status => ({ inbox_id: 12, inbox_name: 'Loja', status });
    const noToken = { tokenConfigured: false, tokenStatus: 'missing' };

    it('needs no token to choose the ad accounts', async () => {
      MetaCapiAPI.getAdAccounts.mockResolvedValue({
        data: { ad_accounts: [listed('2')] },
      });
      const wrapper = mountSection({ login: login('ok') }, noToken);
      expect(find(wrapper, 'meta-ads-blocker').exists()).toBe(false);
      await openList(wrapper);

      expect(find(wrapper, 'meta-ads-option-2').exists()).toBe(true);
      expect(find(wrapper, 'meta-ads-login-reconnect').exists()).toBe(false);
    });

    it('waits for the reconnection when the permission is missing', () => {
      const wrapper = mountSection({ login: login('missing') }, noToken);

      expect(find(wrapper, 'meta-ads-login-reconnect').exists()).toBe(true);
      expect(
        find(wrapper, 'meta-ads-choose').attributes('disabled')
      ).toBeDefined();
    });

    it('offers the reconnection when no ad account was shared', async () => {
      MetaCapiAPI.getAdAccounts.mockResolvedValue({
        data: { ad_accounts: [] },
      });
      const wrapper = mountSection({ login: login('ok') }, noToken);
      await openList(wrapper);

      expect(find(wrapper, 'meta-ads-form').text()).toContain(
        'META_CAPI.ADS.LOGIN.NONE_FOUND'
      );
      expect(find(wrapper, 'meta-ads-login-reconnect').exists()).toBe(true);
    });

    it('offers the reconnection when Meta hides a chosen ad account', async () => {
      MetaCapiAPI.getAdAccounts.mockResolvedValue({
        data: { ad_accounts: [listed('2')] },
      });
      const wrapper = mountSection(
        { login: login('ok'), accounts: [chosen()] },
        noToken
      );
      await openList(wrapper);

      expect(find(wrapper, 'meta-ads-login-reconnect').exists()).toBe(true);
    });
  });

  it('shows the state and the last update of each chosen account', () => {
    const wrapper = mountSection({
      accounts: [
        chosen(),
        chosen({ external_id: '2', history_loaded: false }),
        chosen({
          external_id: '3',
          status: 'access_lost',
          error: 'Sem acesso',
          last_synced_at: null,
        }),
      ],
    });

    expect(find(wrapper, 'meta-ad-account-1').text()).toContain(
      'META_CAPI.ADS.STATUSES.ok'
    );
    expect(find(wrapper, 'meta-ad-account-1').text()).toContain(
      'META_CAPI.ADS.LAST_SYNC'
    );
    expect(find(wrapper, 'meta-ad-account-2').text()).toContain(
      'META_CAPI.ADS.STATUSES.loading_history'
    );
    expect(find(wrapper, 'meta-ad-account-3').text()).toContain('Sem acesso');
    expect(find(wrapper, 'meta-ad-account-3').text()).toContain(
      'META_CAPI.ADS.NEVER_SYNCED'
    );
  });

  it('saves the checked accounts and tells the page', async () => {
    MetaCapiAPI.getAdAccounts.mockResolvedValue({
      data: { ad_accounts: [listed('2'), listed('3')] },
    });
    MetaCapiAPI.saveAdAccounts.mockResolvedValue({ data: { ads: {} } });
    const wrapper = mountSection({ accounts: [chosen()] });
    await openList(wrapper);

    // Chosen before and no longer listed by Meta: it can still be unchecked.
    expect(find(wrapper, 'meta-ads-option-1').text()).toContain(
      'META_CAPI.ADS.GONE'
    );
    await find(wrapper, 'meta-ads-option-1').find('input').setValue(false);
    await find(wrapper, 'meta-ads-option-3').find('input').setValue(true);
    await find(wrapper, 'meta-ads-form').trigger('submit');
    await flushPromises();

    expect(MetaCapiAPI.saveAdAccounts).toHaveBeenCalledWith(['3']);
    expect(wrapper.emitted('saved')).toEqual([[{ ads: {} }]]);
    expect(find(wrapper, 'meta-ads-form').exists()).toBe(false);
  });

  it('reads and saves the accounts of Google with the texts of Google', async () => {
    GoogleAdsAPI.getAdAccounts.mockResolvedValue({
      data: { ad_accounts: [listed('2')] },
    });
    GoogleAdsAPI.saveAdAccounts.mockResolvedValue({ data: { ads: {} } });
    const wrapper = mountSection(
      { permission: undefined },
      { platform: 'google' }
    );
    expect(find(wrapper, 'google-ads-empty').text()).toBe(
      'GOOGLE_ADS.ADS.EMPTY'
    );
    await find(wrapper, 'google-ads-choose').trigger('click');
    await flushPromises();
    await find(wrapper, 'google-ads-option-2').find('input').setValue(true);
    await find(wrapper, 'google-ads-form').trigger('submit');
    await flushPromises();

    expect(GoogleAdsAPI.saveAdAccounts).toHaveBeenCalledWith(['2']);
    expect(MetaCapiAPI.getAdAccounts).not.toHaveBeenCalled();
    expect(MetaCapiAPI.saveAdAccounts).not.toHaveBeenCalled();
  });

  it('shows the reason when Meta or the server refuses', async () => {
    MetaCapiAPI.getAdAccounts.mockRejectedValue({
      response: { data: { message: 'Espere um pouco' } },
    });
    const wrapper = mountSection();
    await openList(wrapper);

    expect(find(wrapper, 'meta-ads-error').text()).toBe('Espere um pouco');
    expect(find(wrapper, 'meta-ads-choose').exists()).toBe(true);
  });
});
