import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ReplyAssignmentLock from '../ReplyAssignmentLock.vue';
import ConversationApi from 'dashboard/api/inbox/conversation';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import { useAlert } from 'dashboard/composables';
import { requestedWindow } from 'dashboard/composables/useAttendanceWindows';

vi.mock('dashboard/api/inbox/conversation', () => ({
  default: { assignAgent: vi.fn() },
}));
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { getHandoffs: vi.fn() },
}));
const denied = vi.hoisted(() => new Set());
const flow = vi.hoisted(() => ({
  giveBack: vi.fn(),
  askToTake: vi.fn(),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
vi.mock('dashboard/routes/dashboard/crm/alerts/GiveBackFlow.vue', () => ({
  default: {
    name: 'GiveBackFlow',
    emits: ['done', 'failed', 'take', 'busy'],
    methods: flow,
    template: '<i />',
  },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
  }),
}));

const NOW = Date.now();

const mountLock = async ({ chat, settings = {}, role = 'agent' }) => {
  const fetchSummary = vi.fn();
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
    actions: { setCurrentChatAssignee, 'crmAlerts/fetchSummary': fetchSummary },
    mutations: {
      CHANGE_CONVERSATION_STATUS: (_, payload) => changeStatus(payload),
    },
  });
  const wrapper = mount(ReplyAssignmentLock, {
    global: { plugins: [store], stubs: { NextButton: false } },
  });
  await flushPromises();
  return { wrapper, setCurrentChatAssignee, changeStatus, fetchSummary };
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

// "Assumir" of the window that opened (ConfirmWindow).
const confirmTaking = async () => {
  expect(ConversationApi.assignAgent).not.toHaveBeenCalled();
  expect(requestedWindow.value.title).toContain(
    'CONVERSATION_ATTENDANCE.TAKE.TITLE'
  );
  await requestedWindow.value.run();
  await flushPromises();
};

describe('ReplyAssignmentLock', () => {
  beforeEach(() => {
    ConversationApi.assignAgent.mockReset();
    useAlert.mockReset();
    CrmAiAgentsAPI.getHandoffs.mockReset();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
    flow.giveBack.mockReset();
    flow.askToTake.mockReset();
    denied.clear();
    requestedWindow.value = null;
  });

  it('asks to take a conversation nobody has and takes it', async () => {
    ConversationApi.assignAgent.mockResolvedValue({ data: { id: 7 } });
    const { wrapper, setCurrentChatAssignee } = await mountLock({
      chat: chatOf(null),
    });

    expect(lockBox(wrapper).text()).toContain(
      'CONVERSATION.REPLY_RULE.UNASSIGNED'
    );
    await takeButton(wrapper).trigger('click');
    await confirmTaking();

    expect(ConversationApi.assignAgent).toHaveBeenCalledWith({
      conversationId: 11,
      agentId: 7,
      assigneeType: 'User',
    });
    expect(setCurrentChatAssignee).toHaveBeenCalled();
    expect(useAlert).toHaveBeenCalledWith('CONVERSATION.REPLY_RULE.TAKEN');
  });

  it('says the AI is off in a WhatsApp group nobody has', async () => {
    const { wrapper } = await mountLock({
      chat: chatOf(null, { group_chat: true }),
    });

    expect(lockBox(wrapper).text()).toContain(
      'CONVERSATION.REPLY_RULE.UNASSIGNED_GROUP'
    );
    expect(takeButton(wrapper).exists()).toBe(true);
  });

  it("says who has a colleague's conversation, without a button before the idle time", async () => {
    const { wrapper } = await mountLock({
      chat: chatOf({ id: 3, name: 'Ana' }, { waiting_since: NOW / 1000 - 60 }),
      settings: { assignee_idle_minutes: 30 },
    });

    expect(lockBox(wrapper).text()).toContain(
      'CONVERSATION.REPLY_RULE.ASSIGNED_WITH_IDLE'
    );
    expect(lockBox(wrapper).text()).toContain('Ana');
    expect(takeButton(wrapper).exists()).toBe(false);
  });

  it('offers to take it once the customer waited the idle time', async () => {
    const { wrapper } = await mountLock({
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

  it('lets an administrator take it at any time', async () => {
    const { wrapper } = await mountLock({
      chat: chatOf({ id: 3, name: 'Ana' }),
      role: 'administrator',
    });

    expect(lockBox(wrapper).text()).toContain('CONVERSATION.REPLY_RULE.ADMIN');
    expect(takeButton(wrapper).exists()).toBe(true);
  });

  it('explains nothing to an invited person but the invitation', async () => {
    const { wrapper } = await mountLock({
      chat: {
        ...chatOf({ id: 3, name: 'Ana' }),
        meta: {
          assignee: { id: 3, name: 'Ana' },
          assignee_type: 'User',
          invited_people: [{ id: 7, name: 'Eu' }],
        },
      },
    });

    expect(lockBox(wrapper).text()).toContain(
      'CONVERSATION_ATTENDANCE.LOCK.INVITED'
    );
    expect(takeButton(wrapper).exists()).toBe(false);
    await wrapper
      .get('[data-testid="reply-assignment-invite"]')
      .trigger('click');
    expect(requestedWindow.value).toEqual({ kind: 'notices' });
  });

  it('stays hidden for the assignee, with the rule off and for a pending AI handoff', async () => {
    expect(
      lockBox(
        (await mountLock({ chat: chatOf({ id: 7, name: 'Eu' }) })).wrapper
      ).exists()
    ).toBe(false);
    expect(
      lockBox(
        (
          await mountLock({
            chat: chatOf(null),
            settings: { reply_only_assignee: false },
          })
        ).wrapper
      ).exists()
    ).toBe(false);
    expect(
      lockBox(
        (
          await mountLock({
            chat: {
              id: 11,
              status: 'pending',
              meta: { assignee: { id: 2 }, assignee_type: 'AgentBot' },
            },
          })
        ).wrapper
      ).exists()
    ).toBe(false);
  });

  it('opens a pending conversation when a person takes it, also its assignee', async () => {
    ConversationApi.assignAgent.mockResolvedValue({ data: { id: 7 } });
    const { wrapper, changeStatus } = await mountLock({
      chat: chatOf({ id: 7, name: 'Eu' }, { status: 'pending' }),
      settings: { new_conversations_pending: true },
    });

    expect(lockBox(wrapper).text()).toContain(
      'CONVERSATION.REPLY_RULE.PENDING'
    );
    await takeButton(wrapper).trigger('click');
    await confirmTaking();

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
    const { wrapper, changeStatus } = await mountLock({
      chat: chatOf(null),
      settings: { new_conversations_pending: true },
    });

    await takeButton(wrapper).trigger('click');
    await confirmTaking();

    expect(changeStatus).not.toHaveBeenCalled();
  });

  describe('while the AI waits for the team', () => {
    const giveBackButton = wrapper =>
      wrapper.find('[data-testid="reply-assignment-give-back"]');
    const messageOf = wrapper =>
      wrapper.get('[data-testid="reply-assignment-message"]').text();
    const buttonIds = wrapper =>
      wrapper
        .get('[data-testid="reply-assignment-actions"]')
        .findAll('button')
        .map(button => button.attributes('data-testid'));
    const waits = (overrides = {}) =>
      CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
        data: {
          payload: [
            {
              id: 5,
              status: 'open',
              reason: 'requested_by_ai',
              conversation_id: 11,
              pending_question: 'Pergunta fictícia?',
              summary: 'Resumo fictício',
              ...overrides,
            },
          ],
        },
      });
    const target = {
      kind: 'handoff',
      id: 5,
      conversationId: 11,
      question: 'Pergunta fictícia?',
      summary: 'Resumo fictício',
    };
    const pending = {
      chat: chatOf(null, { status: 'pending' }),
      settings: { new_conversations_pending: true },
    };

    it('shows the doubt of the AI and gives it back first', async () => {
      waits();
      const { wrapper, fetchSummary } = await mountLock(pending);

      expect(CrmAiAgentsAPI.getHandoffs).toHaveBeenCalledWith({
        conversation_id: 11,
      });
      expect(lockBox(wrapper).text()).toContain('Pergunta fictícia?');
      expect(messageOf(wrapper)).toBe('CONVERSATION.REPLY_RULE.AI_GUIDE_HINT');
      expect(buttonIds(wrapper)).toEqual([
        'reply-assignment-give-back',
        'reply-assignment-take',
      ]);

      await giveBackButton(wrapper).trigger('click');
      expect(flow.giveBack).toHaveBeenCalledWith(target, {
        needsGuidance: true,
      });

      CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
      wrapper.findComponent({ name: 'GiveBackFlow' }).vm.$emit('done');
      await flushPromises();
      expect(fetchSummary).toHaveBeenCalled();
      expect(giveBackButton(wrapper).exists()).toBe(false);
      expect(messageOf(wrapper)).toBe('CONVERSATION.REPLY_RULE.PENDING');
    });

    it('takes it only after the person confirms', async () => {
      waits();
      ConversationApi.assignAgent.mockResolvedValue({ data: { id: 7 } });
      const { wrapper, changeStatus } = await mountLock(pending);

      await takeButton(wrapper).trigger('click');
      await flushPromises();
      expect(flow.askToTake).toHaveBeenCalledWith(target, {
        needsGuidance: true,
        untilResolved: true,
      });
      expect(ConversationApi.assignAgent).not.toHaveBeenCalled();

      wrapper.findComponent({ name: 'GiveBackFlow' }).vm.$emit('take');
      await flushPromises();
      expect(ConversationApi.assignAgent).toHaveBeenCalled();
      expect(changeStatus).toHaveBeenCalled();
      // Confirmed there already: no second window.
      expect(requestedWindow.value).toBeNull();
    });

    it('shows the reason the server gave when taking fails', async () => {
      waits();
      ConversationApi.assignAgent.mockRejectedValue({
        response: { data: { error: 'Ana já assumiu' } },
      });
      const { wrapper, setCurrentChatAssignee } = await mountLock(pending);

      wrapper.findComponent({ name: 'GiveBackFlow' }).vm.$emit('take');
      await flushPromises();

      expect(setCurrentChatAssignee).not.toHaveBeenCalled();
      expect(useAlert).toHaveBeenCalledWith('Ana já assumiu');
    });

    it('says why the AI stopped when it left no question', async () => {
      waits({
        pending_question: '',
        needs_guidance: false,
        reason: 'customer_asked',
      });
      const { wrapper } = await mountLock(pending);

      expect(
        wrapper.get('[data-testid="reply-assignment-silence"]').text()
      ).toContain('CRM_AI_AGENTS.REASONS.CUSTOMER_ASKED');
      expect(messageOf(wrapper)).toBe(
        'CONVERSATION.REPLY_RULE.AI_GIVE_BACK_HINT'
      );
      await giveBackButton(wrapper).trigger('click');
      expect(flow.giveBack).toHaveBeenCalledWith(
        expect.objectContaining({ id: 5 }),
        { needsGuidance: false }
      );
    });

    it('only offers Assumir to a role that cannot pass conversations on', async () => {
      denied.add('conversation_assign');
      waits();
      const { wrapper } = await mountLock(pending);

      expect(lockBox(wrapper).text()).toContain('Pergunta fictícia?');
      expect(messageOf(wrapper)).toBe('CONVERSATION.REPLY_RULE.PENDING');
      expect(buttonIds(wrapper)).toEqual(['reply-assignment-take']);
      await takeButton(wrapper).trigger('click');
      expect(flow.askToTake).not.toHaveBeenCalled();
      expect(requestedWindow.value.title).toContain(
        'CONVERSATION_ATTENDANCE.TAKE.TITLE'
      );
    });

    it('waits for the answer of the server before it shows a button', async () => {
      CrmAiAgentsAPI.getHandoffs.mockReturnValue(new Promise(() => {}));
      const { wrapper } = await mountLock({
        ...pending,
        chat: { ...pending.chat, id: 12 },
      });

      expect(lockBox(wrapper).exists()).toBe(false);
    });

    it('still lets a person take it when the alerts cannot be read', async () => {
      CrmAiAgentsAPI.getHandoffs.mockRejectedValue(new Error('forbidden'));
      const { wrapper } = await mountLock(pending);

      expect(buttonIds(wrapper)).toEqual(['reply-assignment-take']);
    });

    it('asks nothing for a group or for the conversation of a colleague', async () => {
      await mountLock({ chat: chatOf(null, { group_chat: true }) });
      await mountLock({ chat: chatOf({ id: 3, name: 'Ana' }) });

      expect(CrmAiAgentsAPI.getHandoffs).not.toHaveBeenCalled();
    });
  });
});
