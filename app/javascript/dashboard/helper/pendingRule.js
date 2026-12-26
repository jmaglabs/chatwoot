import { INBOX_TYPES } from 'dashboard/helper/inbox';

// Same rule as Conversations::PendingRule on the server: with "Conversa nova
// nasce pendente" (account setting new_conversations_pending, off unless turned
// on) a conversation the customer starts waits as pending until a person takes
// it, which opens it, and an open one never goes back to pending.
export const isPendingRuleOn = settings =>
  settings?.new_conversations_pending === true;

// "Abertas e pendentes": all the team has to look at (status=active on the server).
export const ACTIVE_STATUS_FILTER = 'active';
export const ACTIVE_STATUSES = ['open', 'pending'];

// The statuses of the conversations the team has to look at.
export const teamStatusesOf = settings =>
  isPendingRuleOn(settings) ? ACTIVE_STATUSES : ['open'];

// Emails and phone calls have pages of their own, without "Assumir".
const OWN_PAGE_CHANNEL_TYPES = [INBOX_TYPES.EMAIL, INBOX_TYPES.TWILIO_VOICE];

// Only a person who takes it answers the customer there.
export const isWaitingToBeTaken = (chat, settings) => {
  if (!isPendingRuleOn(settings) || chat?.status !== 'pending') return false;
  const channel = chat.meta?.channel || chat.channel;
  return !chat.group_chat && !OWN_PAGE_CHANNEL_TYPES.includes(channel);
};

// The status a list starts with. With the rule on "Abertas" would hide the new
// conversations, so what the person saved before it starts with both.
export const startingStatus = (saved, settings) => {
  if (isPendingRuleOn(settings)) {
    return !saved || saved === 'open' ? ACTIVE_STATUS_FILTER : saved;
  }
  return !saved || saved === ACTIVE_STATUS_FILTER ? 'open' : saved;
};
