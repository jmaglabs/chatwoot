import { mount, flushPromises } from '@vue/test-utils';
import InstagramAdsLogin from '../components/InstagramAdsLogin.vue';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import instagramClient from 'dashboard/api/channel/instagramClient';

vi.mock('dashboard/api/metaCapi', () => ({ default: { checkToken: vi.fn() } }));
vi.mock('dashboard/api/channel/instagramClient', () => ({
  default: { generateAuthorization: vi.fn() },
}));

const mountLogin = async (status, props = {}) => {
  const wrapper = mount(InstagramAdsLogin, {
    props: {
      login: { inbox_id: 12, inbox_name: '[TESTE] Loja', status },
      permission: 'ads_read',
      ...props,
    },
    global: { stubs: { Icon: true, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};
const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('InstagramAdsLogin', () => {
  const { location } = window;

  beforeEach(() => {
    vi.clearAllMocks();
    delete window.location;
    window.location = { href: '' };
  });
  afterEach(() => {
    window.location = location;
  });

  it('only says which login is in use when it reads the ads', async () => {
    const wrapper = await mountLogin('ok');

    expect(find(wrapper, 'meta-ads-login-status').text()).toBe(
      'META_CAPI.ADS.LOGIN.STATUSES.ok'
    );
    expect(find(wrapper, 'meta-ads-login-reconnect').exists()).toBe(false);
    expect(MetaCapiAPI.checkToken).not.toHaveBeenCalled();
  });

  it('offers to reconnect a working login when Meta lists no ad account', async () => {
    const wrapper = await mountLogin('ok', { offerReconnect: true });

    expect(find(wrapper, 'meta-ads-login-reconnect').exists()).toBe(true);
  });

  it.each(['missing', 'expired'])(
    'reconnects the same inbox and comes back to this page: %s',
    async status => {
      instagramClient.generateAuthorization.mockResolvedValue({
        data: { url: 'https://www.facebook.com/dialog/oauth' },
      });
      const wrapper = await mountLogin(status);
      expect(find(wrapper, 'meta-ads-login-status').text()).toBe(
        `META_CAPI.ADS.LOGIN.STATUSES.${status}`
      );

      await find(wrapper, 'meta-ads-login-reconnect').trigger('click');
      await flushPromises();

      expect(instagramClient.generateAuthorization).toHaveBeenCalledWith({
        inbox_id: 12,
        return_to: 'meta_ads',
      });
      expect(window.location.href).toBe(
        'https://www.facebook.com/dialog/oauth'
      );
    }
  );

  it('comes back to the inbox when the page asks for no other place', async () => {
    instagramClient.generateAuthorization.mockResolvedValue({
      data: { url: 'https://www.facebook.com/dialog/oauth' },
    });
    const wrapper = await mountLogin('missing', { returnTo: '' });

    await find(wrapper, 'meta-ads-login-reconnect').trigger('click');
    await flushPromises();

    expect(instagramClient.generateAuthorization).toHaveBeenCalledWith({
      inbox_id: 12,
    });
  });

  it('asks Meta once when nobody checked yet, and again on request', async () => {
    MetaCapiAPI.checkToken.mockResolvedValueOnce({ data: { ads: {} } });
    const wrapper = await mountLogin('unchecked');
    expect(MetaCapiAPI.checkToken).toHaveBeenCalledTimes(1);
    expect(wrapper.emitted('checked')).toEqual([[{ ads: {} }]]);

    MetaCapiAPI.checkToken.mockRejectedValueOnce({
      response: { data: { message: 'Espere um pouco' } },
    });
    await find(wrapper, 'meta-ads-login-check').trigger('click');
    await flushPromises();
    expect(find(wrapper, 'meta-ads-login-error').text()).toBe(
      'Espere um pouco'
    );
  });

  it('says when the reconnection cannot start', async () => {
    instagramClient.generateAuthorization.mockRejectedValue(new Error('x'));
    const wrapper = await mountLogin('missing');

    await find(wrapper, 'meta-ads-login-reconnect').trigger('click');
    await flushPromises();

    expect(find(wrapper, 'meta-ads-login-error').text()).toBe(
      'INBOX_MGMT.ADD.INSTAGRAM.ERROR_AUTH'
    );
  });
});
