import {
  conversationHomeRoute,
  inboxHomeRoute,
  isCallLogPath,
  livesInConversations,
} from '../channelHome';

const EMAIL = 'Channel::Email';
const PHONE = 'Channel::TwilioVoice';
const WHATSAPP = 'Channel::Whatsapp';

describe('channelHome', () => {
  it('keeps every inbox in the conversations but emails and phone calls', () => {
    const listed = [EMAIL, PHONE, WHATSAPP, 'Channel::TwilioSms']
      .map(channel => ({ channel_type: channel }))
      .filter(livesInConversations);
    expect(listed.map(inbox => inbox.channel_type)).toEqual([
      WHATSAPP,
      'Channel::TwilioSms',
    ]);
  });

  it('opens a phone inbox in "Ligações", filtered by it', () => {
    const inbox = { accountId: 2, inboxId: 12 };
    expect(inboxHomeRoute({ ...inbox, channel: PHONE })).toEqual({
      name: 'call_log',
      params: { accountId: 2 },
      query: { channel: 'inbox-12' },
    });
    expect(inboxHomeRoute({ ...inbox, channel: EMAIL }).name).toBe(
      'webmail_folder'
    );
    expect(inboxHomeRoute({ ...inbox, channel: WHATSAPP })).toBeNull();
    expect(inboxHomeRoute({ ...inbox, channel: undefined })).toBeNull();
  });

  it('opens a phone conversation inside "Ligações", at the message of the link', () => {
    const conversation = { accountId: 2, conversationId: 55, inboxId: 12 };
    expect(
      conversationHomeRoute({ ...conversation, channel: PHONE, messageId: 9 })
    ).toEqual({
      name: 'call_conversation',
      params: { accountId: 2, conversation_id: '55' },
      query: { messageId: '9' },
    });
    expect(
      conversationHomeRoute({ ...conversation, channel: WHATSAPP })
    ).toBeNull();
  });

  it('knows the address of the list of calls', () => {
    expect(isCallLogPath('/app/accounts/2/calls')).toBe(true);
    expect(isCallLogPath('/app/accounts/2/calls?page=3')).toBe(true);
    expect(isCallLogPath('/app/accounts/2/calls/conversations/5')).toBe(false);
    expect(isCallLogPath(null)).toBe(false);
  });
});
