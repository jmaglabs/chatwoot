import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ConversationItem from '../ConversationItem.vue';

vi.mock('vue-router', () => ({ useRouter: () => ({ push: vi.fn() }) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: { value: 1 } }),
}));

const setTouchPhone = isTouchPhone => {
  window.matchMedia = vi.fn().mockImplementation(query => ({
    matches: isTouchPhone,
    media: query,
    addEventListener: vi.fn(),
    removeEventListener: vi.fn(),
    addListener: vi.fn(),
    removeListener: vi.fn(),
  }));
};

const buildStore = permissions =>
  createStore({
    getters: {
      getCurrentUser: () => ({ accounts: [{ id: 1, permissions }] }),
      getSelectedChat: () => ({ id: 99 }),
      'inboxes/getInboxes': () => [{ id: 1 }],
      'inboxes/getInbox': () => () => ({ id: 1 }),
      getSelectedInbox: () => null,
      getCurrentAccountId: () => 1,
      'contacts/getContact': () => () => ({ name: 'Contato Teste' }),
    },
  });

const injected = () => ({
  selectConversation: vi.fn(),
  deSelectConversation: vi.fn(),
  assignAgent: vi.fn(),
  assignTeam: vi.fn(),
  assignLabels: vi.fn(),
  removeLabels: vi.fn(),
  updateConversationStatus: vi.fn(),
  toggleContextMenu: vi.fn(),
  markAsUnread: vi.fn(),
  markAsRead: vi.fn(),
  assignPriority: vi.fn(),
  isConversationSelected: () => false,
  deleteConversation: vi.fn(),
});

const mountItem = ({
  permissions = ['administrator'],
  source = {},
  props = {},
  global = {},
} = {}) => {
  const provide = injected();
  const wrapper = shallowMount(ConversationItem, {
    props: {
      source: {
        id: 7,
        status: 'open',
        unread_count: 0,
        inbox_id: 1,
        meta: { sender: { id: 3 } },
        ...source,
      },
      ...props,
    },
    global: { plugins: [buildStore(permissions)], provide, ...global },
  });
  return { wrapper, provide };
};

const swipeRow = wrapper =>
  wrapper.findComponent({ name: 'ConversationSwipeRow' });

describe('ConversationItem swipe actions', () => {
  it('keeps the computer list as it was', () => {
    setTouchPhone(false);
    const { wrapper } = mountItem();

    expect(swipeRow(wrapper).exists()).toBe(false);
    expect(wrapper.findComponent({ name: 'ConversationCard' }).exists()).toBe(
      true
    );
  });

  it('wraps the card on a touch phone and shows Delete only to who can delete', () => {
    setTouchPhone(true);
    expect(swipeRow(mountItem().wrapper).props('canDelete')).toBe(true);
    const canDelete = permissions =>
      swipeRow(mountItem({ permissions }).wrapper).props('canDelete');
    expect(canDelete(['agent'])).toBe(false);
    expect(canDelete(['custom_role', 'conversation_manage'])).toBe(false);
    expect(
      canDelete(['custom_role', 'conversation_manage', 'conversation_delete'])
    ).toBe(true);
  });

  it('does not swipe the expanded cards', () => {
    setTouchPhone(true);
    const { wrapper } = mountItem({ props: { showExpanded: true } });
    expect(swipeRow(wrapper).exists()).toBe(false);
  });

  it('runs the existing actions for the conversation', async () => {
    setTouchPhone(true);
    const { wrapper, provide } = mountItem({ source: { unread_count: 2 } });
    const row = swipeRow(wrapper);

    row.vm.$emit('toggleStatus');
    row.vm.$emit('toggleRead');
    row.vm.$emit('delete');
    expect(provide.updateConversationStatus).toHaveBeenCalledWith(
      7,
      'resolved'
    );
    expect(provide.markAsRead).toHaveBeenCalledWith(7);
    expect(provide.deleteConversation).toHaveBeenCalledWith(7);

    row.vm.$emit('more', { x: 10, y: 20 });
    await wrapper.vm.$nextTick();
    expect(provide.toggleContextMenu).toHaveBeenCalledWith(true);
    expect(
      wrapper.findComponent({ name: 'ContextMenu' }).props()
    ).toMatchObject({ x: 10, y: 20 });
  });

  it('reopens a resolved conversation and marks a read one as unread', () => {
    setTouchPhone(true);
    const { wrapper, provide } = mountItem({ source: { status: 'resolved' } });
    const row = swipeRow(wrapper);

    expect(row.props('isResolved')).toBe(true);
    row.vm.$emit('toggleStatus');
    row.vm.$emit('toggleRead');
    expect(provide.updateConversationStatus).toHaveBeenCalledWith(7, 'open');
    expect(provide.markAsUnread).toHaveBeenCalledWith(7);
  });
});

describe('ConversationItem status badge', () => {
  it.each([[true], [false]])(
    'passes on whether the list shows every status (touch screen: %s)',
    isTouchPhone => {
      setTouchPhone(isTouchPhone);
      const showStatus = props =>
        mountItem({ props, global: { renderStubDefaultSlot: true } })
          .wrapper.findComponent({ name: 'ConversationCard' })
          .props('showStatus');

      expect(showStatus({ showStatus: true })).toBe(true);
      expect(showStatus({})).toBe(false);
    }
  );
});
