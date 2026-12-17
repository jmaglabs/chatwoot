// Where a Caixa de Entrada item leads. The Caixa de Entrada only sorts the
// notices: replies happen in the conversation screen or in the Webmail.
import { webmailThreadRoute } from 'dashboard/routes/dashboard/webmail/helpers/folders';
import { isEmailNotification } from './inboxFilters';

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

  if (isEmailNotification(notification)) {
    return webmailThreadRoute({
      accountId,
      conversationId: actor.id,
      inboxId: actor.inboxId,
    });
  }

  const messageId = mentionMessageId(notification);
  return {
    name: CONVERSATION_ROUTE,
    params: { accountId, conversation_id: String(actor.id) },
    query: messageId ? { messageId: String(messageId) } : {},
  };
};
