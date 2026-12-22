import { mount, RouterLinkStub } from '@vue/test-utils';
import MailboxFolderNav from '../MailboxFolderNav.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

const labels = [
  { id: 1, title: 'vip', color: '#ff0000', description: 'Clientes VIP' },
  { id: 2, title: 'cobranca', color: '#00ff00', description: '' },
];

const mountNav = (props = {}) =>
  mount(MailboxFolderNav, {
    props: {
      accountId: 1,
      inboxId: null,
      folder: 'inbox',
      label: null,
      counts: { inbox_unread: 5, drafts: 2, spam: 1 },
      labels,
      ...props,
    },
    global: { stubs: { RouterLink: RouterLinkStub } },
  });

const linkTo = (wrapper, dataTest) =>
  wrapper
    .findAllComponents(RouterLinkStub)
    .find(link => link.attributes('data-test') === dataTest)
    .props('to');

describe('MailboxFolderNav', () => {
  it('hides the drafts from a role that only reads', () => {
    denied.add('conversation_reply');
    const wrapper = mountNav();

    expect(wrapper.find('[data-test="folder-drafts"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="folder-inbox"]').exists()).toBe(true);
  });

  it('lists the mailbox folders in order', () => {
    const wrapper = mountNav();
    const folders = wrapper
      .findAll('[data-test^="folder-"]:not([data-test^="folder-count"])')
      .map(link => link.attributes('data-test'));

    expect(folders).toEqual([
      'folder-inbox',
      'folder-starred',
      'folder-sent',
      'folder-archived',
      'folder-drafts',
      'folder-spam',
      'folder-trash',
    ]);
  });

  it('shows unread, draft and spam counts', () => {
    const wrapper = mountNav();

    expect(wrapper.find('[data-test="folder-count-inbox"]').text()).toBe('5');
    expect(wrapper.find('[data-test="folder-count-drafts"]').text()).toBe('2');
    expect(wrapper.find('[data-test="folder-count-spam"]').text()).toBe('1');
    expect(wrapper.find('[data-test="folder-count-sent"]').exists()).toBe(
      false
    );
  });

  it('hides counts that are zero', () => {
    const wrapper = mountNav({ counts: { inbox_unread: 0 } });

    expect(wrapper.find('[data-test="folder-count-inbox"]').exists()).toBe(
      false
    );
  });

  it('highlights the active folder with a background only', () => {
    const wrapper = mountNav({ folder: 'sent' });
    const active = wrapper.find('[data-test="folder-sent"]');

    expect(active.attributes('aria-current')).toBe('page');
    expect(active.classes()).toContain('bg-n-alpha-2');
    expect(active.classes().some(name => name.startsWith('border-'))).toBe(
      false
    );
    expect(
      wrapper.find('[data-test="folder-inbox"]').attributes('aria-current')
    ).toBeUndefined();
  });

  it('keeps the selected account in the folder links', () => {
    const wrapper = mountNav({ inboxId: 4 });

    expect(linkTo(wrapper, 'folder-inbox')).toEqual({
      name: 'webmail_dashboard',
      params: { accountId: 1 },
      query: { inbox_id: '4' },
    });
    expect(linkTo(wrapper, 'folder-spam')).toEqual({
      name: 'webmail_folder',
      params: { accountId: 1, folder: 'spam' },
      query: { inbox_id: '4' },
    });
  });

  it('lists labels with their color and links to the label filter', () => {
    const wrapper = mountNav({ inboxId: 4 });
    const vip = wrapper.find('[data-test="label-vip"]');

    expect(vip.text()).toBe('vip');
    expect(vip.attributes('title')).toBe('Clientes VIP');
    expect(vip.find('span').attributes('style')).toContain('background');
    expect(linkTo(wrapper, 'label-vip')).toEqual({
      name: 'webmail_label',
      params: { accountId: 1, label: 'vip' },
      query: { inbox_id: '4' },
    });
  });

  it('highlights the active label instead of a folder', () => {
    const wrapper = mountNav({ folder: null, label: 'vip' });

    expect(
      wrapper.find('[data-test="label-vip"]').attributes('aria-current')
    ).toBe('page');
    expect(
      wrapper.find('[data-test="folder-inbox"]').attributes('aria-current')
    ).toBeUndefined();
  });

  it('shows an empty message when there are no labels', () => {
    const wrapper = mountNav({ labels: [] });

    expect(wrapper.text()).toContain('WEBMAIL.LABELS.EMPTY');
  });

  it('emits navigate when a folder or label is clicked', async () => {
    const wrapper = mountNav();
    await wrapper.find('[data-test="folder-trash"]').trigger('click');
    await wrapper.find('[data-test="label-cobranca"]').trigger('click');

    expect(wrapper.emitted('navigate')).toHaveLength(2);
  });
});
