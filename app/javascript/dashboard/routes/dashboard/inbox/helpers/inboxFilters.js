// Tabs, filters, reason badges and day groups of the Caixa de Entrada.
// The server filters the pages (NotificationFinder); the same rules run here
// so notifications that arrive in real time land only in the matching view.

export const EMAIL_CHANNEL = 'Channel::Email';

export const INBOX_TABS = [
  { key: 'all', icon: 'i-lucide-inbox' },
  { key: 'conversations', icon: 'i-lucide-messages-square' },
  { key: 'emails', icon: 'i-lucide-mail' },
  { key: 'mentions', icon: 'i-lucide-at-sign' },
  { key: 'assigned', icon: 'i-lucide-user-check' },
  { key: 'unread', icon: 'i-lucide-circle-dot' },
];

export const DEFAULT_INBOX_TAB = 'all';

export const isInboxTab = key => INBOX_TABS.some(tab => tab.key === key);

// Same keys and types as NotificationFinder::REASON_TYPES (+ the reasons of
// NotificationFinder::CONVERSATION_REASONS, that look at the conversation).
export const REASON_TYPES = {
  new_message: [
    'assigned_conversation_new_message',
    'participating_conversation_new_message',
  ],
  new_conversation: ['conversation_creation'],
  assignment: [
    'conversation_assignment',
    'conversation_taken_over',
    'conversation_invite',
  ],
  mention: ['conversation_mention'],
  sla: [
    'sla_missed_first_response',
    'sla_missed_next_response',
    'sla_missed_resolution',
  ],
  reminder: ['conversation_reminder'],
  call: ['voice_call_missed'],
};

export const INBOX_REASONS = [
  'new_message',
  'assignment',
  'mention',
  'sla',
  'ai_handoff',
  'new_conversation',
  'reminder',
  'call',
  'waiting',
  'followup_today',
];

const TAB_CHANNEL = { conversations: 'conversation', emails: 'email' };

// Query for the notifications API from the view state of the list.
export const buildInboxQuery = ({
  tab = DEFAULT_INBOX_TAB,
  inboxId = null,
  reasons = [],
  status = '',
  sortOrder,
  page = 1,
} = {}) => ({
  page,
  sortOrder,
  status,
  // Every tab but "Não lidas" also lists what was already read.
  type: tab === 'unread' ? '' : 'read',
  channel: TAB_CHANNEL[tab],
  inboxId: inboxId || undefined,
  reasons: tab === 'mentions' ? ['mention'] : reasons,
  assignedToMe: tab === 'assigned',
});

export const isEmailNotification = notification =>
  notification?.primaryActor?.channel === EMAIL_CHANNEL;

// Reasons that look at the conversation, not at the notification type.
const CONVERSATION_REASON_MATCHERS = {
  ai_handoff: notification => notification.aiHandoff === true,
  waiting: ({ primaryActor }, teamStatuses) =>
    teamStatuses.includes(primaryActor?.status) &&
    Number(primaryActor?.waitingSince) > 0,
  followup_today: notification => notification.followupToday === true,
};

const matchesReasons = (notification, reasons, teamStatuses) => {
  if (!reasons.length) return true;
  return reasons.some(reason => {
    const matcher = CONVERSATION_REASON_MATCHERS[reason];
    if (matcher) return matcher(notification, teamStatuses);
    return (REASON_TYPES[reason] || []).includes(notification.notificationType);
  });
};

// Assigned to the user or answered by them in "Também atendem", the same rule
// as the server (Conversation.answered_by), the Minhas tab and its counter.
// The store camelizes the conversation, so co_assignees is coAssignees here.
const isAnsweredByUser = (actor, currentUserId) =>
  actor.meta?.assignee?.id === currentUserId ||
  (actor.meta?.coAssignees || []).some(person => person.id === currentUserId);

const matchesTab = (notification, tab, currentUserId) => {
  const actor = notification.primaryActor;
  switch (tab) {
    case 'conversations':
      return !actor || !isEmailNotification(notification);
    case 'emails':
      return !actor || isEmailNotification(notification);
    case 'mentions':
      return notification.notificationType === 'conversation_mention';
    case 'assigned':
      return !actor || isAnsweredByUser(actor, currentUserId);
    default:
      // "Não lidas" keeps what was read while open, like the old list did.
      return true;
  }
};

// teamStatuses: the statuses the team has to look at (helper/pendingRule).
export const matchesInboxView = (
  notification,
  { tab = DEFAULT_INBOX_TAB, inboxId = null, reasons = [] } = {},
  currentUserId = null,
  teamStatuses = ['open']
) => {
  if (!matchesTab(notification, tab, currentUserId)) return false;
  const actor = notification.primaryActor;
  if (inboxId && actor && actor.inboxId !== inboxId) return false;
  // The server lists only mentions on this tab, whatever reasons are saved.
  if (tab === 'mentions') return true;
  return matchesReasons(notification, reasons, teamStatuses);
};

// Badge with the reason only when it tells something the card does not:
// new messages and automatic assignments need no badge.
const REASON_BADGES = {
  conversation_mention: ['mention', 'i-lucide-at-sign', 'text-n-blue-11'],
  conversation_creation: [
    'new_conversation',
    'i-lucide-message-square-plus',
    'text-n-blue-11',
  ],
  sla_missed_first_response: ['sla', 'i-lucide-heart-crack', 'text-n-ruby-11'],
  sla_missed_next_response: ['sla', 'i-lucide-heart-crack', 'text-n-ruby-11'],
  sla_missed_resolution: ['sla', 'i-lucide-heart-crack', 'text-n-ruby-11'],
  voice_call_missed: ['call', 'i-lucide-phone-missed', 'text-n-ruby-11'],
  conversation_reminder: [
    'reminder',
    'i-lucide-alarm-clock',
    'text-n-slate-11',
  ],
  // While nobody took the case the card shows "Passada pela IA" (aiHandoff).
  support_case_opened: ['case', 'i-lucide-life-buoy', 'text-n-amber-11'],
  support_case_stale: ['case_stale', 'i-lucide-hourglass', 'text-n-amber-11'],
  conversation_invite: ['invite', 'i-lucide-user-round-plus', 'text-n-blue-11'],
  conversation_taken_over: [
    'taken_over',
    'i-lucide-user-round-x',
    'text-n-amber-11',
  ],
};

export const reasonBadgeOf = notification => {
  if (!notification) return null;
  if (notification.aiHandoff) {
    return {
      key: 'ai_handoff',
      icon: 'i-lucide-bot',
      color: 'text-n-amber-11',
    };
  }
  const { notificationType, secondaryActorType, secondaryActor } = notification;
  if (notificationType === 'conversation_assignment') {
    if (secondaryActorType !== 'User' || !secondaryActor?.name) return null;
    return {
      key: 'assigned_by',
      icon: 'i-lucide-user-check',
      color: 'text-n-slate-11',
      name: secondaryActor.name,
    };
  }
  const badge = REASON_BADGES[notificationType];
  if (!badge) return null;
  const [key, icon, color] = badge;
  return { key, icon, color };
};

// Groups the (already sorted) list by day of the last activity: today,
// yesterday, the last 7 days and older. Groups keep the list order.
const DAY = 24 * 60 * 60 * 1000;

const startOfDay = date =>
  new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();

export const dayGroupOf = (timestamp, now = new Date()) => {
  if (!timestamp) return 'older';
  const today = startOfDay(now);
  const time = timestamp * 1000;
  if (time >= today) return 'today';
  if (time >= today - DAY) return 'yesterday';
  if (time >= today - 6 * DAY) return 'this_week';
  return 'older';
};

export const groupByDay = (notifications, now = new Date()) => {
  const groups = new Map();
  notifications.forEach(notification => {
    const key = dayGroupOf(
      notification.lastActivityAt || notification.createdAt,
      now
    );
    if (!groups.has(key)) groups.set(key, { key, items: [] });
    groups.get(key).items.push(notification);
  });
  return [...groups.values()];
};

// Keyboard shortcuts of the list. Only keys pressed on the list itself
// count: Enter, Delete or a letter typed on a button or menu inside a card
// belongs to that control.
const LIST_KEYS = {
  ArrowDown: 'next',
  j: 'next',
  ArrowUp: 'previous',
  k: 'previous',
  Enter: 'open',
  u: 'toggle_read',
  s: 'snooze',
  Delete: 'delete',
  x: 'toggle_select',
  Escape: 'clear_selection',
};

export const listKeyAction = event => {
  if (!event || event.target !== event.currentTarget) return null;
  if (event.metaKey || event.ctrlKey || event.altKey) return null;
  return LIST_KEYS[event.key] || null;
};
