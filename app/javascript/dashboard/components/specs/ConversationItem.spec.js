import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ConversationItem from '../ConversationItem.vue';

vi.mock('vue-router', () => ({ useRouter: () => ({ push: vi.fn() }) }));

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

const buildStore = role =>
  createStore({
    getters: {
      getSelectedChat: () => ({ id: 99 }),
      'inboxes/getInboxes': () => [{ id: 1 }],
      'inboxes/getInbox': () => () => ({ id: 1 }),
      getSelectedInbox: () => null,
      getCurrentAccountId: () => 1,
      getCurrentRole: () => role,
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
  role = 'administrator',
  source = {},
  props = {},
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
    global: { plugins: [buildStore(role)], provide },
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

  it('wraps the card on a touch phone and shows Delete only to admins', () => {
    setTouchPhone(true);
    expect(swipeRow(mountItem().wrapper).props('canDelete')).toBe(true);
    expect(
      swipeRow(mountItem({ role: 'agent' }).wrapper).props('canDelete')
    ).toBe(false);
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
