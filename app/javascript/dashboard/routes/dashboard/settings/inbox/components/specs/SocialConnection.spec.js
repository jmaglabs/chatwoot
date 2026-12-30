import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { createStore } from 'vuex';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import socialConnectionsAPI from 'dashboard/api/socialConnections';
import SocialConnection from '../SocialConnection.vue';

vi.mock('dashboard/api/socialConnections', () => ({
  default: { get: vi.fn() },
}));
vi.mock('dashboard/api/metaCapi', () => ({
  default: { getSettings: vi.fn(), checkToken: vi.fn() },
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));

const facebook = { id: 5, channel_type: 'Channel::FacebookPage' };
const store = createStore({
  getters: { 'inboxes/getInbox': () => () => facebook },
});

const mountCard = async (connection, inbox = facebook) => {
  socialConnectionsAPI.get.mockResolvedValue({
    data: { payload: [{ id: 99, can_publish: true }, connection] },
  });
  const wrapper = mount(SocialConnection, {
    props: { inbox },
    global: {
      plugins: [store],
      stubs: {
        Reauthorize: { template: '<div><slot /></div>' },
        RouterLink: RouterLinkStub,
      },
    },
  });
  const loading = wrapper.text();
  await flushPromises();
  return {
    wrapper,
    loading,
    use: key => wrapper.find(`[data-testid="social-use-${key}"]`).text(),
    reconnect: () => wrapper.find('[data-testid="reconnect"]'),
    adsReconnect: () =>
      wrapper.find('[data-testid="meta-ads-login-reconnect"]'),
    chooseAccounts: () =>
      wrapper.find('[data-testid="social-choose-ad-accounts"]'),
  };
};

const page = { id: 5, network: 'facebook', name: 'Facebook' };

const instagram = { id: 5, channel_type: 'Channel::Instagram' };
const allowed = {
  id: 5,
  network: 'instagram',
  can_comment: true,
  can_publish: true,
};
const adsOf = (status, over = {}) => ({
  data: {
    ads: {
      required_permission: 'ads_read',
      login: { inbox_id: 5, inbox_name: 'Loja', status },
      accounts: [],
      ...over,
    },
  },
});

describe('SocialConnection', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    MetaCapiAPI.getSettings.mockResolvedValue({ data: { ads: null } });
  });

  it('shows one connection for messages, comments and posts, and what is missing', async () => {
    const { wrapper, loading, use, reconnect } = await mountCard({
      ...page,
      can_comment: true,
      can_publish: false,
    });

    expect(loading).toContain('CHECKING');
    expect(wrapper.text()).toContain('TITLE_FACEBOOK');
    expect(use('messages')).toContain('.ALLOWED');
    expect(use('comments')).toContain('.ALLOWED');
    expect(use('posts')).toContain('NOT_ALLOWED');
    expect(reconnect().exists()).toBe(true);
  });

  it('asks for nothing when everything is allowed', async () => {
    const { wrapper, reconnect } = await mountCard(allowed, instagram);

    expect(wrapper.text()).toContain('TITLE_INSTAGRAM');
    expect(wrapper.text()).toContain('MESSAGES_INSTAGRAM');
    expect(reconnect().exists()).toBe(false);
  });

  it('does not guess when Meta did not say or the request failed', async () => {
    const unknown = await mountCard({
      ...page,
      can_comment: null,
      can_publish: null,
    });
    expect(unknown.use('comments')).toContain('UNKNOWN');
    expect(unknown.reconnect().exists()).toBe(false);

    socialConnectionsAPI.get.mockRejectedValue(new Error('offline'));
    const failed = mount(SocialConnection, {
      props: { inbox: facebook },
      global: { plugins: [store] },
    });
    await flushPromises();
    expect(failed.text()).toContain('UNKNOWN');
    expect(failed.text()).not.toContain('CHECKING');
  });

  it('leaves an expired login to the notice of the page', async () => {
    const { use, reconnect } = await mountCard(
      { ...page, can_comment: false, can_publish: false },
      { ...facebook, reauthorization_required: true }
    );
    expect(use('messages')).toContain('NOT_ALLOWED');
    expect(reconnect().exists()).toBe(false);
  });

  describe('ads', () => {
    it.each(['missing', 'expired'])(
      'says the ads are blocked and offers one button: %s',
      async status => {
        MetaCapiAPI.getSettings.mockResolvedValue(adsOf(status));
        const card = await mountCard(
          { ...allowed, can_publish: false },
          instagram
        );

        expect(card.use('ads')).toContain('NOT_ALLOWED');
        expect(card.adsReconnect().exists()).toBe(true);
        expect(card.reconnect().exists()).toBe(false);
        expect(card.chooseAccounts().exists()).toBe(false);
      }
    );

    it('asks for the ad accounts only while there is none', async () => {
      MetaCapiAPI.getSettings.mockResolvedValue(adsOf('ok'));
      const none = await mountCard(allowed, instagram);
      expect(none.use('ads')).toContain('.ALLOWED');
      expect(none.adsReconnect().exists()).toBe(false);
      expect(none.wrapper.findComponent(RouterLinkStub).props('to')).toEqual({
        name: 'meta_capi_settings',
      });

      MetaCapiAPI.getSettings.mockResolvedValue(
        adsOf('ok', { accounts: [{ external_id: '1' }] })
      );
      const some = await mountCard(allowed, instagram);
      expect(some.chooseAccounts().exists()).toBe(false);
    });

    it('takes the answer of Meta when nobody had checked yet', async () => {
      MetaCapiAPI.getSettings.mockResolvedValue(adsOf('unchecked'));
      MetaCapiAPI.checkToken.mockResolvedValue(
        adsOf('ok', { accounts: [{ external_id: '1' }] })
      );
      const { use, adsReconnect } = await mountCard(allowed, instagram);

      expect(MetaCapiAPI.checkToken).toHaveBeenCalledTimes(1);
      expect(use('ads')).toContain('.ALLOWED');
      expect(adsReconnect().exists()).toBe(false);
    });

    it('leaves an expired login to the notice of the page', async () => {
      MetaCapiAPI.getSettings.mockResolvedValue(adsOf('expired'));
      const { adsReconnect } = await mountCard(allowed, {
        ...instagram,
        reauthorization_required: true,
      });

      expect(adsReconnect().exists()).toBe(false);
    });

    it('says nothing without ads, for another inbox, after a failure or on Facebook', async () => {
      const hasAds = ({ wrapper }) =>
        wrapper.find('[data-testid="social-use-ads"]').exists();
      expect(hasAds(await mountCard(allowed, instagram))).toBe(false);

      MetaCapiAPI.getSettings.mockResolvedValue(
        adsOf('missing', { login: { inbox_id: 6, status: 'missing' } })
      );
      expect(hasAds(await mountCard(allowed, instagram))).toBe(false);

      MetaCapiAPI.getSettings.mockRejectedValue(new Error('offline'));
      expect(hasAds(await mountCard(allowed, instagram))).toBe(false);

      MetaCapiAPI.getSettings.mockClear();
      await mountCard(page);
      expect(MetaCapiAPI.getSettings).not.toHaveBeenCalled();
    });
  });
});
