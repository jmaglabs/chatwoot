import { autoReplyDelivery, sendsAutoReplies } from '../autoReplyDelivery';

describe('autoReplyDelivery', () => {
  it.each([
    [{ channel_type: 'Channel::Whatsapp' }, 'WHATSAPP'],
    [{ channel_type: 'Channel::TwilioSms', medium: 'whatsapp' }, 'WHATSAPP'],
    [{ channel_type: 'Channel::TwilioSms', medium: 'sms' }, 'SMS'],
    [{ channel_type: 'Channel::Sms' }, 'SMS'],
    [{ channel_type: 'Channel::FacebookPage' }, 'SOCIAL'],
    [{ channel_type: 'Channel::Instagram' }, 'SOCIAL'],
    [{ channel_type: 'Channel::Tiktok' }, 'SOCIAL'],
    [{ channel_type: 'Channel::Email' }, 'EMAIL'],
    [{ channel_type: 'Channel::WebWidget' }, 'WEB'],
    [{ channel_type: 'Channel::Api' }, 'API'],
    [{ channel_type: 'Channel::Telegram' }, 'TELEGRAM'],
    [{ channel_type: 'Channel::Line' }, 'LINE'],
    [{ channel_type: 'Channel::TwitterProfile' }, 'TWITTER'],
    [{ channel_type: 'Channel::TwilioVoice' }, 'VOICE'],
    [{}, 'OTHER'],
  ])('tells how %o sends the automatic messages', (inbox, expected) => {
    expect(autoReplyDelivery(inbox)).toBe(expected);
  });

  it('sends automatic messages on every channel but voice', () => {
    expect(sendsAutoReplies({ channel_type: 'Channel::Email' })).toBe(true);
    expect(sendsAutoReplies({ channel_type: 'Channel::TwilioVoice' })).toBe(
      false
    );
  });
});
