import {
  findPendingMessageIndex,
  sortComparator,
  applyPageFilters,
  filterByInbox,
  filterByStatus,
  filterByTeam,
  filterByLabel,
  filterByUnanswered,
  latestPublicMessage,
} from '../../conversations/helpers';

const conversationList = [
  {
    id: 1,
    inbox_id: 2,
    status: 'open',
    meta: {},
    labels: ['sales', 'dev'],
  },
  {
    id: 2,
    inbox_id: 2,
    status: 'open',
    meta: {},
    labels: ['dev'],
  },
  {
    id: 11,
    inbox_id: 3,
    status: 'resolved',
    meta: { team: { id: 5 } },
    labels: [],
  },
  {
    id: 22,
    inbox_id: 4,
    status: 'pending',
    meta: { team: { id: 5 } },
    labels: ['sales'],
  },
];

describe('#findPendingMessageIndex', () => {
  it('returns the correct index of pending message with id', () => {
    const chat = {
      messages: [{ id: 1, status: 'progress' }],
    };
    const message = { echo_id: 1 };
    expect(findPendingMessageIndex(chat, message)).toEqual(0);
  });

  it('returns -1 if pending message with id is not present', () => {
    const chat = {
      messages: [{ id: 1, status: 'progress' }],
    };
    const message = { echo_id: 2 };
    expect(findPendingMessageIndex(chat, message)).toEqual(-1);
  });
});

describe('#applyPageFilters', () => {
  describe('#filter-team', () => {
    it('returns true if conversation has team and team filter is active', () => {
      const filters = {
        status: 'resolved',
        teamId: 5,
      };
      expect(applyPageFilters(conversationList[2], filters)).toEqual(true);
    });
    it('returns true if conversation has no team and team filter is active', () => {
      const filters = {
        status: 'open',
        teamId: 5,
      };
      expect(applyPageFilters(conversationList[0], filters)).toEqual(false);
    });
  });

  describe('#filter-inbox', () => {
    it('returns true if conversation has inbox and inbox filter is active', () => {
      const filters = {
        status: 'pending',
        inboxId: 4,
      };
      expect(applyPageFilters(conversationList[3], filters)).toEqual(true);
    });
    it('returns true if conversation has no inbox and inbox filter is active', () => {
      const filters = {
        status: 'open',
        inboxId: 5,
      };
      expect(applyPageFilters(conversationList[0], filters)).toEqual(false);
    });
  });

  describe('#filter-labels', () => {
    it('returns true if conversation has labels and labels filter is active', () => {
      const filters = {
        status: 'open',
        labels: ['dev'],
      };
      expect(applyPageFilters(conversationList[0], filters)).toEqual(true);
    });
    it('returns true if conversation has no inbox and inbox filter is active', () => {
      const filters = {
        status: 'open',
        labels: ['dev'],
      };
      expect(applyPageFilters(conversationList[2], filters)).toEqual(false);
    });
  });

  describe('#filter-status', () => {
    it('returns true if conversation has status and status filter is active', () => {
      const filters = {
        status: 'open',
      };
      expect(applyPageFilters(conversationList[1], filters)).toEqual(true);
    });
    it('returns true if conversation has status and status filter is all', () => {
      const filters = {
        status: 'all',
      };
      expect(applyPageFilters(conversationList[1], filters)).toEqual(true);
    });
  });
});

describe('#filterByInbox', () => {
  it('returns true if conversation has inbox filter active', () => {
    const inboxId = '1';
    const chatInboxId = 1;
    expect(filterByInbox(true, inboxId, chatInboxId)).toEqual(true);
  });
  it('returns false if inbox filter is not active', () => {
    const inboxId = '1';
    const chatInboxId = 13;
    expect(filterByInbox(true, inboxId, chatInboxId)).toEqual(false);
  });
});

describe('#filterByTeam', () => {
  it('returns true if conversation has team and team filter is active', () => {
    const [teamId, chatTeamId] = ['1', 1];
    expect(filterByTeam(true, teamId, chatTeamId)).toEqual(true);
  });
  it('returns false if team filter is not active', () => {
    const [teamId, chatTeamId] = ['1', 12];
    expect(filterByTeam(true, teamId, chatTeamId)).toEqual(false);
  });
});

describe('#filterByLabel', () => {
  it('returns true if conversation has labels and labels filter is active', () => {
    const labels = ['dev', 'cs'];
    const chatLabels = ['dev', 'cs', 'sales'];
    expect(filterByLabel(true, labels, chatLabels)).toEqual(true);
  });
  it('returns false if conversation has not all labels', () => {
    const labels = ['dev', 'cs', 'sales'];
    const chatLabels = ['cs', 'sales'];
    expect(filterByLabel(true, labels, chatLabels)).toEqual(false);
  });
});

describe('#applyPageFilters with the WhatsApp window', () => {
  const now = 1_797_000_000;
  const filters = { conversationType: 'whatsapp_window', status: 'open' };
  const shows = (expiresAt, overrides = {}) =>
    applyPageFilters(
      {
        id: 1,
        status: 'open',
        meta: {},
        labels: [],
        messaging_window: { expires_at: expiresAt },
        ...overrides,
      },
      { ...filters }
    );

  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(now * 1000);
  });
  afterEach(() => vi.useRealTimers());

  it('keeps only what closes within the next hour', () => {
    expect(shows(now + 1)).toBe(true);
    expect(shows(now + 3600)).toBe(true);
    expect(shows(now + 3601)).toBe(false);
    expect(shows(now)).toBe(false);
  });

  it('leaves out a conversation without a window or with another status', () => {
    expect(shows(null)).toBe(false);
    expect(shows(now + 60, { messaging_window: undefined })).toBe(false);
    expect(shows(now + 60, { status: 'resolved' })).toBe(false);
  });

  it('does not touch the other lists', () => {
    expect(
      applyPageFilters(
        { id: 1, status: 'open', meta: {}, labels: [] },
        { status: 'open' }
      )
    ).toBe(true);
  });
});

describe.each(['unattended', 'waiting'])('the "%s" list', conversationType => {
  const INCOMING = 0;
  const OUTGOING = 1;
  const ACTIVITY = 2;
  const TEMPLATE = 3;
  const message = (type, at, extra = {}) => ({
    message_type: type,
    created_at: at,
    ...extra,
  });
  const shows = (conversation, status = 'open') =>
    applyPageFilters(
      { id: 1, status: 'open', meta: {}, labels: [], ...conversation },
      { conversationType, status }
    );
  const customer = message(INCOMING, 10);
  const note = message(OUTGOING, 20, { private: true });
  const emailNotice = message(TEMPLATE, 20, { content_type: 'input_email' });

  it('keeps a conversation whose last message is from the customer', () => {
    expect(shows({ last_non_activity_message: customer })).toBe(true);
    expect(
      shows({
        // An earlier reply does not take it off the list.
        first_reply_created_at: 5,
        waiting_since: 0,
        messages: [customer, message(ACTIVITY, 20)],
        last_non_activity_message: customer,
      })
    ).toBe(true);
    // Came in real time: only the newest message.
    expect(shows({ messages: [customer] })).toBe(true);
  });

  it('drops it once the team replies, even without a first reply on record', () => {
    const reply = message(OUTGOING, 20);
    expect(
      shows({
        first_reply_created_at: 0,
        waiting_since: 10,
        last_non_activity_message: reply,
      })
    ).toBe(false);
    expect(
      shows({
        messages: [customer, reply],
        last_non_activity_message: customer,
      })
    ).toBe(false);
    // A private note after the reply does not bring it back.
    expect(
      shows({
        messages: [customer, reply, message(OUTGOING, 30, { private: true })],
        last_non_activity_message: customer,
      })
    ).toBe(false);
  });

  it('follows the status picked by the person', () => {
    const resolved = {
      status: 'resolved',
      last_non_activity_message: customer,
    };
    expect(shows(resolved)).toBe(false);
    expect(shows(resolved, 'all')).toBe(true);
  });

  it('ignores private notes and automatic notices, not the CSAT survey', () => {
    const stillWaiting = message(OUTGOING, 20, {
      content_attributes: { still_waiting: true },
    });
    [note, emailNotice, message(TEMPLATE, 20), stillWaiting].forEach(last => {
      expect(shows({ messages: [customer, last] })).toBe(true);
    });
    const csat = message(TEMPLATE, 20, { content_type: 'input_csat' });
    expect(shows({ messages: [customer, csat] })).toBe(false);
  });

  it('lets the server decide when only a note or a notice came', () => {
    [note, emailNotice].forEach(last => {
      const fromList = { messages: [last], last_non_activity_message: last };
      expect(shows(fromList)).toBe(true);
      // A live update, for a conversation that was not in the list.
      const live = { messages: [last], waiting_for_reply: true };
      expect(shows(live)).toBe(true);
      expect(shows({ ...live, waiting_for_reply: false })).toBe(false);
      expect(shows({ messages: [last] })).toBe(false);
    });
    // Whoever writes after the update has the last word.
    const reply = message(OUTGOING, 30);
    expect(
      shows({ messages: [emailNotice, reply], waiting_for_reply: true })
    ).toBe(false);
    expect(
      shows({
        messages: [reply, emailNotice, { ...customer, created_at: 40 }],
        waiting_for_reply: false,
      })
    ).toBe(true);
    expect(shows({})).toBe(false);
  });

  it('does not touch the other lists', () => {
    expect(filterByUnanswered(true, 'mention', {})).toBe(true);
    expect(filterByUnanswered(false, undefined, {})).toBe(false);
    expect(
      filterByUnanswered(false, conversationType, { messages: [customer] })
    ).toBe(false);
  });

  it('takes the newest public message, the later one in the same second', () => {
    const reply = message(OUTGOING, 30);
    expect(
      latestPublicMessage({
        messages: [customer, reply, message(ACTIVITY, 40)],
        last_non_activity_message: message(INCOMING, 30),
      })
    ).toBe(reply);
    expect(latestPublicMessage({})).toBeNull();
  });
});

describe('last message sorting', () => {
  const chats = [
    { id: 1, last_message_at: null },
    { id: 2, last_message_at: 100.11 },
    { id: 3, last_message_at: 100.11 },
    { id: 4, last_message_at: 100.12 },
    { id: 5 },
  ];

  it.each([
    ['last_message_at_desc', [4, 3, 2, 5, 1]],
    ['last_message_at_asc', [2, 3, 4, 1, 5]],
  ])('uses the database null and tie order for %s', (key, expected) => {
    expect(
      [...chats].sort((a, b) => sortComparator(a, b, key)).map(c => c.id)
    ).toEqual(expected);
  });
});

describe('#applyPageFilters with WhatsApp groups', () => {
  const group = {
    id: 1,
    status: 'open',
    meta: {},
    labels: [],
    group_chat: true,
  };
  const chat = { ...group, id: 2, group_chat: false };
  const shows = (conversation, conversationType) =>
    applyPageFilters(conversation, { status: 'open', conversationType });

  it('keeps the groups only in their own list', () => {
    expect(shows(group, 'groups')).toBe(true);
    expect(shows(chat, 'groups')).toBe(false);
    expect(shows(group, undefined)).toBe(false);
    expect(shows(chat, undefined)).toBe(true);
    expect(shows(group, 'unattended')).toBe(false);
  });

  it('still shows them where the person is mentioned or takes part', () => {
    expect(shows(group, 'mention')).toBe(true);
    expect(shows(group, 'participating')).toBe(true);
  });
});

describe('#filterByStatus', () => {
  it('matches one status, all of them, or the open and the pending together', () => {
    expect(filterByStatus('open', 'open')).toBe(true);
    expect(filterByStatus('pending', 'open')).toBe(false);
    expect(filterByStatus('resolved', 'all')).toBe(true);
    expect(filterByStatus('open', 'active')).toBe(true);
    expect(filterByStatus('pending', 'active')).toBe(true);
    expect(filterByStatus('resolved', 'active')).toBe(false);
  });
});
