import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { createI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import {
  requestedWindow,
  useAttendanceWindows,
} from 'dashboard/composables/useAttendanceWindows';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import AssignableAgentsAPI from 'dashboard/api/assignableAgents';
import AttendanceNoticesAPI from 'dashboard/api/attendanceNotices';
import ConversationApi from 'dashboard/api/inbox/conversation';
import attendanceTexts from 'dashboard/i18n/locale/en/conversationAttendance.json';
import conversationTexts from 'dashboard/i18n/locale/en/conversation.json';
import AttendanceWindows from '../AttendanceWindows.vue';
import AttendanceNotices from '../AttendanceNotices.vue';
import DialogStub from './DialogStub';

const push = vi.hoisted(() => vi.fn());
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRouter: () => ({ push }),
}));
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: vi.fn(),
}));
vi.mock('dashboard/api/assignableAgents', () => ({
  default: { get: vi.fn() },
}));
vi.mock('dashboard/api/attendanceNotices', () => ({
  default: { get: vi.fn(), close: vi.fn(), accept: vi.fn(), refuse: vi.fn() },
}));
vi.mock('dashboard/api/inbox/conversation', () => ({
  default: {
    assignAgent: vi.fn(),
    assignTeam: vi.fn(),
    transferAttendance: vi.fn(),
    inviteToAttendance: vi.fn(),
    removeFromAttendance: vi.fn(),
    leaveAttendance: vi.fn(),
  },
}));

enableAutoUnmount(afterEach);

const ANA = { id: 3, name: 'Ana', confirmed: true };
const BIA = { id: 4, name: 'Bia', confirmed: true };
const ME = { id: 7, name: 'Me', confirmed: true };
const BOT = { id: 7, name: 'Luna', assignee_type: 'AgentBot' };

const chatOf = (assignee, meta = {}, extra = {}) => ({
  id: 42,
  inbox_id: 5,
  status: 'open',
  meta: { assignee, assignee_type: assignee ? 'User' : null, ...meta },
  ...extra,
});
const failure = data => ({ response: { data } });
const texts = attendanceTexts.CONVERSATION_ATTENDANCE;

const mountWindows = async ({ settings = {}, role = 'agent' } = {}) => {
  let windows;
  const dispatch = vi.fn();
  const store = createStore({
    getters: {
      getCurrentUser: () => ME,
      getCurrentRole: () => role,
      getCurrentAccountId: () => 1,
      getConversationById: () => id => ({ id }),
      'accounts/getAccount': () => () => ({ settings }),
      'teams/getTeams': () => [{ id: 9, name: 'Sales' }],
    },
    mutations: { CHANGE_CONVERSATION_STATUS: vi.fn() },
  });
  store.dispatch = dispatch;
  const wrapper = mount(
    {
      components: { AttendanceWindows },
      setup() {
        windows = useAttendanceWindows();
      },
      template: '<AttendanceWindows />',
    },
    {
      global: {
        plugins: [
          store,
          createI18n({
            legacy: false,
            locale: 'en',
            messages: { en: { ...conversationTexts, ...attendanceTexts } },
          }),
        ],
        stubs: { Dialog: DialogStub, Avatar: true },
      },
    }
  );
  await flushPromises();
  const at = testId => wrapper.find(`[data-testid="${testId}"]`);
  const confirm = async () => {
    await at('confirm').trigger('click');
    await flushPromises();
  };
  return { wrapper, windows, dispatch, at, confirm };
};

beforeEach(() => {
  vi.clearAllMocks();
  requestedWindow.value = null;
  AttendanceNoticesAPI.get.mockResolvedValue({ data: { payload: [] } });
  AttendanceNoticesAPI.close.mockResolvedValue({});
  AssignableAgentsAPI.get.mockResolvedValue({
    data: { payload: [ANA, BIA, ME, BOT] },
  });
});

describe('taking a conversation', () => {
  beforeEach(() => {
    ConversationApi.assignAgent.mockResolvedValue({ data: ME });
  });

  it('takes it only after the window says there is no way out', async () => {
    const { wrapper, windows, dispatch, confirm } = await mountWindows();
    await windows.askToTake(chatOf(null));
    await flushPromises();
    expect(wrapper.text()).toContain(texts.TAKE.STAYS);
    expect(ConversationApi.assignAgent).not.toHaveBeenCalled();

    await confirm();
    expect(ConversationApi.assignAgent).toHaveBeenCalledWith({
      conversationId: 42,
      agentId: 7,
      assigneeType: 'User',
    });
    expect(dispatch).toHaveBeenCalledWith(
      'setCurrentChatAssignee',
      expect.objectContaining({ conversationId: 42, assignee: ME })
    );
    expect(wrapper.find('[role="dialog"]').exists()).toBe(false);
  });

  it('takes it at once with the rule off', async () => {
    const { wrapper, windows } = await mountWindows({
      settings: { reply_only_assignee: false },
    });
    await windows.askToTake(chatOf(null));
    expect(ConversationApi.assignAgent).toHaveBeenCalled();
    expect(wrapper.find('[role="dialog"]').exists()).toBe(false);
  });

  it('keeps the window with the reason when the server refuses', async () => {
    ConversationApi.assignAgent.mockRejectedValue(
      failure({ error: 'Ana took it first' })
    );
    const { windows, at, confirm } = await mountWindows();
    await windows.askToTake(chatOf(null));
    await flushPromises();
    await confirm();
    expect(at('attendance-error').text()).toBe('Ana took it first');
  });

  it('only explains to who is outside or a guest', async () => {
    const { wrapper, windows } = await mountWindows();
    await windows.askToTake(chatOf(ANA));
    await flushPromises();
    expect(wrapper.text()).toContain('Ana');
    expect(requestedWindow.value.run).toBeUndefined();

    await windows.askToTake(chatOf(ANA, { co_assignees: [ME] }));
    expect(requestedWindow.value.run).toBeUndefined();
  });

  it('lets an administrator take over, saying the colleague stays', async () => {
    const { wrapper, windows, confirm } = await mountWindows({
      role: 'administrator',
    });
    await windows.askToTake(chatOf(ANA));
    await flushPromises();
    expect(wrapper.text()).toContain(
      texts.TAKE.COLLEAGUE_STAYS.replace('{name}', 'Ana')
    );
    await confirm();
    expect(ConversationApi.assignAgent).toHaveBeenCalled();
  });
});

describe('transferring', () => {
  it('says what I lose and passes it to a person', async () => {
    ConversationApi.transferAttendance.mockResolvedValue({ data: { id: 42 } });
    const { wrapper, windows, dispatch, at, confirm } = await mountWindows();
    windows.openTransfer(chatOf(ME));
    await flushPromises();

    expect(wrapper.text()).toContain(texts.TRANSFER.YOU_STOP);
    expect(wrapper.text()).toContain(texts.TRANSFER.YOU_LOSE_CSAT);
    expect(at('confirm').element.disabled).toBe(true);
    const options = at('attendance-transfer-target')
      .findAll('option')
      .map(option => option.element.value);
    // Not me, no bot, never nobody.
    expect(options).toEqual(['', 'agent:3', 'agent:4', 'team:9']);

    await at('attendance-transfer-target').setValue('agent:3');
    await at('attendance-transfer-note').setValue(' Falta o boleto ');
    await confirm();
    expect(ConversationApi.transferAttendance).toHaveBeenCalledWith({
      conversationId: 42,
      assigneeId: 3,
      teamId: null,
      note: 'Falta o boleto',
    });
    expect(dispatch).toHaveBeenCalledWith('updateConversation', { id: 42 });
  });

  it('says that a team keeps it in the queue', async () => {
    ConversationApi.transferAttendance.mockResolvedValue({ data: { id: 42 } });
    const { wrapper, windows, at, confirm } = await mountWindows();
    windows.openTransfer(chatOf(ME), { target: { teamId: 9 } });
    await flushPromises();
    expect(at('attendance-transfer-target').element.value).toBe('team:9');
    expect(wrapper.text()).toContain(texts.TRANSFER.TEAM_QUEUE);
    await confirm();
    expect(ConversationApi.transferAttendance).toHaveBeenCalledWith(
      expect.objectContaining({ assigneeId: null, teamId: 9 })
    );
  });

  it('lets an administrator leave it with a bot or with nobody', async () => {
    ConversationApi.assignAgent.mockResolvedValue({ data: BOT });
    const { windows, at, confirm } = await mountWindows({
      role: 'administrator',
    });
    windows.openTransfer(chatOf(ANA));
    await flushPromises();
    await at('attendance-transfer-target').setValue('bot:0');
    expect(at('attendance-transfer-note').exists()).toBe(false);
    await confirm();
    expect(ConversationApi.assignAgent).toHaveBeenCalledWith({
      conversationId: 42,
      agentId: 7,
      assigneeType: 'AgentBot',
    });

    windows.openTransfer(chatOf(ANA));
    await flushPromises();
    await at('attendance-transfer-target').setValue('nobody');
    await confirm();
    expect(ConversationApi.assignAgent).toHaveBeenLastCalledWith({
      conversationId: 42,
      agentId: null,
      assigneeType: null,
    });
  });
});

describe('choosing in a menu', () => {
  it('assigns at once only while nobody answers', async () => {
    const { windows } = await mountWindows();
    const assign = vi.fn();
    windows.passToAgent(chatOf(null), ANA, assign);
    expect(assign).toHaveBeenCalledTimes(1);

    windows.passToAgent(chatOf(ME), ANA, assign);
    expect(requestedWindow.value).toMatchObject({
      kind: 'transfer',
      target: { assigneeId: 3 },
    });
    // The responsible person never leaves it with nobody.
    windows.passToAgent(chatOf(ME), { id: 0 }, assign);
    expect(requestedWindow.value).toMatchObject({ kind: 'transfer' });
    windows.passToAgent(chatOf(ANA), BIA, assign);
    expect(requestedWindow.value).toMatchObject({ kind: 'confirm' });
    expect(requestedWindow.value.run).toBeUndefined();
    expect(assign).toHaveBeenCalledTimes(1);
  });

  it('confirms with an administrator before leaving it with nobody', async () => {
    const { windows } = await mountWindows({ role: 'administrator' });
    const assign = vi.fn();
    windows.passToAgent(chatOf(ANA), { id: 0 }, assign);
    expect(assign).not.toHaveBeenCalled();
    expect(requestedWindow.value).toMatchObject({ isAlert: true, run: assign });
  });

  it('turns a team without the responsible person into a transfer', async () => {
    ConversationApi.assignTeam.mockRejectedValue(
      failure({ reason: 'transfer_needed' })
    );
    const { windows } = await mountWindows();
    await windows.passToTeam(chatOf(ME), { id: 9 });
    expect(requestedWindow.value).toMatchObject({
      kind: 'transfer',
      target: { teamId: 9 },
    });

    ConversationApi.assignTeam.mockClear();
    await windows.passToTeam(chatOf(ANA), { id: 9 });
    expect(ConversationApi.assignTeam).not.toHaveBeenCalled();
    expect(requestedWindow.value.kind).toBe('confirm');
  });

  it('refuses to conclude a conversation of a colleague', async () => {
    const { windows } = await mountWindows();
    expect(windows.refusesStatus(chatOf(ME))).toBe(false);
    expect(windows.refusesStatus(chatOf(ANA, { co_assignees: [ME] }))).toBe(
      false
    );
    expect(requestedWindow.value).toBeNull();
    expect(windows.refusesStatus(chatOf(ANA))).toBe(true);
    expect(requestedWindow.value.kind).toBe('confirm');
  });
});

describe('answering together', () => {
  it('invites who is not in the conversation yet', async () => {
    ConversationApi.inviteToAttendance.mockResolvedValue({ data: { id: 42 } });
    AssignableAgentsAPI.get.mockResolvedValue({
      data: { payload: [ANA, BIA, ME, { id: 8, name: 'Not yet' }] },
    });
    const { wrapper, windows, at, confirm } = await mountWindows();
    windows.openInvite(chatOf(ME, { invited_people: [ANA] }));
    await flushPromises();
    const people = wrapper.findAll('[data-testid="attendance-invite-person"]');
    expect(people.map(person => person.text())).toEqual(['Bia']);
    expect(wrapper.text()).toContain(texts.INVITE.MUST_ACCEPT);
    expect(at('confirm').element.disabled).toBe(true);

    await people[0].get('input').setValue(true);
    await confirm();
    expect(ConversationApi.inviteToAttendance).toHaveBeenCalledWith({
      conversationId: 42,
      userIds: [4],
      note: '',
    });
  });

  it('confirms before leaving and before taking a guest out', async () => {
    ConversationApi.leaveAttendance.mockResolvedValue({ data: { id: 42 } });
    ConversationApi.removeFromAttendance.mockResolvedValue({
      data: { id: 42 },
    });
    const { windows, confirm } = await mountWindows();
    windows.askToLeave(chatOf(ANA, { co_assignees: [ME] }));
    await flushPromises();
    expect(ConversationApi.leaveAttendance).not.toHaveBeenCalled();
    await confirm();
    expect(ConversationApi.leaveAttendance).toHaveBeenCalledWith({
      conversationId: 42,
    });

    windows.askToRemove(chatOf(ME, { co_assignees: [ANA] }), ANA);
    await flushPromises();
    await confirm();
    expect(ConversationApi.removeFromAttendance).toHaveBeenCalledWith({
      conversationId: 42,
      userId: 3,
    });
  });
});

describe('notices', () => {
  const notice = (id, kind, extra = {}) => ({
    id,
    kind,
    created_at: 1798600000,
    note: null,
    actor: { name: 'Ana' },
    conversation: {
      id: 42,
      contact_name: 'Client',
      inbox_name: 'Store',
      assignee_name: 'Ana',
      can_open: true,
    },
    ...extra,
  });
  const answersWith = payload =>
    AttendanceNoticesAPI.get.mockResolvedValue({ data: { payload } });

  it('opens an invitation by itself and enters after accepting', async () => {
    AttendanceNoticesAPI.accept.mockResolvedValue({});
    answersWith([notice(1, 'invite', { note: 'Me ajuda?' })]);
    const { wrapper, at } = await mountWindows();
    expect(wrapper.text()).toContain('Me ajuda?');
    await at('attendance-invite-accept').trigger('click');
    await flushPromises();
    expect(AttendanceNoticesAPI.accept).toHaveBeenCalledWith(1);
    expect(push).toHaveBeenCalledWith(
      expect.stringContaining('/conversations/42')
    );
    expect(wrapper.find('[role="dialog"]').exists()).toBe(false);
  });

  it('refuses without entering, and says when it is not valid any more', async () => {
    AttendanceNoticesAPI.refuse.mockResolvedValueOnce({});
    answersWith([notice(1, 'invite')]);
    const { at } = await mountWindows();
    await at('attendance-invite-refuse').trigger('click');
    await flushPromises();
    expect(AttendanceNoticesAPI.refuse).toHaveBeenCalledWith(1);
    expect(push).not.toHaveBeenCalled();

    AttendanceNoticesAPI.accept.mockRejectedValue(
      failure({ error: 'Not valid any more' })
    );
    answersWith([notice(2, 'invite')]);
    emitter.emit(BUS_EVENTS.ATTENDANCE_NOTICE_CHANGED);
    await flushPromises();
    await at('attendance-invite-accept').trigger('click');
    await flushPromises();
    expect(at('attendance-error').text()).toBe('Not valid any more');
  });

  it('leaves an invitation for later until it is asked for again', async () => {
    answersWith([notice(1, 'invite')]);
    const { wrapper, windows, at } = await mountWindows();
    await at('attendance-invite-later').trigger('click');
    await flushPromises();
    expect(wrapper.find('[role="dialog"]').exists()).toBe(false);

    windows.openNotices();
    await flushPromises();
    expect(at('attendance-invite-accept').exists()).toBe(true);
  });

  it('takes a window closed by the browser as "later"', async () => {
    answersWith([notice(1, 'invite')]);
    const { wrapper, windows, at } = await mountWindows();
    wrapper
      .findComponent(AttendanceNotices)
      .findComponent(DialogStub)
      .vm.$emit('close');
    await flushPromises();
    expect(wrapper.find('[role="dialog"]').exists()).toBe(false);
    expect(AttendanceNoticesAPI.refuse).not.toHaveBeenCalled();

    windows.openNotices();
    await flushPromises();
    expect(at('attendance-invite-accept').exists()).toBe(true);
  });

  it('shows what changed and closes it once read', async () => {
    answersWith([
      notice(1, 'transferred'),
      notice(2, 'invite_refused'),
      notice(3, 'moved', {
        conversation: { id: 50, contact_name: 'Other', can_open: false },
      }),
    ]);
    const { wrapper, at } = await mountWindows();
    expect(wrapper.findAll('[data-testid="attendance-news"]')).toHaveLength(3);
    expect(
      wrapper.findAll('[data-testid="attendance-news-open"]')
    ).toHaveLength(2);
    await at('attendance-news-close').trigger('click');
    await flushPromises();
    expect(AttendanceNoticesAPI.close).toHaveBeenCalledWith([1, 2, 3]);
    expect(useAlert).not.toHaveBeenCalled();
    expect(wrapper.find('[role="dialog"]').exists()).toBe(false);
  });
});
