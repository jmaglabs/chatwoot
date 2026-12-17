import {
  buildInboxQuery,
  matchesInboxView,
  reasonBadgeOf,
  dayGroupOf,
  groupByDay,
  isInboxTab,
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
});
