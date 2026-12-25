import {
  findPendingMessageIndex,
  sortComparator,
  applyPageFilters,
  filterByInbox,
  filterByTeam,
  filterByLabel,
  filterByUnattended,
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

describe('#filterByUnattended', () => {
  it('returns true if conversation type is unattended and has no first reply', () => {
    expect(filterByUnattended(true, 'unattended', undefined)).toEqual(true);
  });
  it('returns false if conversation type is not unattended and has no first reply', () => {
    expect(filterByUnattended(false, 'mentions', undefined)).toEqual(false);
  });
  it('returns true if conversation type is unattended and has first reply', () => {
    expect(filterByUnattended(true, 'mentions', 123)).toEqual(true);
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
