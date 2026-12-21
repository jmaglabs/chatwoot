import { shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import Whatsapp from '../channels/Whatsapp.vue';
import WhatsappEmbeddedSignup from '../channels/WhatsappEmbeddedSignup.vue';
import WhatsappManualSetup from '../channels/WhatsappManualSetup.vue';
import WahaWhatsapp from '../channels/waha/WahaWhatsapp.vue';

vi.mock('vue-router');
vi.mock('dashboard/composables/useAccount');

describe('WhatsApp inbox setup', () => {
  const push = vi.fn();

  const mountSetup = ({
    quickSetupEnabled,
    query = { provider: 'whatsapp' },
    offModules = [],
  }) => {
    useRoute.mockReturnValue({ name: 'whatsapp', params: {}, query });
    useAccount.mockReturnValue({
      isOnChatwootCloud: ref(true),
      isMetaInboxCreationDisabled: ref(false),
      isCloudFeatureEnabled: flag =>
        flag === FEATURE_FLAGS.WHATSAPP_EMBEDDED_SIGNUP_FLOW &&
        quickSetupEnabled,
      isModuleOn: flag => !offModules.includes(flag),
    });

    return shallowMount(Whatsapp);
  };

  beforeEach(() => {
    vi.stubGlobal('chatwootConfig', { whatsappAppId: 'test-app' });
    useRouter.mockReturnValue({ push });
    push.mockClear();
  });

  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it('shows Quick setup directly to accounts with the flag', () => {
    const wrapper = mountSetup({ quickSetupEnabled: true });

    expect(wrapper.findComponent(WhatsappEmbeddedSignup).exists()).toBe(true);
  });

  it('shows manual setup without offering an access request when the flag is off', () => {
    const wrapper = mountSetup({ quickSetupEnabled: false });

    expect(wrapper.findComponent(WhatsappManualSetup).exists()).toBe(true);
    expect(wrapper.findComponent(WhatsappEmbeddedSignup).exists()).toBe(false);
    expect(
      wrapper.findComponent({ name: 'WhatsappAccessRequestDialog' }).exists()
    ).toBe(false);
  });

  const selectors = wrapper =>
    wrapper.findAllComponents({ name: 'ChannelSelector' });
  const selectorFor = (wrapper, key) =>
    selectors(wrapper).find(
      selector => selector.attributes('data-provider') === key
    );

  it('offers only the official, Twilio and unofficial groups first', () => {
    const wrapper = mountSetup({ quickSetupEnabled: true, query: {} });

    expect(
      selectors(wrapper).map(selector => selector.attributes('data-provider'))
    ).toEqual(['official', 'twilio', 'unofficial']);
  });

  it.each([
    [{}, 'xl:grid-cols-3'],
    [{ provider: 'official' }, 'sm:grid-cols-2'],
    [{ provider: 'unofficial' }, 'xl:grid-cols-4'],
  ])(
    'lays the cards side by side in equal columns for %o',
    (query, widestColumns) => {
      const wrapper = mountSetup({ quickSetupEnabled: true, query });
      const grid = wrapper.find('[data-test-id="whatsapp-provider-grid"]');

      expect(grid.classes()).toEqual(
        expect.arrayContaining(['grid', 'grid-cols-1', widestColumns])
      );
      expect(grid.classes()).not.toContain('flex-wrap');
    }
  );

  it('keeps the official step at two columns', () => {
    const wrapper = mountSetup({
      quickSetupEnabled: true,
      query: { provider: 'official' },
    });
    const grid = wrapper.find('[data-test-id="whatsapp-provider-grid"]');

    expect(grid.classes()).not.toContain('xl:grid-cols-4');
    expect(grid.classes()).not.toContain('xl:grid-cols-3');
  });

  it('routes the official card straight to manual setup without embedded signup', () => {
    const wrapper = mountSetup({ quickSetupEnabled: false, query: {} });

    selectorFor(wrapper, 'official').vm.$emit('click');
    expect(push).toHaveBeenCalledWith({
      name: 'whatsapp',
      params: {},
      query: { provider: 'whatsapp_manual' },
    });
  });

  it('lets the admin choose embedded signup or manual setup when embedded signup is on', () => {
    const wrapper = mountSetup({ quickSetupEnabled: true, query: {} });
    selectorFor(wrapper, 'official').vm.$emit('click');
    expect(push).toHaveBeenCalledWith({
      name: 'whatsapp',
      params: {},
      query: { provider: 'official' },
    });

    const official = mountSetup({
      quickSetupEnabled: true,
      query: { provider: 'official' },
    });
    expect(
      selectors(official).map(selector => selector.attributes('data-provider'))
    ).toEqual(['whatsapp', 'whatsapp_manual']);
    expect(selectorFor(official, 'whatsapp').attributes('disabled')).toBe(
      'false'
    );

    push.mockClear();
    selectorFor(official, 'whatsapp').vm.$emit('click');
    expect(push).toHaveBeenCalledWith({
      name: 'whatsapp',
      params: {},
      query: { provider: 'whatsapp' },
    });
  });

  it('shows embedded signup as turned off when the Meta app is not set', () => {
    vi.stubGlobal('chatwootConfig', { whatsappAppId: '' });
    const official = mountSetup({
      quickSetupEnabled: true,
      query: { provider: 'official' },
    });
    const embedded = selectorFor(official, 'whatsapp');

    expect(embedded.attributes('disabled')).toBe('true');
    expect(embedded.props('badge')).toBe(
      'INBOX_MGMT.ADD.WHATSAPP.PICKER.DISABLED'
    );
  });

  describe('WAHA provider', () => {
    const providerTitles = wrapper =>
      wrapper
        .findAllComponents({ name: 'ChannelSelector' })
        .map(selector => selector.props('title'));

    it('lists WAHA, Evolution API, Z-API and Uazapi in the unofficial group', () => {
      const wrapper = mountSetup({
        quickSetupEnabled: false,
        query: { provider: 'unofficial' },
      });

      expect(
        selectors(wrapper).map(selector => selector.attributes('data-provider'))
      ).toEqual(['waha', 'evolution', 'zapi', 'uazapi']);
      ['evolution', 'zapi', 'uazapi'].forEach(key => {
        const card = selectorFor(wrapper, key);
        expect(card.attributes('disabled')).toBe('true');
        expect(card.props('badge')).toBe(
          'INBOX_MGMT.ADD.WHATSAPP.PICKER.NOT_CONFIGURED'
        );
        expect(card.props('description')).toBe(
          'INBOX_MGMT.ADD.WHATSAPP.PICKER.QR_NOT_CONFIGURED'
        );
      });
    });

    it('turns on only the providers the Super Admin set up', () => {
      vi.stubGlobal('chatwootConfig', {
        whatsappAppId: 'test-app',
        whatsappQrProviders: ['zapi'],
      });
      const wrapper = mountSetup({
        quickSetupEnabled: false,
        query: { provider: 'unofficial' },
      });

      const zapi = selectorFor(wrapper, 'zapi');
      expect(zapi.attributes('disabled')).toBe('false');
      expect(zapi.props('badge')).toBe('');
      expect(zapi.props('description')).toBe(
        'INBOX_MGMT.ADD.WHATSAPP.PICKER.Z_API_DESC'
      );
      expect(selectorFor(wrapper, 'evolution').attributes('disabled')).toBe(
        'true'
      );

      zapi.vm.$emit('click');
      expect(push).toHaveBeenCalledWith({
        name: 'whatsapp',
        params: {},
        query: { provider: 'zapi' },
      });
    });

    it.each(['evolution', 'zapi', 'uazapi'])(
      'opens the QR form for %s only while it is set up',
      provider => {
        const off = mountSetup({
          quickSetupEnabled: false,
          query: { provider },
        });
        expect(off.findComponent(WahaWhatsapp).exists()).toBe(false);
        expect(
          off.find('[data-test-id="whatsapp-qr-not-configured"]').exists()
        ).toBe(true);

        vi.stubGlobal('chatwootConfig', {
          whatsappAppId: 'test-app',
          whatsappQrProviders: [provider],
        });
        const on = mountSetup({
          quickSetupEnabled: false,
          query: { provider },
        });
        const form = on.findComponent(WahaWhatsapp);
        expect(form.exists()).toBe(true);
        expect(form.props('provider')).toBe(provider);
      }
    );

    it('hides the QR providers when the WhatsApp Web resource is off', () => {
      vi.stubGlobal('chatwootConfig', {
        whatsappAppId: 'test-app',
        whatsappQrProviders: ['evolution', 'zapi', 'uazapi'],
      });
      const wrapper = mountSetup({
        quickSetupEnabled: false,
        query: { provider: 'evolution' },
        offModules: ['channel_whatsapp_waha'],
      });

      expect(wrapper.findComponent(WahaWhatsapp).exists()).toBe(false);
      expect(
        wrapper.find('[data-test-id="whatsapp-provider-off"]').exists()
      ).toBe(true);
    });

    it('shows WAHA turned off with a notice until the Super Admin sets it up', () => {
      const off = mountSetup({
        quickSetupEnabled: false,
        query: { provider: 'unofficial' },
      });
      const offCard = selectorFor(off, 'waha');
      expect(offCard.attributes('disabled')).toBe('true');
      expect(offCard.props('description')).toBe(
        'INBOX_MGMT.ADD.WHATSAPP.PICKER.WAHA_NOT_CONFIGURED'
      );
      expect(providerTitles(off)).toContain(
        'INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.WAHA'
      );

      vi.stubGlobal('chatwootConfig', {
        whatsappAppId: 'test-app',
        wahaEnabled: 'true',
      });
      const on = mountSetup({
        quickSetupEnabled: false,
        query: { provider: 'unofficial' },
      });
      const onCard = selectorFor(on, 'waha');
      expect(onCard.attributes('disabled')).toBe('false');
      onCard.vm.$emit('click');
      expect(push).toHaveBeenCalledWith({
        name: 'whatsapp',
        params: {},
        query: { provider: 'waha' },
      });
    });

    it('opens the WAHA form only while WAHA is enabled', () => {
      const disabled = mountSetup({
        quickSetupEnabled: false,
        query: { provider: 'waha' },
      });
      expect(disabled.findComponent(WahaWhatsapp).exists()).toBe(false);

      vi.stubGlobal('chatwootConfig', {
        whatsappAppId: 'test-app',
        wahaEnabled: 'true',
      });
      const enabled = mountSetup({
        quickSetupEnabled: false,
        query: { provider: 'waha' },
      });
      expect(enabled.findComponent(WahaWhatsapp).exists()).toBe(true);
    });
  });

  describe('account resources', () => {
    const offBanner = wrapper =>
      wrapper.find('[data-test-id="whatsapp-provider-off"]');

    it('drops the groups whose resources are off', () => {
      const wrapper = mountSetup({
        quickSetupEnabled: true,
        query: {},
        offModules: ['channel_twilio', 'channel_whatsapp_waha'],
      });

      expect(
        selectors(wrapper).map(selector => selector.attributes('data-provider'))
      ).toEqual(['official']);
    });

    it('keeps only the official provider that is still on', () => {
      const wrapper = mountSetup({
        quickSetupEnabled: true,
        query: { provider: 'official' },
        offModules: ['channel_whatsapp_embedded'],
      });

      expect(
        selectors(wrapper).map(selector => selector.attributes('data-provider'))
      ).toEqual(['whatsapp_manual']);
    });

    it('explains the unofficial step when WAHA is off', () => {
      vi.stubGlobal('chatwootConfig', {
        whatsappAppId: 'test-app',
        wahaEnabled: 'true',
      });
      const wrapper = mountSetup({
        quickSetupEnabled: false,
        query: { provider: 'unofficial' },
        offModules: ['channel_whatsapp_waha'],
      });

      expect(selectorFor(wrapper, 'waha')).toBeUndefined();
      expect(offBanner(wrapper).exists()).toBe(true);
    });

    it('explains instead of opening a provider whose resource is off', () => {
      vi.stubGlobal('chatwootConfig', {
        whatsappAppId: 'test-app',
        wahaEnabled: 'true',
      });
      const wrapper = mountSetup({
        quickSetupEnabled: false,
        query: { provider: 'waha' },
        offModules: ['channel_whatsapp_waha'],
      });

      expect(wrapper.findComponent(WahaWhatsapp).exists()).toBe(false);
      expect(offBanner(wrapper).exists()).toBe(true);
    });

    it('refuses the manual setup link when the Cloud API is off', () => {
      const wrapper = mountSetup({
        quickSetupEnabled: false,
        query: { provider: 'whatsapp_manual' },
        offModules: ['channel_whatsapp_cloud'],
      });

      expect(wrapper.findComponent(WhatsappManualSetup).exists()).toBe(false);
      expect(offBanner(wrapper).exists()).toBe(true);
    });
  });
});
