import { mount } from '@vue/test-utils';
import EmailInboxFinish from '../EmailInboxFinish.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

const mountComponent = inbox =>
  mount(EmailInboxFinish, {
    props: { inbox, inboxId: 7 },
    global: {
      mocks: { $t: key => key },
      stubs: {
        'router-link': { template: '<a><slot /></a>' },
        'woot-code': true,
      },
    },
  });

describe('EmailInboxFinish', () => {
  it.each([false, true])(
    'points to IMAP and SMTP and never shows the forwarding address (forwarding_enabled %s)',
    forwardingEnabled => {
      const wrapper = mountComponent({
        forwarding_enabled: forwardingEnabled,
        forward_to_email: 'abc123@example.test',
      });

      expect(wrapper.text()).toContain(
        'INBOX_MGMT.ADD.EMAIL_CHANNEL.FINISH_MESSAGE_NO_FORWARDING'
      );
      expect(wrapper.text()).toContain(
        'INBOX_MGMT.ADD.EMAIL_CHANNEL.CONFIGURE_SMTP_IMAP_LINK'
      );
      expect(wrapper.text()).not.toContain('FORWARDING_ADDRESS_LABEL');
      expect(wrapper.text()).not.toContain('abc123@example.test');
      expect(wrapper.find('woot-code-stub').exists()).toBe(false);
    }
  );
});
