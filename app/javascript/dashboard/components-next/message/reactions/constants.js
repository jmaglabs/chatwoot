import { MESSAGE_TYPES } from '../constants';

export const REACTION_SIDES = { CUSTOMER: 'customer', BUSINESS: 'business' };

// The same six WhatsApp offers first.
export const QUICK_REACTIONS = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

// For a channel with a list of its own, the closest to the ones it does not take.
const SIMILAR = { '😂': '🤣', '😮': '😱' };

const DAY_IN_SECONDS = 24 * 60 * 60;

// allowed: the emojis the channel takes; empty when it takes any.
export const quickReactions = allowed =>
  allowed?.length
    ? QUICK_REACTIONS.map(emoji =>
        allowed.includes(emoji) ? emoji : SIMILAR[emoji]
      ).filter(emoji => allowed.includes(emoji))
    : QUICK_REACTIONS;

const isRecent = (message, maxAgeInDays) =>
  !maxAgeInDays ||
  Date.now() / 1000 - message.createdAt < maxAgeInDays * DAY_IN_SECONDS;

// Whether the team can react to the message in this inbox. The 24 hours of Meta are not checked here: the
// server refuses the reaction and says why, so nobody wonders where the option went.
export const canReactTo = (message, inbox, conversation) =>
  !!inbox?.supports_message_reactions &&
  // Telegram has no reactions when the bot answers in the name of a person.
  !conversation?.additional_attributes?.business_connection_id &&
  message.messageType === MESSAGE_TYPES.INCOMING &&
  !!message.sourceId &&
  !message.contentAttributes?.deleted &&
  isRecent(message, inbox.message_reaction_limits?.max_age_days);
