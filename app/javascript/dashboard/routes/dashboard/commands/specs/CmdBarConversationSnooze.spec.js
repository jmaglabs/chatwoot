import { shallowMount } from '@vue/test-utils';
import CmdBarConversationSnooze from '../CmdBarConversationSnooze.vue';

const dispatch = vi.fn();
const selectedChat = { value: { id: 1 } };
const contextMenuChatId = { value: null };
let snooze;

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useStoreGetters: () => ({
    getSelectedChat: selectedChat,
    getContextMenuChatId: contextMenuChatId,
    getConversationById: { value: id => ({ id }) },
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAttendanceWindows', () => ({
  useAttendanceWindows: () => ({ refusesStatus: () => false }),
}));
vi.mock('dashboard/composables/emitter', () => ({
  useEmitter: (event, handler) => {
    snooze = handler;
  },
}));

describe('CmdBarConversationSnooze', () => {
  const snoozedId = async () => {
    dispatch.mockClear();
    shallowMount(CmdBarConversationSnooze, {
      global: { stubs: { 'woot-modal': true } },
    });
    await snooze(1900000000);
    return dispatch.mock.calls.find(([name]) => name === 'toggleStatus')[1]
      .conversationId;
  };

  it('snoozes the right-clicked conversation, not the open one', async () => {
    contextMenuChatId.value = 2;
    expect(await snoozedId()).toBe(2);
  });

  it('forgets the right click when applying no custom date', async () => {
    contextMenuChatId.value = 2;
    dispatch.mockClear();
    const wrapper = shallowMount(CmdBarConversationSnooze, {
      global: {
        stubs: { 'woot-modal': { template: '<div><slot /></div>' } },
      },
    });
    wrapper
      .findComponent({ name: 'CustomSnoozeModal' })
      .vm.$emit('chooseTime', null);

    expect(dispatch.mock.calls).toEqual([['setContextMenuChatId', null]]);
  });

  it('snoozes the open conversation without a right click', async () => {
    contextMenuChatId.value = null;
    expect(await snoozedId()).toBe(1);
  });
});
