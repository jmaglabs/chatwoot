import { shallowMount } from '@vue/test-utils';
import ButtonV4 from 'next/button/Button.vue';
import AccountHealth from '../AccountHealth.vue';

const { locale } = vi.hoisted(() => ({ locale: { value: 'en' } }));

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

  it('shows specific guidance for an expired display name status', () => {
    const wrapper = mountComponent({ name_status: 'EXPIRED' });

    expect(wrapper.text()).toContain(
      'INBOX_MGMT.ACCOUNT_HEALTH.FIELDS.DISPLAY_NAME_STATUS.DESCRIPTIONS.EXPIRED'
    );
    expect(wrapper.text()).not.toContain(
      'INBOX_MGMT.ACCOUNT_HEALTH.FIELDS.DISPLAY_NAME_STATUS.DESCRIPTIONS.UNKNOWN'
    );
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

    describe('register button', () => {
      const HINT = 'INBOX_MGMT.ACCOUNT_HEALTH.WEBHOOK.REGISTER_HINT';
      const open = vi.fn();
      const close = vi.fn();
      const mountWithDialog = configured =>
        shallowMount(AccountHealth, {
          props: { healthData: health(configured) },
          global: {
            stubs: {
              Dialog: {
                name: 'Dialog',
                emits: ['confirm', 'close'],
                setup: (_, { expose }) => {
                  expose({ open, close });
                  return () => null;
                },
              },
            },
          },
        });
      const registerButton = wrapper => wrapper.findAllComponents(ButtonV4)[1];

      beforeEach(() => {
        open.mockClear();
        close.mockClear();
      });

      it.each([undefined, 'https://other.example.test/hook'])(
        'explains itself and asks before changing the destination (%s)',
        async configured => {
          const wrapper = mountWithDialog(configured);
          expect(wrapper.text()).toContain(HINT);

          await registerButton(wrapper).trigger('click');

          expect(open).toHaveBeenCalledOnce();
          expect(wrapper.emitted('registerWebhook')).toBeUndefined();

          await wrapper.findComponent({ name: 'Dialog' }).vm.$emit('confirm');

          expect(close).toHaveBeenCalledOnce();
          expect(wrapper.emitted('registerWebhook')).toHaveLength(1);
        }
      );

      it('does not register when the dialog is closed', async () => {
        const wrapper = mountWithDialog(undefined);
        await registerButton(wrapper).trigger('click');
        await wrapper.findComponent({ name: 'Dialog' }).vm.$emit('close');

        expect(wrapper.emitted('registerWebhook')).toBeUndefined();
      });

      it('shows no hint once the webhook is configured', () => {
        expect(mountWithDialog(single).text()).not.toContain(HINT);
      });
    });
  });
});
