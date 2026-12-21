import { shallowMount } from '@vue/test-utils';
import ContactsDetailsLayout from '../ContactsDetailsLayout.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => true }),
}));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { contactId: 3 } }),
}));

const blacklist = vi.hoisted(() => ({ on: false }));
vi.mock('dashboard/composables/useContactBlacklist', () => ({
  useContactBlacklist: () => ({ isBlacklisted: blacklist.on }),
}));

const DropdownMenu = {
  name: 'DropdownMenu',
  props: ['menuItems'],
  emits: ['action'],
  template: '<ul><li v-for="item in menuItems">{{ item.label }}</li></ul>',
};

const mountLayout = (contact = { id: 3, name: 'Contato fictício' }) =>
  shallowMount(ContactsDetailsLayout, {
    props: { selectedContact: contact },
    global: {
      mocks: { $t: key => key },
      directives: { onClickOutside: {} },
      stubs: {
        Button: {
          props: ['label'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
        DropdownMenu,
        ComposeConversation: { template: '<div><slot name="trigger" /></div>' },
      },
    },
  });

const openMenu = async wrapper => {
  await wrapper.find('[data-testid="contact-more-actions"]').trigger('click');
  return wrapper.findComponent({ name: 'DropdownMenu' });
};

describe('ContactsDetailsLayout · blacklist', () => {
  afterEach(() => {
    blacklist.on = false;
  });

  it('does not open a new message and says why', () => {
    blacklist.on = true;
    const wrapper = mountLayout();

    expect(
      wrapper.findComponent({ name: 'ComposeConversation' }).exists()
    ).toBe(false);
    expect(
      wrapper.findComponent({ name: 'ContactBlacklistNotice' }).props('message')
    ).toBe('CONTACT_BLACKLIST.CONTACT_PAGE.LOCKED');
  });
});

describe('ContactsDetailsLayout · ⋯ menu', () => {
  it('keeps only "Send message" as a visible button', () => {
    const texts = mountLayout()
      .findAll('button')
      .map(button => button.text())
      .filter(Boolean);

    expect(texts).toEqual(['CONTACTS_LAYOUT.HEADER.SEND_MESSAGE']);
  });

  it('puts block and merge in the menu', async () => {
    const menu = await openMenu(mountLayout());

    expect(menu.props('menuItems').map(item => item.label)).toEqual([
      'CONTACTS_LAYOUT.HEADER.BLOCK_CONTACT',
      'CONTACTS_LAYOUT.HEADER.MERGE_CONTACT',
    ]);
  });

  it('offers unblock for a blocked contact', async () => {
    const menu = await openMenu(mountLayout({ id: 3, blocked: true }));

    expect(menu.props('menuItems')[0].label).toBe(
      'CONTACTS_LAYOUT.HEADER.UNBLOCK_CONTACT'
    );
  });

  it('asks to block and closes the menu', async () => {
    const wrapper = mountLayout({ id: 3, blocked: false });
    const menu = await openMenu(wrapper);
    await menu.vm.$emit('action', { action: 'toggleBlock' });

    expect(wrapper.emitted('toggleBlock')).toEqual([[false]]);
    expect(wrapper.findComponent({ name: 'DropdownMenu' }).exists()).toBe(
      false
    );
  });

  it('asks to merge', async () => {
    const wrapper = mountLayout();
    const menu = await openMenu(wrapper);
    await menu.vm.$emit('action', { action: 'merge' });

    expect(wrapper.emitted('merge')).toHaveLength(1);
    expect(wrapper.emitted('toggleBlock')).toBeUndefined();
  });
});
