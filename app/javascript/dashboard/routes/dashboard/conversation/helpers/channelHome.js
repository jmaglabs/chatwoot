import { INBOX_TYPES } from 'dashboard/helper/inbox';
import {
  webmailInboxRoute,
  webmailThreadRoute,
} from 'dashboard/routes/dashboard/webmail/helpers/folders';
import { CALL_LOG_ROUTE } from 'dashboard/routes/dashboard/callLog/callLog.routes';
import { inboxChannel } from 'dashboard/routes/dashboard/callLog/useCallLogFilters';

// Some inboxes have a page of their own and stay out of "Conversas": emails live in
// the Webmail and phone calls ("Ligação (Twilio)") in "Ligações". The old address of
// the conversation of a call (/calls/conversations/:id) only leads to that window.
export const CALL_CONVERSATION_ROUTE = 'call_conversation';

// The address of the list itself, not of a conversation opened from it.
export const isCallLogPath = path =>
  /^\/app\/accounts\/\d+\/calls(\?|$)/.test(path || '');

export const livesInConversations = inbox =>
  ![INBOX_TYPES.EMAIL, INBOX_TYPES.TWILIO_VOICE].includes(inbox?.channel_type);

// A phone call never opens as a conversation: there is nothing to answer. The
// conversation of a call opens the window of the call over "Ligações".
export const callConversationRoute = ({
  accountId,
  conversationId,
  messageId,
}) => ({
  name: CALL_LOG_ROUTE,
  params: { accountId },
  query: {
    conversation: String(conversationId),
    ...(messageId ? { messageId: String(messageId) } : {}),
  },
});

// Page of an inbox that is not in "Conversas", or null.
export const inboxHomeRoute = ({ channel, accountId, inboxId }) => {
  if (channel === INBOX_TYPES.EMAIL)
    return webmailInboxRoute({ accountId, inboxId });
  if (channel === INBOX_TYPES.TWILIO_VOICE)
    return {
      name: CALL_LOG_ROUTE,
      params: { accountId },
      query: { channel: inboxChannel(inboxId) },
    };
  return null;
};

// Page of a conversation that is not in "Conversas", or null.
export const conversationHomeRoute = ({ channel, ...conversation }) => {
  if (channel === INBOX_TYPES.EMAIL) return webmailThreadRoute(conversation);
  if (channel === INBOX_TYPES.TWILIO_VOICE)
    return callConversationRoute(conversation);
  return null;
};
