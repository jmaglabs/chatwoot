import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ReplyAssignmentLock from '../ReplyAssignmentLock.vue';
import ConversationApi from 'dashboard/api/inbox/conversation';
import { useAlert } from 'dashboard/composables';

vi.mock('dashboard/api/inbox/conversation', () => ({
  default: { assignAgent: vi.fn() },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
  }),
}));

const NOW = Date.now();

const mountLock = ({ chat, settings = {}, role = 'agent' }) => {
  const setCurrentChatAssignee = vi.fn();
  const changeStatus = vi.fn();
  const store = createStore({
    state: { chat },
    getters: {
      getSelectedChat: s => s.chat,
      getCurrentUser: () => ({ id: 7, name: 'Eu', role }),
      getCurrentRole: () => role,
      getCurrentAccountId: () => 1,
      'accounts/getAccount': () => () => ({ id: 1, settings }),
    },
    actions: { setCurrentChatAssignee },
    mutations: {
      CHANGE_CONVERSATION_STATUS: (_, payload) => changeStatus(payload),
    },
  });
  const wrapper = mount(ReplyAssignmentLock, {
    global: { plugins: [store], stubs: { NextButton: false } },
  });
  return { wrapper, setCurrentChatAssignee, changeStatus };
};

const chatOf = (assignee, extra = {}) => ({
  id: 11,
  status: 'open',
  meta: { assignee, assignee_type: assignee ? 'User' : null },
  ...extra,
});
const lockBox = wrapper =>
  wrapper.find('[data-testid="reply-assignment-lock"]');
const takeButton = wrapper =>
  wrapper.find('[data-testid="reply-assignment-take"]');

describe('ReplyAssignmentLock', () => {
  beforeEach(() => {
    ConversationApi.assignAgent.mockReset();
    useAlert.mockReset();
  });

  it('asks to take a conversation nobody has and takes it', async () => {
    ConversationApi.assignAgent.mockResolvedValue({ data: { id: 7 } });
    const { wrapper, setCurrentChatAssignee } = mountLock({
      chat: chatOf(null),
    });

    expect(lockBox(wrapper).text()).toContain(
      'CONVERSATION.REPLY_RULE.UNASSIGNED'
    );
    await takeButton(wrapper).trigger('click');
    await flushPromises();

    expect(ConversationApi.assignAgent).toHaveBeenCalledWith({
      conversationId: 11,
      agentId: 7,
      assigneeType: 'User',
    });
    expect(setCurrentChatAssignee).toHaveBeenCalled();
    expect(useAlert).toHaveBeenCalledWith('CONVERSATION.REPLY_RULE.TAKEN');
  });

  it('says the AI is off in a WhatsApp group nobody has', () => {
    const { wrapper } = mountLock({
      chat: chatOf(null, { group_chat: true }),
    });

    expect(lockBox(wrapper).text()).toContain(
      'CONVERSATION.REPLY_RULE.UNASSIGNED_GROUP'
    );
    expect(takeButton(wrapper).exists()).toBe(true);
  });

  it("says who has a colleague's conversation, without a button before the idle time", () => {
    const { wrapper } = mountLock({
      chat: chatOf({ id: 3, name: 'Ana' }, { waiting_since: NOW / 1000 - 60 }),
      settings: { assignee_idle_minutes: 30 },
    });

    expect(lockBox(wrapper).text()).toContain(
      'CONVERSATION.REPLY_RULE.ASSIGNED_WITH_IDLE'
    );
    expect(lockBox(wrapper).text()).toContain('Ana');
    expect(takeButton(wrapper).exists()).toBe(false);
  });

  it('offers to take it once the customer waited the idle time', () => {
    const { wrapper } = mountLock({
      chat: chatOf(
        { id: 3, name: 'Ana' },
        { waiting_since: NOW / 1000 - 31 * 60 }
      ),
      settings: { assignee_idle_minutes: 30 },
    });

    expect(lockBox(wrapper).text()).toContain('CONVERSATION.REPLY_RULE.IDLE');
    expect(takeButton(wrapper).text()).toContain(
      'CONVERSATION.REPLY_RULE.TAKE_OVER'
    );
  });

  it('lets an administrator take it at any time', () => {
    const { wrapper } = mountLock({
      chat: chatOf({ id: 3, name: 'Ana' }),
      role: 'administrator',
    });

    expect(lockBox(wrapper).text()).toContain('CONVERSATION.REPLY_RULE.ADMIN');
    expect(takeButton(wrapper).exists()).toBe(true);
  });

  it('shows the reason the server gave when taking fails', async () => {
    ConversationApi.assignAgent.mockRejectedValue({
      response: { data: { error: 'Ana já assumiu' } },
    });
    const { wrapper, setCurrentChatAssignee } = mountLock({
      chat: chatOf(null),
    });

    await takeButton(wrapper).trigger('click');
    await flushPromises();

    expect(setCurrentChatAssignee).not.toHaveBeenCalled();
    expect(useAlert).toHaveBeenCalledWith('Ana já assumiu');
  });

  it('stays hidden for the assignee, with the rule off and for a pending AI handoff', () => {
    expect(
      lockBox(
        mountLock({ chat: chatOf({ id: 7, name: 'Eu' }) }).wrapper
      ).exists()
    ).toBe(false);
    expect(
      lockBox(
        mountLock({
          chat: chatOf(null),
          settings: { reply_only_assignee: false },
        }).wrapper
      ).exists()
    ).toBe(false);
    expect(
      lockBox(
        mountLock({
          chat: {
            id: 11,
            status: 'pending',
            meta: { assignee: { id: 2 }, assignee_type: 'AgentBot' },
          },
        }).wrapper
      ).exists()
    ).toBe(false);
  });

  it('opens a pending conversation when a person takes it, also its assignee', async () => {
    ConversationApi.assignAgent.mockResolvedValue({ data: { id: 7 } });
    const { wrapper, changeStatus } = mountLock({
      chat: chatOf({ id: 7, name: 'Eu' }, { status: 'pending' }),
      settings: { new_conversations_pending: true },
    });

    expect(lockBox(wrapper).text()).toContain(
      'CONVERSATION.REPLY_RULE.PENDING'
    );
    await takeButton(wrapper).trigger('click');
    await flushPromises();

    expect(ConversationApi.assignAgent).toHaveBeenCalledWith({
      conversationId: 11,
      agentId: 7,
      assigneeType: 'User',
    });
    expect(changeStatus).toHaveBeenCalledWith({
      conversationId: 11,
      status: 'open',
      snoozedUntil: null,
    });
  });

  it('keeps the status when taking an open conversation', async () => {
    ConversationApi.assignAgent.mockResolvedValue({ data: { id: 7 } });
    const { wrapper, changeStatus } = mountLock({
      chat: chatOf(null),
      settings: { new_conversations_pending: true },
    });

    await takeButton(wrapper).trigger('click');
    await flushPromises();

    expect(changeStatus).not.toHaveBeenCalled();
  });
});
