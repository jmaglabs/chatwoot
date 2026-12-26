import {
  buildInboxQuery,
  matchesInboxView,
  reasonBadgeOf,
  dayGroupOf,
  groupByDay,
  isInboxTab,
  listKeyAction,
} from '../inboxFilters';

// Fictional data only.
const notification = (overrides = {}) => ({
  id: 1,
  notificationType: 'assigned_conversation_new_message',
  readAt: null,
  aiHandoff: false,
  primaryActor: {
    id: 10,
    inboxId: 3,
    channel: 'Channel::Whatsapp',
    meta: { assignee: { id: 7 } },
  },
  ...overrides,
});

const email = (overrides = {}) =>
  notification({
    primaryActor: {
      id: 11,
      inboxId: 4,
      channel: 'Channel::Email',
      meta: { assignee: { id: 8 } },
    },
    ...overrides,
  });

describe('buildInboxQuery', () => {
  it('lists read notifications too, except in the unread tab', () => {
    expect(buildInboxQuery({ tab: 'all' }).type).toBe('read');
    expect(buildInboxQuery({ tab: 'unread' }).type).toBe('');
  });

  it('maps the tabs to the server filters', () => {
    expect(buildInboxQuery({ tab: 'emails' })).toMatchObject({
      channel: 'email',
      assignedToMe: false,
    });
    expect(buildInboxQuery({ tab: 'conversations' }).channel).toBe(
      'conversation'
    );
    expect(buildInboxQuery({ tab: 'assigned' }).assignedToMe).toBe(true);
    expect(
      buildInboxQuery({ tab: 'mentions', reasons: ['sla'] }).reasons
    ).toEqual(['mention']);
  });

  it('passes the inbox and reasons of the filter menu', () => {
    expect(
      buildInboxQuery({ tab: 'all', inboxId: 4, reasons: ['ai_handoff'] })
    ).toMatchObject({
      inboxId: 4,
      reasons: ['ai_handoff'],
      channel: undefined,
    });
    expect(buildInboxQuery({ tab: 'all' }).inboxId).toBeUndefined();
  });
});

describe('matchesInboxView', () => {
  it('splits conversations and emails', () => {
    expect(matchesInboxView(notification(), { tab: 'conversations' })).toBe(
      true
    );
    expect(matchesInboxView(email(), { tab: 'conversations' })).toBe(false);
    expect(matchesInboxView(email(), { tab: 'emails' })).toBe(true);
    expect(matchesInboxView(notification(), { tab: 'emails' })).toBe(false);
  });

  it('keeps unavailable notifications, the server already filtered them', () => {
    const unavailable = notification({ primaryActor: undefined });
    expect(matchesInboxView(unavailable, { tab: 'emails' })).toBe(true);
    expect(matchesInboxView(unavailable, { tab: 'assigned' }, 7)).toBe(true);
  });

  it('filters mentions and conversations assigned to the user', () => {
    const mention = notification({ notificationType: 'conversation_mention' });
    expect(matchesInboxView(mention, { tab: 'mentions' })).toBe(true);
    expect(matchesInboxView(notification(), { tab: 'mentions' })).toBe(false);
    expect(matchesInboxView(notification(), { tab: 'assigned' }, 7)).toBe(true);
    expect(matchesInboxView(email(), { tab: 'assigned' }, 7)).toBe(false);
  });

  it('keeps conversations the user answers in Também atendem on the assigned tab', () => {
    const coAnswered = email({
      primaryActor: {
        id: 11,
        inboxId: 4,
        channel: 'Channel::Email',
        meta: { assignee: { id: 8 }, coAssignees: [{ id: 9 }, { id: 7 }] },
      },
    });
    expect(matchesInboxView(coAnswered, { tab: 'assigned' }, 7)).toBe(true);
    expect(matchesInboxView(coAnswered, { tab: 'assigned' }, 5)).toBe(false);
  });

  it('keeps every mention on the Menções tab, even with reasons saved', () => {
    const mention = notification({ notificationType: 'conversation_mention' });
    expect(
      matchesInboxView(mention, { tab: 'mentions', reasons: ['sla'] })
    ).toBe(true);
  });

  it('filters by inbox and by reasons', () => {
    expect(matchesInboxView(notification(), { inboxId: 3 })).toBe(true);
    expect(matchesInboxView(email(), { inboxId: 3 })).toBe(false);
    expect(matchesInboxView(notification(), { reasons: ['new_message'] })).toBe(
      true
    );
    expect(matchesInboxView(notification(), { reasons: ['sla'] })).toBe(false);
    expect(
      matchesInboxView(notification({ aiHandoff: true }), {
        reasons: ['ai_handoff'],
      })
    ).toBe(true);
    expect(matchesInboxView(notification(), { reasons: ['ai_handoff'] })).toBe(
      false
    );
  });

  it('keeps only open conversations waiting for a reply', () => {
    const waiting = status =>
      notification({
        primaryActor: { id: 12, inboxId: 3, status, waitingSince: 1700000000 },
      });
    expect(matchesInboxView(waiting('open'), { reasons: ['waiting'] })).toBe(
      true
    );
    expect(
      matchesInboxView(waiting('resolved'), { reasons: ['waiting'] })
    ).toBe(false);
    expect(matchesInboxView(notification(), { reasons: ['waiting'] })).toBe(
      false
    );
  });

  it('keeps the pending ones waiting too when the team has to look at them', () => {
    const pending = waitingSince =>
      notification({
        primaryActor: { id: 12, inboxId: 3, status: 'pending', waitingSince },
      });
    const view = { reasons: ['waiting'] };
    const teamStatuses = ['open', 'pending'];
    expect(matchesInboxView(pending(1700000000), view)).toBe(false);
    expect(matchesInboxView(pending(1700000000), view, 7, teamStatuses)).toBe(
      true
    );
    expect(matchesInboxView(pending(0), view, 7, teamStatuses)).toBe(false);
  });

  it('keeps the conversations with a follow-up due today', () => {
    expect(
      matchesInboxView(notification({ followupToday: true }), {
        reasons: ['followup_today'],
      })
    ).toBe(true);
    expect(
      matchesInboxView(notification(), { reasons: ['followup_today'] })
    ).toBe(false);
  });
});

describe('reasonBadgeOf', () => {
  it('shows no badge for new messages or automatic assignments', () => {
    expect(reasonBadgeOf(notification())).toBeNull();
    expect(
      reasonBadgeOf(
        notification({
          notificationType: 'conversation_assignment',
          secondaryActorType: null,
        })
      )
    ).toBeNull();
  });

  it('names the person who assigned the conversation', () => {
    expect(
      reasonBadgeOf(
        notification({
          notificationType: 'conversation_assignment',
          secondaryActorType: 'User',
          secondaryActor: { name: 'Ana Exemplo' },
        })
      )
    ).toMatchObject({ key: 'assigned_by', name: 'Ana Exemplo' });
  });

  it('flags mentions, SLA and the AI handoff', () => {
    expect(
      reasonBadgeOf(notification({ notificationType: 'conversation_mention' }))
        .key
    ).toBe('mention');
    expect(
      reasonBadgeOf(
        notification({ notificationType: 'sla_missed_first_response' })
      ).key
    ).toBe('sla');
    expect(reasonBadgeOf(notification({ aiHandoff: true }))).toMatchObject({
      key: 'ai_handoff',
      color: 'text-n-amber-11',
    });
  });

  it('flags a new case and a case that waits for the team', () => {
    expect(
      reasonBadgeOf(notification({ notificationType: 'support_case_opened' }))
    ).toMatchObject({ key: 'case', icon: 'i-lucide-life-buoy' });
    expect(
      reasonBadgeOf(notification({ notificationType: 'support_case_stale' }))
    ).toMatchObject({ key: 'case_stale', icon: 'i-lucide-hourglass' });
  });
});

describe('day groups', () => {
  const now = new Date(2026, 11, 17, 15, 0, 0);
  const at = (day, hour = 10) =>
    Math.floor(new Date(2026, 11, day, hour).getTime() / 1000);

  it('names the day of the last activity', () => {
    expect(dayGroupOf(at(17, 0), now)).toBe('today');
    expect(dayGroupOf(at(16, 23), now)).toBe('yesterday');
    expect(dayGroupOf(at(11), now)).toBe('this_week');
    expect(dayGroupOf(at(10), now)).toBe('older');
    expect(dayGroupOf(null, now)).toBe('older');
  });

  it('groups the list in order', () => {
    const list = [
      { id: 1, lastActivityAt: at(17) },
      { id: 2, lastActivityAt: at(17, 8) },
      { id: 3, lastActivityAt: at(16) },
      { id: 4, lastActivityAt: at(1) },
    ];
    expect(
      groupByDay(list, now).map(({ key, items }) => [key, items.map(i => i.id)])
    ).toEqual([
      ['today', [1, 2]],
      ['yesterday', [3]],
      ['older', [4]],
    ]);
  });
});

describe('isInboxTab', () => {
  it('accepts only known tabs', () => {
    expect(isInboxTab('emails')).toBe(true);
    expect(isInboxTab('read')).toBe(false);
  });

  describe('listKeyAction', () => {
    const list = { nodeName: 'DIV' };
    const keyOn = (key, target = list, extra = {}) => ({
      key,
      target,
      currentTarget: list,
      ...extra,
    });

    it('maps the list shortcuts', () => {
      expect(listKeyAction(keyOn('ArrowDown'))).toBe('next');
      expect(listKeyAction(keyOn('j'))).toBe('next');
      expect(listKeyAction(keyOn('ArrowUp'))).toBe('previous');
      expect(listKeyAction(keyOn('k'))).toBe('previous');
      expect(listKeyAction(keyOn('Enter'))).toBe('open');
      expect(listKeyAction(keyOn('u'))).toBe('toggle_read');
      expect(listKeyAction(keyOn('s'))).toBe('snooze');
      expect(listKeyAction(keyOn('Delete'))).toBe('delete');
      expect(listKeyAction(keyOn('x'))).toBe('toggle_select');
      expect(listKeyAction(keyOn('Escape'))).toBe('clear_selection');
      expect(listKeyAction(keyOn('q'))).toBeNull();
    });

    it('leaves keys on a button or menu inside a card to that control', () => {
      const button = { nodeName: 'BUTTON' };
      ['Enter', 'Delete', 'j', 'k', 'u', 'ArrowDown'].forEach(key => {
        expect(listKeyAction(keyOn(key, button))).toBeNull();
      });
    });

    it('ignores shortcuts with modifier keys', () => {
      expect(listKeyAction(keyOn('j', list, { ctrlKey: true }))).toBeNull();
      expect(listKeyAction(keyOn('u', list, { metaKey: true }))).toBeNull();
      expect(listKeyAction(keyOn('k', list, { altKey: true }))).toBeNull();
    });
  });
});
