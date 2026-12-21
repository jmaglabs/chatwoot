import { INBOX_TYPES } from 'dashboard/helper/inbox';

// How the greeting and the away messages of an inbox reach the customer
// (tab "Saudação e horários"). They are sent by the server right after a
// customer message, through the channel of the inbox, so a 24-hour window
// (WhatsApp, Instagram, Messenger) is always open. VOICE inboxes only take
// calls and send no message.
export const autoReplyDelivery = (inbox = {}) => {
  const type = inbox.channel_type;
  if (type === INBOX_TYPES.TWILIO_VOICE) return 'VOICE';
  if (type === INBOX_TYPES.WHATSAPP) return 'WHATSAPP';
  if (type === INBOX_TYPES.TWILIO) {
    return inbox.medium === 'whatsapp' ? 'WHATSAPP' : 'SMS';
  }
  if (type === INBOX_TYPES.SMS) return 'SMS';
  if (
    [INBOX_TYPES.FB, INBOX_TYPES.INSTAGRAM, INBOX_TYPES.TIKTOK].includes(type)
  ) {
    return 'SOCIAL';
  }
  if (type === INBOX_TYPES.EMAIL) return 'EMAIL';
  if (type === INBOX_TYPES.WEB) return 'WEB';
  if (type === INBOX_TYPES.API) return 'API';
  if (type === INBOX_TYPES.TELEGRAM) return 'TELEGRAM';
  if (type === INBOX_TYPES.LINE) return 'LINE';
  if (type === INBOX_TYPES.TWITTER) return 'TWITTER';
  return 'OTHER';
};

export const sendsAutoReplies = inbox => autoReplyDelivery(inbox) !== 'VOICE';
