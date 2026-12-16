import { nextTick } from 'vue';
import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import SmtpSettings from '../SmtpSettings.vue';

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

const mountSettings = inbox =>
  shallowMount(SmtpSettings, {
    props: {
      inbox: {
        id: 1,
        smtp_enabled: true,
        smtp_address: 'smtp.example.com',
        smtp_login: 'support@example.com',
        smtp_password: 'password',
        smtp_domain: 'example.com',
        smtp_openssl_verify_mode: 'none',
        smtp_authentication: 'login',
        ...inbox,
      },
    },
    global: {
      plugins: [
        createStore({
          getters: {
            'inboxes/getUIFlags': () => ({ isUpdatingSMTP: false }),
          },
        }),
      ],
      mocks: { $t: key => key },
      stubs: {
        SettingsFieldSection: {
          template: '<section><slot /></section>',
        },
        'woot-input': true,
      },
    },
  });

describe('SmtpSettings', () => {
  it('warns when port 465 is combined with STARTTLS', async () => {
    const wrapper = mountSettings({
      smtp_port: 465,
      smtp_enable_ssl_tls: false,
      smtp_enable_starttls_auto: true,
    });
    await nextTick();

    expect(wrapper.find('.smtp-port-warning').text()).toBe(
      'INBOX_MGMT.SMTP.WARNINGS.PORT_465_WITH_STARTTLS'
    );
  });

  it('moves to the matching port when the encryption changes', async () => {
    const wrapper = mountSettings({
      smtp_port: 587,
      smtp_enable_ssl_tls: false,
      smtp_enable_starttls_auto: true,
    });
    await nextTick();
    expect(wrapper.find('.smtp-port-warning').exists()).toBe(false);

    wrapper.vm.handleEncryptionChange({ id: 'ssl' });
    await nextTick();

    expect(wrapper.vm.port).toBe(465);
    expect(wrapper.vm.ssl).toBe(true);
    expect(wrapper.find('.smtp-port-warning').exists()).toBe(false);
  });

  it('keeps the browser from filling the mailbox credentials', async () => {
    const wrapper = mountSettings({
      smtp_port: 587,
      smtp_enable_starttls_auto: true,
    });
    await nextTick();

    expect(wrapper.find('form').attributes('autocomplete')).toBe('off');
    const password = wrapper.find('woot-input-stub[type="password"]');
    expect(password.attributes('autocomplete')).toBe('new-password');
    const help = wrapper.find(
      'woot-input-stub[help-text="INBOX_MGMT.SMTP.DOMAIN.HELP"]'
    );
    expect(help.exists()).toBe(true);
  });
});
