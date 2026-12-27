import { INBOX_TYPES } from 'dashboard/helper/inbox';

// Same rule as Conversations::PendingRule on the server: with "Conversa nova
// nasce pendente" (account setting new_conversations_pending, off unless turned
// on) a conversation the customer starts waits as pending until a person takes
// it, which opens it, and an open one never goes back to pending.
export const isPendingRuleOn = settings =>
  settings?.new_conversations_pending === true;

// Open and pending: all the team has to look at (status=active on the server).
// It is the scope of the lists a card of the Visão geral opens, not an option of
// the status menu.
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

// The status of a list that shows only what the team has to look at.
export const teamStatusFilter = settings =>
  isPendingRuleOn(settings) ? ACTIVE_STATUS_FILTER : 'open';

// The status a list starts with. With the rule on "Abertas" would hide the new
// conversations, so a person who saved it, maybe before the rule, or saved the
// old "Abertas e pendentes", starts with "Todas". A list of what is left to answer
// (teamOnly) starts without the resolved and the snoozed ones.
export const startingStatus = (saved, settings, { teamOnly = false } = {}) => {
  if (saved && saved !== 'open' && saved !== ACTIVE_STATUS_FILTER) return saved;
  if (teamOnly) return teamStatusFilter(settings);
  return isPendingRuleOn(settings) ? 'all' : 'open';
};
