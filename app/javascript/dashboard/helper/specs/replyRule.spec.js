import {
  coAssigneesOf,
  idleMinutesOf,
  isAnsweredBy,
  isReplyRuleOn,
  replyLockOf,
  canChangeStatusOf,
  canManageAttendance,
} from '../replyRule';

const NOW = Date.UTC(2026, 11, 22, 12, 0, 0);
const chatOf = (assignee, extra = {}) => ({
  id: 1,
  meta: { assignee, assignee_type: assignee ? 'User' : null },
  ...extra,
});

describe('replyRule', () => {
  it('is on unless the administrator turns it off', () => {
    expect(isReplyRuleOn(undefined)).toBe(true);
    expect(isReplyRuleOn({})).toBe(true);
    expect(isReplyRuleOn({ reply_only_assignee: true })).toBe(true);
    expect(isReplyRuleOn({ reply_only_assignee: false })).toBe(false);
  });

  it('keeps the idle time to the offered choices', () => {
    expect(idleMinutesOf({ assignee_idle_minutes: 30 })).toBe(30);
    expect(idleMinutesOf({ assignee_idle_minutes: 45 })).toBeNull();
    expect(idleMinutesOf({ assignee_idle_minutes: null })).toBeNull();
    expect(idleMinutesOf(undefined)).toBeNull();
  });

  it('lets the assignee answer, and everyone when the rule is off', () => {
    const chat = chatOf({ id: 7, name: 'Eu' });
    expect(replyLockOf({ settings: {}, chat, userId: 7 })).toBeNull();
    expect(
      replyLockOf({
        settings: { reply_only_assignee: false },
        chat: chatOf(null),
        userId: 7,
      })
    ).toBeNull();
  });

  it('asks to take a conversation nobody has, also when the AI answers it', () => {
    const lock = replyLockOf({ settings: {}, chat: chatOf(null), userId: 7 });
    expect(lock).toMatchObject({ reason: 'unassigned', canTake: true });

    const aiChat = {
      id: 1,
      meta: { assignee: { id: 3, name: 'Luna' }, assignee_type: 'AgentBot' },
    };
    expect(
      replyLockOf({ settings: {}, chat: aiChat, userId: 7 })
    ).toMatchObject({ reason: 'unassigned' });
  });

  it("offers a colleague's conversation only to administrators and after the idle time", () => {
    const settings = { assignee_idle_minutes: 30 };
    const waitingSince = (minutes, now = NOW) => now / 1000 - minutes * 60;
    const lockAfter = (minutes, isAdmin = false) =>
      replyLockOf({
        settings,
        chat: chatOf(
          { id: 3, name: 'Ana' },
          { waiting_since: waitingSince(minutes) }
        ),
        userId: 7,
        isAdmin,
        now: NOW,
      });

    expect(lockAfter(10)).toMatchObject({
      reason: 'assigned_to_other',
      assigneeName: 'Ana',
      isIdle: false,
      canTake: false,
      idleMinutes: 30,
    });
    expect(lockAfter(10, true)).toMatchObject({ canTake: true, isIdle: false });
    expect(lockAfter(30)).toMatchObject({ canTake: true, isIdle: true });
  });

  it('never counts as idle without a waiting customer or idle time', () => {
    const lock = replyLockOf({
      settings: {},
      chat: chatOf({ id: 3, name: 'Ana' }, { waiting_since: 1 }),
      userId: 7,
      now: NOW,
    });
    expect(lock).toMatchObject({ isIdle: false, canTake: false });

    const answered = replyLockOf({
      settings: { assignee_idle_minutes: 15 },
      chat: chatOf({ id: 3, name: 'Ana' }, { waiting_since: 0 }),
      userId: 7,
      now: NOW,
    });
    expect(answered).toMatchObject({ isIdle: false, canTake: false });
  });

  it('counts the people of "Também atendem" as answering the conversation', () => {
    const chat = chatOf(
      { id: 3, name: 'Ana' },
      {
        meta: {
          assignee: { id: 3, name: 'Ana' },
          assignee_type: 'User',
          co_assignees: [{ id: 7, name: 'Eu' }],
        },
      }
    );
    expect(coAssigneesOf(chat)).toEqual([{ id: 7, name: 'Eu' }]);
    expect(coAssigneesOf({ meta: {} })).toEqual([]);
    expect(isAnsweredBy(chat, 3)).toBe(true);
    expect(isAnsweredBy(chat, 7)).toBe(true);
    expect(isAnsweredBy(chat, 9)).toBe(false);
    expect(replyLockOf({ settings: {}, chat, userId: 7 })).toBeNull();
    expect(replyLockOf({ settings: {}, chat, userId: 9 })).toMatchObject({
      reason: 'assigned_to_other',
      assigneeName: 'Ana',
    });
  });

  it('does not count an AI assignee as the person answering', () => {
    const chat = {
      id: 1,
      meta: { assignee: { id: 7, name: 'Bot' }, assignee_type: 'AgentBot' },
    };
    expect(isAnsweredBy(chat, 7)).toBe(false);
    expect(isAnsweredBy(null, 7)).toBe(false);
  });

  it('asks to take a pending conversation, also its assignee and with the rule off', () => {
    const settings = {
      new_conversations_pending: true,
      reply_only_assignee: false,
    };
    const chat = chatOf({ id: 7, name: 'Eu' }, { status: 'pending' });
    expect(replyLockOf({ settings, chat, userId: 7 })).toMatchObject({
      reason: 'pending',
      canTake: true,
    });
    expect(
      replyLockOf({ settings, chat: { ...chat, status: 'open' }, userId: 7 })
    ).toBeNull();
  });

  describe('who passes it on and who changes its status', () => {
    const chat = chatOf(
      { id: 3, name: 'Ana' },
      {
        status: 'open',
        meta: {
          assignee: { id: 3, name: 'Ana' },
          assignee_type: 'User',
          co_assignees: [{ id: 7, name: 'Eu' }],
        },
      }
    );
    const manages = (userId, extra = {}) =>
      canManageAttendance({ settings: {}, chat, userId, ...extra });
    const changes = (userId, extra = {}) =>
      canChangeStatusOf({ settings: {}, chat, userId, ...extra });

    it('leaves passing it on to the responsible person and administrators', () => {
      expect(manages(3)).toBe(true);
      expect(manages(7)).toBe(false);
      expect(manages(9)).toBe(false);
      expect(manages(9, { isAdmin: true })).toBe(true);
    });

    it('lets a guest, but not an outsider, conclude it', () => {
      expect(changes(3)).toBe(true);
      expect(changes(7)).toBe(true);
      expect(changes(9)).toBe(false);
      expect(changes(9, { isAdmin: true })).toBe(true);
      expect(changes(9, { chat: { ...chat, status: 'resolved' } })).toBe(true);
    });

    it('lets an outsider only reopen a resolved one', () => {
      const resolved = { ...chat, status: 'resolved' };
      const to = status =>
        canChangeStatusOf({ settings: {}, chat: resolved, userId: 9 }, status);

      expect(to('open')).toBe(true);
      expect(to('snoozed')).toBe(false);
      expect(to('pending')).toBe(false);
      expect(to('muted')).toBe(false);
    });

    it('asks nothing with the rule off or while nobody has it', () => {
      const settings = { reply_only_assignee: false };
      expect(manages(9, { settings })).toBe(true);
      expect(changes(9, { settings })).toBe(true);
      expect(manages(9, { chat: chatOf(null) })).toBe(true);
    });
  });
});
