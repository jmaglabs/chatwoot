import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import InboxWebmailLink from '../InboxWebmailLink.vue';

withFullI18n('pt_BR');

const TO = { name: 'webmail_dashboard', params: { accountId: 1 } };

const mountLink = (props = {}) =>
  mount(InboxWebmailLink, {
    props: { to: TO, ...props },
    global: {
      stubs: {
        RouterLink: {
          props: ['to'],
          template:
            '<a :data-to="JSON.stringify(to)" data-test="inbox-webmail-link"><slot /></a>',
        },
      },
    },
  });

describe('InboxWebmailLink', () => {
  it('links the E-mails tab to the full Webmail page', () => {
    const wrapper = mountLink();
    const link = wrapper.get('[data-test="inbox-webmail-link"]');

    expect(JSON.parse(link.attributes('data-to'))).toEqual(TO);
    expect(link.text()).toContain('Webmail');
    expect(link.text()).toContain('Abrir Webmail');
  });

  it('shows the unread count only when there is something unread', () => {
    expect(
      mountLink({ unreadCount: 3 })
        .get('[data-test="inbox-webmail-unread"]')
        .text()
    ).toBe('Não lidos: 3');
    expect(
      mountLink().find('[data-test="inbox-webmail-unread"]').exists()
    ).toBe(false);
  });
});
