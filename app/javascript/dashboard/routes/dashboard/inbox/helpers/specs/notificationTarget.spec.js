import { notificationTarget } from '../notificationTarget';

// Fictional data only.
const notification = (overrides = {}) => ({
  id: 1,
  notificationType: 'assigned_conversation_new_message',
  primaryActor: { id: 10, inboxId: 3, channel: 'Channel::Whatsapp' },
  secondaryActorType: 'User',
  secondaryActor: { id: 7 },
  ...overrides,
});

describe('notificationTarget', () => {
  it('opens WhatsApp, chat and other channels in the conversation screen', () => {
    expect(notificationTarget(notification(), 1)).toEqual({
      name: 'inbox_conversation',
      params: { accountId: 1, conversation_id: '10' },
      query: {},
    });
  });

  it('opens emails in the Webmail thread of their mailbox', () => {
    const email = notification({
      primaryActor: { id: 11, inboxId: 4, channel: 'Channel::Email' },
    });

    expect(notificationTarget(email, 1)).toEqual({
      name: 'webmail_thread',
      params: { accountId: 1, folder: 'inbox', conversationId: '11' },
      query: { inbox_id: '4' },
    });
  });

  it('opens a missed call in "Ligações", at that call', () => {
    const missed = notification({
      notificationType: 'voice_call_missed',
      primaryActor: { id: 12, inboxId: 5, channel: 'Channel::TwilioVoice' },
      secondaryActorType: 'TwilioVoiceCall',
      secondaryActor: { id: 90, displayId: 31 },
    });

    expect(notificationTarget(missed, 1)).toEqual({
      name: 'call_log',
      params: { accountId: 1 },
      query: { search: '#31' },
    });
  });

  it('opens the other notices of a phone call in its conversation, in "Ligações"', () => {
    const mention = notification({
      notificationType: 'conversation_mention',
      primaryActor: { id: 12, inboxId: 5, channel: 'Channel::TwilioVoice' },
      secondaryActorType: 'Message',
      secondaryActor: { id: 55 },
    });

    expect(notificationTarget(mention, 1)).toEqual({
      name: 'call_conversation',
      params: { accountId: 1, conversation_id: '12' },
      query: { messageId: '55' },
    });
  });

  it('scrolls the conversation to the note of a mention', () => {
    const mention = notification({
      notificationType: 'conversation_mention',
      secondaryActorType: 'Message',
      secondaryActor: { id: 55 },
    });

    expect(notificationTarget(mention, 1).query).toEqual({ messageId: '55' });
  });

  it('opens a mention without its message at the end of the conversation', () => {
    const mention = notification({
      notificationType: 'conversation_mention',
      secondaryActorType: 'Message',
      secondaryActor: null,
    });

    expect(notificationTarget(mention, 1).query).toEqual({});
  });

  it('leads nowhere when the conversation is not available', () => {
    expect(notificationTarget(notification({ primaryActor: null }), 1)).toBe(
      null
    );
  });
});
