// Equipe de IA: the Central de IA, its agents and the activity log.

export const ROUTES = {
  CENTRAL: 'crm_ai_team',
  SETTINGS: 'crm_ai_team_settings',
  ACTIVITY: 'crm_ai_team_activity',
};

export const AI_TEAM_ROUTE_NAMES = Object.values(ROUTES);

// The order of the agents on every screen.
export const AGENT_KINDS = [
  'analyst',
  'prospector',
  'qualifier',
  'supervisor',
  'organizer',
  'trainer',
];

export const AUTONOMIES = ['suggest', 'limited', 'auto'];

export const ACTIVITY_KINDS = [
  'answer',
  'proposal',
  'action',
  'note',
  'schedule',
];
export const ACTIVITY_STATUSES = [
  'done',
  'proposed',
  'approved',
  'rejected',
  'failed',
  'blocked',
];

// i18n key of a value of the API (analyst → ANALYST). Unknown values give ''.
export const keyOf = (value, known) =>
  known.includes(value) ? String(value).toUpperCase() : '';

// Name of an agent: the six of the team plus the @IA assistant.
export const agentNameKey = kind => {
  if (kind === 'assistant') return 'CRM_AI_TEAM.AGENTS.ASSISTANT.NAME';
  const key = keyOf(kind, AGENT_KINDS);
  return key ? `CRM_AI_TEAM.AGENTS.${key}.NAME` : '';
};

// Who may ask an agent, from the permission of the catalog.
const WHO = {
  report_manage: 'REPORT_MANAGE',
  contact_edit: 'CONTACT_EDIT',
  attendance_view: 'ATTENDANCE_VIEW',
  administrator: 'ADMINISTRATOR',
};
export const whoKey = permission =>
  `CRM_AI_TEAM.SETTINGS.WHO_OPTIONS.${WHO[permission] || 'ADMINISTRATOR'}`;

// Screens with a reply box or send buttons at the bottom: the floating button
// becomes a small tab on the right edge there, so it covers nothing.
export const CONVERSATION_ROUTES = [
  'inbox_conversation',
  'webmail_conversation',
  'webmail_thread',
  'webmail_label_thread',
  'webmail_compose',
  'conversation_through_inbox',
  'conversations_through_label',
  'team_conversations_through_label',
  'conversations_through_folders',
  'conversation_through_mentions',
  'conversation_through_unattended',
  'conversation_through_whatsapp_window',
  'conversation_through_participating',
  'call_conversation',
  'inbox_view_conversation',
];

// The newest first, then by id (a thread with no message yet goes by creation).
export const sortThreads = threads =>
  [...threads].sort(
    (a, b) =>
      (b.last_message_at || b.created_at || 0) -
        (a.last_message_at || a.created_at || 0) || b.id - a.id
  );

// Puts a thread on top of the list, replacing its older copy.
export const upsertThread = (threads, thread) =>
  sortThreads([
    { ...thread, messages: undefined },
    ...threads.filter(item => item.id !== thread.id),
  ]).map(({ messages, ...rest }) => rest);

// Adds messages to a list without repeating one (the API returns the question
// and the answer of each ask).
export const mergeMessages = (current, incoming) => {
  const ids = new Set(current.map(message => message.id));
  return [...current, ...incoming.filter(message => !ids.has(message.id))];
};

// A button of an answer the screen knows how to run.
export const isKnownAction = action =>
  Boolean(action) &&
  ((action.type === 'link' && Boolean(action.route)) ||
    (action.type === 'schedule' && Boolean(action.prompt)));

export const apiError = (error, fallback) =>
  error?.response?.data?.message || error?.response?.data?.error || fallback;
