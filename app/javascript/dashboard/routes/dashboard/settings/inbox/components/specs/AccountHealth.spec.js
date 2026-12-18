import { shallowMount } from '@vue/test-utils';
import ButtonV4 from 'next/button/Button.vue';
import AccountHealth from '../AccountHealth.vue';
import WhatsappAccountNotices from '../WhatsappAccountNotices.vue';
import WhatsappBusinessProfileDialog from '../WhatsappBusinessProfileDialog.vue';

const { locale, isAdmin } = vi.hoisted(() => ({
  locale: { value: 'en' },
  isAdmin: { __v_isRef: true, value: true },
}));

vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin }),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: key => key,
    te: () => false,
    locale,
  }),
}));

describe('AccountHealth', () => {
  const mountComponent = (healthData, props = {}) =>
    shallowMount(AccountHealth, {
      props: { healthData, ...props },
    });

  beforeEach(() => {
    locale.value = 'en';
    isAdmin.value = true;
    vi.spyOn(window, 'open').mockImplementation(() => {});
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('opens the phone numbers page for the correct WhatsApp Business Account', async () => {
    const wrapper = mountComponent({
      business_account_id: 'waba-456',
      business_portfolio_id: 'business-123',
    });

    await wrapper.findComponent(ButtonV4).trigger('click');

    expect(window.open).toHaveBeenCalledWith(
      'https://business.facebook.com/latest/whatsapp_manager/phone_numbers/?business_id=business-123&asset_id=waba-456',
      '_blank'
    );
  });

  it('opens Meta Business Manager when the WhatsApp Business Account ID is unavailable', async () => {
    const wrapper = mountComponent({
      business_portfolio_id: 'business-123',
    });

    await wrapper.findComponent(ButtonV4).trigger('click');

    expect(window.open).toHaveBeenCalledWith(
      'https://business.facebook.com/',
      '_blank'
    );
  });

  it('formats unknown messaging tiers and account modes without exposing translation keys', () => {
    const wrapper = mountComponent({
      messaging_limit_tier: 'TIER_CUSTOM',
      account_mode: 'CUSTOM_MODE',
    });

    expect(wrapper.text()).toContain('Tier Custom');
    expect(wrapper.text()).toContain('Custom Mode');
    expect(wrapper.text()).not.toContain(
      'INBOX_MGMT.ACCOUNT_HEALTH.VALUES.TIERS.TIER_CUSTOM'
    );
    expect(wrapper.text()).not.toContain(
      'INBOX_MGMT.ACCOUNT_HEALTH.VALUES.MODES.CUSTOM_MODE'
    );
  });

  it('formats dates for underscore-based locales', () => {
    locale.value = 'pt_BR';

    const wrapper = mountComponent({
      last_onboarded_time: '2026-05-29T20:11:58+0000',
    });

    expect(wrapper.text()).toContain('2026');
  });

  it('renders multiple business profile websites on separate lines', () => {
    const expectedWebsites =
      'https://business.test\nhttps://docs.business.test';
    const wrapper = mountComponent({
      business_profile: {
        websites: expectedWebsites.split('\n'),
      },
    });

    const websites = wrapper
      .findAll('span')
      .find(element => element.text() === expectedWebsites);

    expect(websites).toBeDefined();
  });

  it('lets only an administrator edit a business profile that was loaded', async () => {
    const profile = { about: 'Hello' };
    const wrapper = mountComponent(
      { business_profile: profile, verified_name: 'Example Shop' },
      { inboxId: 7 }
    );

    const dialog = wrapper.findComponent(WhatsappBusinessProfileDialog);
    expect(dialog.props()).toEqual({
      inboxId: 7,
      profile,
      displayName: 'Example Shop',
    });
    dialog.vm.$emit('updated', { about: 'New' });
    expect(wrapper.emitted('businessProfileUpdated')).toEqual([
      [{ about: 'New' }],
    ]);

    isAdmin.value = false;
    const asAgent = mountComponent(
      { business_profile: profile },
      { inboxId: 7 }
    );
    expect(asAgent.findComponent(WhatsappBusinessProfileDialog).exists()).toBe(
      false
    );

    isAdmin.value = true;
    const notLoaded = mountComponent(
      { business_profile: null },
      { inboxId: 7 }
    );
    expect(
      notLoaded.findComponent(WhatsappBusinessProfileDialog).exists()
    ).toBe(false);
  });

  it('shows specific guidance for an expired display name status', () => {
    const wrapper = mountComponent({ name_status: 'EXPIRED' });

    expect(wrapper.text()).toContain(
      'INBOX_MGMT.ACCOUNT_HEALTH.FIELDS.DISPLAY_NAME_STATUS.DESCRIPTIONS.EXPIRED'
    );
    expect(wrapper.text()).not.toContain(
      'INBOX_MGMT.ACCOUNT_HEALTH.FIELDS.DISPLAY_NAME_STATUS.DESCRIPTIONS.UNKNOWN'
    );
  });

  it('keeps the notices of Meta visible when the health data fails', () => {
    const wrapper = mountComponent(null, {
      inboxId: 7,
      healthError: { type: 'api', message: 'Offline' },
    });

    expect(wrapper.findComponent(WhatsappAccountNotices).props('inboxId')).toBe(
      7
    );
    expect(
      mountComponent(null).findComponent(WhatsappAccountNotices).exists()
    ).toBe(false);
  });

  it('shows the current error instead of stale health data', () => {
    const wrapper = mountComponent(
      { verified_name: 'Stale Business Name' },
      {
        healthError: {
          type: 'authorization',
          message: 'The connection needs to be refreshed',
        },
        isEmbeddedSignup: true,
      }
    );

    expect(wrapper.text()).toContain('The connection needs to be refreshed');
    expect(wrapper.text()).not.toContain('Stale Business Name');
  });
  describe('webhook URL', () => {
    const single = 'https://chat.example.test/webhooks/whatsapp';
    const legacy = 'https://chat.example.test/webhooks/whatsapp/+5521000000001';
    const health = configured => ({
      webhook_configuration: { application: configured },
      expected_webhook_url: single,
      accepted_webhook_urls: [single],
    });

    it('treats the single URL as configured', () => {
      const wrapper = mountComponent(health(single));

      expect(wrapper.text()).toContain(
        'INBOX_MGMT.ACCOUNT_HEALTH.WEBHOOK.CONFIGURED_SUCCESS'
      );
      expect(wrapper.text()).not.toContain(
        'INBOX_MGMT.ACCOUNT_HEALTH.WEBHOOK.URL_MISMATCH'
      );
    });

    it.each([legacy, 'https://other.example.test/hook'])(
      'flags %s and shows the single one as expected',
      configured => {
        const wrapper = mountComponent(health(configured));

        expect(wrapper.text()).toContain(
          'INBOX_MGMT.ACCOUNT_HEALTH.WEBHOOK.URL_MISMATCH'
        );
        expect(wrapper.text()).toContain(single);
      }
    );

    describe('guidance', () => {
      const GUIDANCE = 'INBOX_MGMT.ACCOUNT_HEALTH.WEBHOOK.GUIDANCE';
      const other = 'https://other.example.test/hook';
      const mountWith = webhookConfiguration =>
        mountComponent({
          ...health(undefined),
          webhook_configuration: webhookConfiguration,
        });

      it.each([
        ['NOT_CONFIGURED', {}],
        ['URL_MISMATCH', { application: other }],
        ['OWN_ADDRESS', { phone_number: other, application: single }],
        [
          'OWN_ADDRESS',
          { whatsapp_business_account: other, application: single },
        ],
      ])(
        'shows %s and only leads to the configuration tab',
        async (key, configuration) => {
          const wrapper = mountWith(configuration);
          expect(wrapper.text()).toContain(`${GUIDANCE}.${key}`);

          const buttons = wrapper
            .findAllComponents(ButtonV4)
            .filter(button => !button.props('icon'));
          expect(buttons).toHaveLength(2);
          await buttons[1].trigger('click');

          expect(wrapper.emitted('goToConfiguration')).toHaveLength(1);
        }
      );

      it('shows nothing to do once the webhook is configured', () => {
        const wrapper = mountWith({ application: single });

        expect(wrapper.text()).not.toContain(GUIDANCE);
        expect(wrapper.text()).not.toContain(
          'INBOX_MGMT.ACCOUNT_HEALTH.ERRORS.GO_TO_CONFIGURATION'
        );
      });
    });
  });
});
