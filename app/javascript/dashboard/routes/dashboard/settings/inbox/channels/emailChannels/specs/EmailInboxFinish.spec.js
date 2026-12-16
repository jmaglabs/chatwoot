import { mount } from '@vue/test-utils';
import EmailInboxFinish from '../EmailInboxFinish.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

describe('EmailInboxFinish', () => {
  it('points to IMAP and SMTP and never shows a forwarding address', () => {
    const wrapper = mount(EmailInboxFinish, {
      props: { inboxId: 7 },
      global: {
        mocks: { $t: key => key },
        stubs: {
          'router-link': { template: '<a><slot /></a>' },
          'woot-code': true,
        },
      },
    });

    expect(wrapper.text()).toContain(
      'INBOX_MGMT.ADD.EMAIL_CHANNEL.FINISH_MESSAGE_NO_FORWARDING'
    );
    expect(wrapper.text()).toContain(
      'INBOX_MGMT.ADD.EMAIL_CHANNEL.CONFIGURE_SMTP_IMAP_LINK'
    );
    expect(wrapper.text()).not.toContain('FORWARDING_ADDRESS_LABEL');
    expect(wrapper.find('woot-code-stub').exists()).toBe(false);
  });
});
