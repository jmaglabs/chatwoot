// Where a Caixa de Entrada item leads. The Caixa de Entrada only sorts the
// notices: replies happen in the conversation screen, in the Webmail or in "Ligações".
import { CALL_LOG_ROUTE } from 'dashboard/routes/dashboard/callLog/callLog.routes';
import { conversationHomeRoute } from 'dashboard/routes/dashboard/conversation/helpers/channelHome';

export const CONVERSATION_ROUTE = 'inbox_conversation';

// Mentions scroll the conversation to the note that mentioned the user.
const mentionMessageId = notification => {
  if (notification.notificationType !== 'conversation_mention') return null;
  if (notification.secondaryActorType !== 'Message') return null;
  return notification.secondaryActor?.id || null;
};

export const notificationTarget = (notification, accountId) => {
  const actor = notification?.primaryActor;
  if (!actor?.id) return null;

  // A missed call opens "Ligações" at that call, where it is returned.
  const callNumber = notification.secondaryActor?.displayId;
  if (notification.notificationType === 'voice_call_missed' && callNumber) {
    return {
      name: CALL_LOG_ROUTE,
      params: { accountId },
      query: { search: `#${callNumber}` },
    };
  }

  const messageId = mentionMessageId(notification);
  const home = conversationHomeRoute({
    channel: actor.channel,
    accountId,
    conversationId: actor.id,
    inboxId: actor.inboxId,
    messageId,
  });
  if (home) return home;

  return {
    name: CONVERSATION_ROUTE,
    params: { accountId, conversation_id: String(actor.id) },
    query: messageId ? { messageId: String(messageId) } : {},
  };
};
