import { shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import { createStore } from 'vuex';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import { ACCOUNT_MODULE_FLAGS } from 'dashboard/featureFlags';
import ChannelList from '../ChannelList.vue';
import ChannelFactory from '../ChannelFactory.vue';
import Sms from '../channels/Sms.vue';
import Telegram from '../channels/Telegram.vue';

vi.mock('vue-router');
vi.mock('dashboard/composables/useAccount');
vi.mock('dashboard/composables/store');

// Account with every resource on except the given ones (Super Admin > Recursos).
const accountWithout = (...off) => ({
  id: 1,
  features: Object.fromEntries(
    ACCOUNT_MODULE_FLAGS.filter(flag => !off.includes(flag)).map(flag => [
      flag,
      true,
    ])
  ),
});

const storeFor = account =>
  createStore({
    getters: {
      getCurrentAccountId: () => 1,
      'accounts/getAccount': () => () => account,
    },
  });

describe('inbox channel picker with account resources', () => {
  const mountList = account => {
    useRouter.mockReturnValue({ push: vi.fn() });
    useMapGetter.mockReturnValue(ref({}));
    useAccount.mockReturnValue({
      accountId: ref(1),
      currentAccount: ref(account),
      isOnChatwootCloud: ref(false),
    });
    return shallowMount(ChannelList);
  };
  const cardKeys = wrapper =>
    wrapper
      .findAllComponents({ name: 'ChannelItem' })
      .map(item => item.props('channel').key);

  it('lists every channel while all resources are on', () => {
    expect(cardKeys(mountList(accountWithout()))).toEqual([
      'website',
      'facebook',
      'whatsapp',
      'sms',
      'email',
      'api',
      'telegram',
      'line',
      'instagram',
      'twilio_voice',
      'google_business',
    ]);
  });

  it('opens the page of Google Business, which is not an inbox', () => {
    const wrapper = mountList(accountWithout());
    const { push } = useRouter.mock.results.at(-1).value;
    const click = key =>
      wrapper
        .findAllComponents({ name: 'ChannelItem' })
        .find(item => item.props('channel').key === key)
        .vm.$emit('channelItemClick', key);

    click('google_business');
    expect(push).toHaveBeenLastCalledWith({
      name: 'google_business_settings',
      params: { accountId: 1 },
    });

    click('line');
    expect(push).toHaveBeenLastCalledWith({
      name: 'settings_inboxes_page_channel',
      params: { sub_page: 'line', accountId: 1 },
    });
  });

  it('drops the cards of channels that were turned off', () => {
    const keys = cardKeys(
      mountList(
        accountWithout('channel_telegram', 'channel_api', 'channel_twilio')
      )
    );

    expect(keys).not.toContain('telegram');
    expect(keys).not.toContain('api');
    expect(keys).not.toContain('twilio_voice');
    // SMS stays through Bandwidth, WhatsApp through the other providers.
    expect(keys).toContain('sms');
    expect(keys).toContain('whatsapp');
  });

  it('keeps every card while the account is still loading', () => {
    expect(cardKeys(mountList(undefined))).toContain('telegram');
  });

  it('explains a direct link to a channel that was turned off', () => {
    const off = shallowMount(ChannelFactory, {
      props: { channelName: 'telegram' },
      global: { plugins: [storeFor(accountWithout('channel_telegram'))] },
    });
    expect(off.find('[data-test-id="channel-resource-off"]').exists()).toBe(
      true
    );
    expect(off.findComponent(Telegram).exists()).toBe(false);

    const on = shallowMount(ChannelFactory, {
      props: { channelName: 'telegram' },
      global: { plugins: [storeFor(accountWithout())] },
    });
    expect(on.findComponent(Telegram).exists()).toBe(true);
  });

  describe('SMS providers', () => {
    const mountSms = account =>
      shallowMount(Sms, { global: { plugins: [storeFor(account)] } });
    const options = wrapper =>
      wrapper.findAll('option').map(option => option.attributes('value'));

    it('offers only the providers whose resource is on', () => {
      expect(options(mountSms(accountWithout()))).toEqual([
        'twilio',
        '360dialog',
      ]);
      const bandwidthOnly = mountSms(accountWithout('channel_twilio'));
      expect(options(bandwidthOnly)).toEqual(['360dialog']);
      expect(
        bandwidthOnly.findComponent({ name: 'BandwidthSms' }).exists()
      ).toBe(true);
    });

    it('explains when no SMS provider is left', () => {
      const wrapper = mountSms(accountWithout('channel_twilio', 'channel_sms'));
      expect(wrapper.find('[data-test-id="sms-provider-off"]').exists()).toBe(
        true
      );
      expect(options(wrapper)).toEqual([]);
    });
  });
});
