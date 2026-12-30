import {
  CONVERSATION_PRIORITY_ORDER,
  MESSAGE_TYPE,
} from 'shared/constants/messages';
import { isWindowEndingSoon } from 'dashboard/composables/useMessagingWindow';
import { CONTENT_TYPES } from 'dashboard/components-next/message/constants.js';
import {
  ACTIVE_STATUS_FILTER,
  ACTIVE_STATUSES,
} from 'dashboard/helper/pendingRule';

export const languageCode = locale => locale?.split(/[-_]/)[0];

const BOT_SENDERS = ['agent_bot', 'captain_assistant'];
// A contact message, or a bot reply written in the contact language: both read in the agent language.
export const isContactSide = (messageType, senderType) =>
  messageType === MESSAGE_TYPE.INCOMING || BOT_SENDERS.includes(senderType);

const TRANSLATABLE_CONTENT_TYPES = [
  CONTENT_TYPES.TEXT,
  CONTENT_TYPES.INCOMING_EMAIL,
];

// Only text is translated: call bubbles, cards and forms carry fixed labels, and html mail keeps its markup.
export const isTranslatable = message =>
  isContactSide(message.message_type, message.sender?.type) &&
  TRANSLATABLE_CONTENT_TYPES.includes(message.content_type) &&
  !!message.content &&
  !message.content_attributes?.deleted &&
  !message.content_attributes?.email?.html_content?.full;

// Stored with another language, a message stays translated after the thread switched to the agent language.
export const isForeign = (message, locale) => {
  const source = message.content_attributes?.source_language;
  return !!source && languageCode(source) !== languageCode(locale);
};

export const findPendingMessageIndex = (chat, message) => {
  const { echo_id: tempMessageId } = message;
  return chat.messages.findIndex(
    m => m.id === message.id || m.id === tempMessageId
  );
};

export const findMessage = (state, conversationId, messageId) =>
  state.allConversations
    .find(chat => chat.id === conversationId)
    ?.messages?.find(message => message.id === messageId);

export const filterByStatus = (chatStatus, filterStatus) => {
  if (filterStatus === 'all') return true;
  if (filterStatus === ACTIVE_STATUS_FILTER) {
    return ACTIVE_STATUSES.includes(chatStatus);
  }
  return chatStatus === filterStatus;
};

export const filterByInbox = (shouldFilter, inboxId, chatInboxId) => {
  const isOnInbox = Number(inboxId) === chatInboxId;
  return inboxId ? isOnInbox && shouldFilter : shouldFilter;
};

export const filterByTeam = (shouldFilter, teamId, chatTeamId) => {
  const isOnTeam = Number(teamId) === chatTeamId;
  return teamId ? isOnTeam && shouldFilter : shouldFilter;
};

export const filterByLabel = (shouldFilter, labels, chatLabels) => {
  const isOnLabel = labels.every(label => chatLabels.includes(label));
  return labels.length ? isOnLabel && shouldFilter : shouldFilter;
};

// A customer who writes again renews the window, so the conversation leaves the list.
export const filterByWhatsappWindow = (
  shouldFilter,
  conversationType,
  messagingWindow
) =>
  conversationType === 'whatsapp_window'
    ? isWindowEndingSoon(messagingWindow) && shouldFilter
    : shouldFilter;

// Greeting, out of office, "Seja notificado por e-mail" and "já encaminhei sua
// conversa" go out by themselves, so they answer nobody. The CSAT survey goes out
// when the conversation closes.
const isAutomaticNotice = ({
  message_type: type,
  content_type: contentType,
  content_attributes: attributes,
}) =>
  !!attributes?.still_waiting ||
  (type === MESSAGE_TYPE.TEMPLATE && contentType !== CONTENT_TYPES.INPUT_CSAT);

// Newest public message written by one of the two sides: from the list payload
// or one that came in real time (messages of the store).
export const latestPublicMessage = ({
  messages = [],
  last_non_activity_message: fromList,
} = {}) =>
  [fromList, ...messages]
    .filter(
      message =>
        message &&
        !message.private &&
        message.message_type !== MESSAGE_TYPE.ACTIVITY &&
        !isAutomaticNotice(message)
    )
    .reduce(
      (latest, message) =>
        !latest || message.created_at >= latest.created_at ? message : latest,
      null
    );

// "Não atendidas" and "Aguardando resposta": the last public message is from the
// customer (Conversations::WaitingForReply). The server sends only the newest
// message: when it is a private note or an automatic notice, its answer stands
// until the next public message. A live update brings it in waiting_for_reply;
// the list payload has only conversations that belong to the list.
const LISTS_OF_UNANSWERED = ['unattended', 'waiting'];
export const filterByUnanswered = (
  shouldFilter,
  conversationType,
  conversation
) => {
  if (!LISTS_OF_UNANSWERED.includes(conversationType)) return shouldFilter;
  const lastMessage = latestPublicMessage(conversation);
  if (lastMessage) {
    return lastMessage.message_type === MESSAGE_TYPE.INCOMING && shouldFilter;
  }
  const {
    last_non_activity_message: fromList,
    waiting_for_reply: isWaiting = !!fromList,
  } = conversation;
  return isWaiting && shouldFilter;
};

// WhatsApp groups live in their own list (Grupos); mentions and "Participando" show them too.
const LISTS_WITH_GROUPS = ['groups', 'mention', 'participating'];
export const filterByGroupChat = (
  shouldFilter,
  conversationType,
  groupChat
) => {
  if (conversationType === 'groups') return !!groupChat && shouldFilter;
  if (LISTS_WITH_GROUPS.includes(conversationType)) return shouldFilter;
  return !groupChat && shouldFilter;
};

export const applyPageFilters = (conversation, filters) => {
  const { inboxId, status, labels = [], teamId, conversationType } = filters;
  const {
    status: chatStatus,
    inbox_id: chatInboxId,
    labels: chatLabels = [],
    meta = {},
    messaging_window: messagingWindow,
    group_chat: groupChat,
  } = conversation;
  const team = meta.team || {};
  const { id: chatTeamId } = team;

  let shouldFilter = filterByStatus(chatStatus, status);
  shouldFilter = filterByInbox(shouldFilter, inboxId, chatInboxId);
  shouldFilter = filterByTeam(shouldFilter, teamId, chatTeamId);
  shouldFilter = filterByLabel(shouldFilter, labels, chatLabels);
  shouldFilter = filterByWhatsappWindow(
    shouldFilter,
    conversationType,
    messagingWindow
  );
  shouldFilter = filterByUnanswered(
    shouldFilter,
    conversationType,
    conversation
  );
  shouldFilter = filterByGroupChat(shouldFilter, conversationType, groupChat);

  return shouldFilter;
};

/**
 * Filters conversations based on user role and permissions
 *
 * @param {Object} conversation - The conversation object to check permissions for
 * @param {string} role - The user's role (administrator, agent, etc.)
 * @param {Array<string>} permissions - List of permission strings the user has
 * @param {number|string} currentUserId - The ID of the current user
 * @returns {boolean} - Whether the user has permissions to access this conversation
 */
export const applyRoleFilter = (
  conversation,
  role,
  permissions,
  currentUserId
) => {
  // the role === "agent" check is typically not correct on it's own
  // the backend handles this by checking the custom_role_id at the user model
  // here however, the `getUserRole` returns "custom_role" if the id is present,
  // so we can check the role === "agent" directly
  if (['administrator', 'agent'].includes(role)) {
    return true;
  }

  // Check for full conversation management permission
  if (permissions.includes('conversation_manage')) {
    return true;
  }

  const conversationAssignee = conversation.meta.assignee;
  const { assignee_type: assigneeType = 'User' } = conversation.meta;
  // With a bot or an AI agent there is no person on it yet.
  const isUnassigned = !conversationAssignee || assigneeType !== 'User';
  const isAssignedToUser =
    !isUnassigned && conversationAssignee.id === currentUserId;

  const participantIds = conversation.meta.participant_ids || [];
  const isParticipant = participantIds.includes(currentUserId);

  // Same rule as Conversations::RoleScope on the server
  const isOwn = isAssignedToUser || isParticipant;
  const canManageUnassigned = permissions.includes(
    'conversation_unassigned_manage'
  );
  const canManageOwn =
    canManageUnassigned ||
    permissions.includes('conversation_participating_manage');

  return (canManageOwn && isOwn) || (canManageUnassigned && isUnassigned);
};

export const isLastMessageSort = key =>
  key === 'last_message_at_desc' || key === 'last_message_at_asc';

const SORT_OPTIONS = {
  last_message_at_asc: ['sortOnLastMessageAt', 'asc'],
  last_message_at_desc: ['sortOnLastMessageAt', 'desc'],
  last_activity_at_asc: ['sortOnLastActivityAt', 'asc'],
  last_activity_at_desc: ['sortOnLastActivityAt', 'desc'],
  created_at_asc: ['sortOnCreatedAt', 'asc'],
  created_at_desc: ['sortOnCreatedAt', 'desc'],
  display_id_desc: ['sortOnDisplayId', 'desc'],
  priority_asc: ['sortOnPriority', 'asc'],
  priority_desc: ['sortOnPriority', 'desc'],
  waiting_since_asc: ['sortOnWaitingSince', 'asc'],
  waiting_since_desc: ['sortOnWaitingSince', 'desc'],
  priority_desc_created_at_asc: ['sortOnPriorityCreatedAt', 'desc'],
  unread: ['sortOnUnread', 'desc'],
};
const sortAscending = (valueA, valueB) => valueA - valueB;
const sortDescending = (valueA, valueB) => valueB - valueA;

const getSortOrderFunction = sortOrder =>
  sortOrder === 'asc' ? sortAscending : sortDescending;

const sortConfig = {
  sortOnLastMessageAt: (a, b, sortDirection) => {
    const first = a.last_message_at;
    const second = b.last_message_at;
    if (first == null && second != null) return 1;
    if (second == null && first != null) return -1;
    const compare = getSortOrderFunction(sortDirection);
    return compare(first, second) || compare(a.id, b.id);
  },

  sortOnLastActivityAt: (a, b, sortDirection) =>
    getSortOrderFunction(sortDirection)(a.last_activity_at, b.last_activity_at),

  sortOnCreatedAt: (a, b, sortDirection) =>
    getSortOrderFunction(sortDirection)(a.created_at, b.created_at) ||
    getSortOrderFunction(sortDirection)(a.id, b.id),

  sortOnDisplayId: (a, b, sortDirection) =>
    getSortOrderFunction(sortDirection)(a.id, b.id),

  sortOnPriority: (a, b, sortDirection) => {
    const DEFAULT_FOR_NULL = sortDirection === 'asc' ? 5 : 0;

    const p1 = CONVERSATION_PRIORITY_ORDER[a.priority] || DEFAULT_FOR_NULL;
    const p2 = CONVERSATION_PRIORITY_ORDER[b.priority] || DEFAULT_FOR_NULL;
    const priorityDiff = getSortOrderFunction(sortDirection)(p1, p2);
    if (priorityDiff !== 0) return priorityDiff;

    return sortDescending(a.last_activity_at, b.last_activity_at);
  },

  sortOnPriorityCreatedAt: (a, b) => {
    const DEFAULT_FOR_NULL = 0;
    const p1 = CONVERSATION_PRIORITY_ORDER[a.priority] || DEFAULT_FOR_NULL;
    const p2 = CONVERSATION_PRIORITY_ORDER[b.priority] || DEFAULT_FOR_NULL;
    if (p1 !== p2) return p2 - p1;
    return a.created_at - b.created_at;
  },

  sortOnWaitingSince: (a, b, sortDirection) => {
    const sortFunc = getSortOrderFunction(sortDirection);
    if (!a.waiting_since || !b.waiting_since) {
      if (!a.waiting_since && !b.waiting_since) {
        return sortAscending(a.created_at, b.created_at);
      }
      return a.waiting_since ? -1 : 1;
    }

    return sortFunc(a.waiting_since, b.waiting_since);
  },

  sortOnUnread: (a, b) => {
    const unreadCountDiff = (b.unread_count || 0) - (a.unread_count || 0);
    if (unreadCountDiff !== 0) return unreadCountDiff;

    return (b.last_activity_at || 0) - (a.last_activity_at || 0);
  },
};

export const sortComparator = (a, b, sortKey) => {
  const [sortMethod, sortDirection] =
    SORT_OPTIONS[sortKey] || SORT_OPTIONS.last_activity_at_desc;
  return sortConfig[sortMethod](a, b, sortDirection);
};
