import { channelName } from '../helpers';

describe('channelName', () => {
  it('names the phone call and TikTok inboxes', () => {
    expect(channelName('Channel::TwilioVoice')).toBe('Ligações (Twilio)');
    expect(channelName('Channel::Tiktok')).toBe('TikTok');
  });

  it('falls back to the type without the prefix', () => {
    expect(channelName('Channel::Unknown')).toBe('Unknown');
    expect(channelName(undefined)).toBe('');
  });
});
