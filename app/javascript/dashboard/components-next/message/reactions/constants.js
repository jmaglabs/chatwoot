import { MESSAGE_TYPES } from '../constants';

export const REACTION_SIDES = { CUSTOMER: 'customer', BUSINESS: 'business' };

// The same six WhatsApp offers first.
export const QUICK_REACTIONS = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

// WhatsApp does not deliver a reaction to an older message.
const MAX_AGE_IN_SECONDS = 30 * 24 * 60 * 60;

// Whether the team can react to the message in this inbox. The 24 hours of WhatsApp are not checked here: the
// server refuses the reaction and says why, so nobody wonders where the option went.
export const canReactTo = (message, inbox) =>
  !!inbox?.supports_message_reactions &&
  message.messageType === MESSAGE_TYPES.INCOMING &&
  !!message.sourceId &&
  !message.contentAttributes?.deleted &&
  Date.now() / 1000 - message.createdAt < MAX_AGE_IN_SECONDS;
