import ConversationRemindersAPI from '../conversationReminders';

describe('#ConversationRemindersAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const axiosMock = {
    post: vi.fn(() => Promise.resolve()),
    get: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    window.history.pushState({}, '', '/app/accounts/7/conversations');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('lists the account reminders with filters and pagination', () => {
    const signal = new AbortController().signal;
    ConversationRemindersAPI.list(
      { scope: 'mine', status: 'pending', page: 2 },
      signal
    );
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/conversation_reminders',
      { params: { scope: 'mine', status: 'pending', page: 2 }, signal }
    );
  });

  it('lists reminders of a conversation', () => {
    const signal = new AbortController().signal;
    ConversationRemindersAPI.listForConversation(42, signal);
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/conversations/42/reminders',
      { signal }
    );
  });

  it('creates, updates, completes and deletes conversation reminders', () => {
    const payload = {
      remind_at: '2026-12-16T12:00:00.000Z',
      user_id: 2,
      note: 'Ligar',
      cancel_on_reply: false,
    };
    ConversationRemindersAPI.create(42, payload);
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/conversations/42/reminders',
      { conversation_reminder: payload }
    );

    ConversationRemindersAPI.update(42, 5, { remind_at: payload.remind_at });
    expect(axiosMock.patch).toHaveBeenCalledWith(
      '/api/v1/accounts/7/conversations/42/reminders/5',
      { conversation_reminder: { remind_at: payload.remind_at } }
    );

    ConversationRemindersAPI.complete(42, 5);
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/conversations/42/reminders/5/complete'
    );

    ConversationRemindersAPI.destroy(42, 5);
    expect(axiosMock.delete).toHaveBeenCalledWith(
      '/api/v1/accounts/7/conversations/42/reminders/5'
    );
  });
});
