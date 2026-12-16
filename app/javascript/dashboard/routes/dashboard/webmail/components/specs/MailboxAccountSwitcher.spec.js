import { mount, RouterLinkStub } from '@vue/test-utils';
import MailboxAccountSwitcher from '../MailboxAccountSwitcher.vue';

const accounts = [
  {
    id: 4,
    name: 'Suporte',
    email: 'suporte@acme.com',
    unread_count: 3,
    needs_reconnect: false,
  },
  {
    id: 7,
    name: 'Vendas',
    email: 'vendas@acme.com',
    unread_count: 0,
    needs_reconnect: true,
  },
];

const mountSwitcher = (props = {}) =>
  mount(MailboxAccountSwitcher, {
    props: {
      accountId: 1,
      accounts,
      selectedInboxId: null,
      totalUnread: 3,
      canConnect: false,
      ...props,
    },
    global: { stubs: { RouterLink: RouterLinkStub } },
  });

const openMenu = async wrapper => {
  await wrapper.find('[data-test="account-switcher-trigger"]').trigger('click');
};

describe('MailboxAccountSwitcher', () => {
  it('shows "all accounts" with the total unread count by default', () => {
    const wrapper = mountSwitcher();
    const trigger = wrapper.find('[data-test="account-switcher-trigger"]');

    expect(trigger.text()).toContain('WEBMAIL.ACCOUNTS.ALL');
    expect(trigger.text()).toContain('3');
    expect(trigger.attributes('aria-expanded')).toBe('false');
    expect(wrapper.find('[data-test="account-switcher-menu"]').exists()).toBe(
      false
    );
  });

  it('shows the selected account name and email', () => {
    const wrapper = mountSwitcher({ selectedInboxId: 4 });
    const trigger = wrapper.find('[data-test="account-switcher-trigger"]');

    expect(trigger.text()).toContain('Suporte');
    expect(trigger.text()).toContain('suporte@acme.com');
  });

  it('lists every account with its unread count', async () => {
    const wrapper = mountSwitcher();
    await openMenu(wrapper);

    expect(wrapper.find('[data-test="account-switcher-menu"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-test="account-option-all"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-test="account-option-4"]').text()).toContain(
      '3'
    );
    expect(wrapper.find('[data-test="account-option-7"]').text()).toContain(
      'vendas@acme.com'
    );
  });

  it('emits the chosen account and closes the menu', async () => {
    const wrapper = mountSwitcher();
    await openMenu(wrapper);
    await wrapper.find('[data-test="account-option-7"]').trigger('click');

    expect(wrapper.emitted('select')).toEqual([[7]]);
    expect(wrapper.find('[data-test="account-switcher-menu"]').exists()).toBe(
      false
    );
  });

  it('emits null when going back to all accounts', async () => {
    const wrapper = mountSwitcher({ selectedInboxId: 4 });
    await openMenu(wrapper);
    await wrapper.find('[data-test="account-option-all"]').trigger('click');

    expect(wrapper.emitted('select')).toEqual([[null]]);
  });

  it('does not emit when the selected account is chosen again', async () => {
    const wrapper = mountSwitcher({ selectedInboxId: 4 });
    await openMenu(wrapper);
    await wrapper.find('[data-test="account-option-4"]').trigger('click');

    expect(wrapper.emitted('select')).toBeUndefined();
  });

  it('closes the menu with Escape', async () => {
    const wrapper = mountSwitcher();
    await openMenu(wrapper);
    await wrapper.trigger('keydown', { key: 'Escape' });

    expect(wrapper.find('[data-test="account-switcher-menu"]').exists()).toBe(
      false
    );
  });

  describe('for administrators', () => {
    it('links the reconnect chip to the inbox settings', async () => {
      const wrapper = mountSwitcher({ selectedInboxId: 7, canConnect: true });
      await openMenu(wrapper);

      const links = wrapper
        .findAllComponents(RouterLinkStub)
        .map(link => link.props('to'));
      expect(links).toContainEqual({
        name: 'settings_inbox_show',
        params: { accountId: 1, inboxId: 7 },
      });
      expect(wrapper.find('[data-test="reconnect-selected"]').text()).toBe(
        'WEBMAIL.ACCOUNTS.RECONNECT'
      );
      expect(wrapper.find('[data-test="reconnect-4"]').exists()).toBe(false);
    });

    it('offers to connect a new email account', async () => {
      const wrapper = mountSwitcher({ canConnect: true });
      await openMenu(wrapper);

      const connect = wrapper.find('[data-test="connect-account"]');
      expect(connect.text()).toContain('WEBMAIL.ACCOUNTS.CONNECT');
      const links = wrapper
        .findAllComponents(RouterLinkStub)
        .map(link => link.props('to'));
      expect(links).toContainEqual({
        name: 'settings_inboxes_page_channel',
        params: { accountId: 1, sub_page: 'email' },
      });
    });
  });

  describe('for agents', () => {
    it('shows the reconnect chip without a link', async () => {
      const wrapper = mountSwitcher({ selectedInboxId: 7 });
      await openMenu(wrapper);

      const chip = wrapper.find('[data-test="reconnect-selected"]');
      expect(chip.element.tagName).toBe('SPAN');
      expect(chip.attributes('title')).toBe(
        'WEBMAIL.ACCOUNTS.RECONNECT_AGENT_HINT'
      );
      expect(wrapper.find('[data-test="reconnect-7"]').exists()).toBe(true);
      expect(wrapper.findAllComponents(RouterLinkStub)).toHaveLength(0);
    });

    it('does not offer to connect a new email account', async () => {
      const wrapper = mountSwitcher();
      await openMenu(wrapper);

      expect(wrapper.find('[data-test="connect-account"]').exists()).toBe(
        false
      );
    });
  });
});
