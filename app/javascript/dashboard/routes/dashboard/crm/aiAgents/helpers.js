export const ROUTES = {
  INDEX: 'crm_ai_agents_index',
  NEW: 'crm_ai_agents_new',
  EDIT: 'crm_ai_agents_edit',
};

export const ROUTE_NAMES = Object.values(ROUTES);

export const LIMITS = {
  NAME: 80,
  INSTRUCTIONS: 8000,
  KNOWLEDGE: 30000,
  HANDOFF_MESSAGE: 1000,
  MAX_REPLIES: 200,
};

// Order shown in the form. Only handoff works today; the others are planned.
export const CAPABILITIES = [
  'handoff',
  'move_card',
  'open_case',
  'schedule_followup',
];
export const ACTIVE_CAPABILITIES = ['handoff'];

const CHANNEL_NAMES = {
  'Channel::WebWidget': 'Website',
  'Channel::Api': 'API',
  'Channel::Whatsapp': 'WhatsApp',
  'Channel::TwilioSms': 'Twilio',
  'Channel::FacebookPage': 'Messenger',
  'Channel::Instagram': 'Instagram',
  'Channel::Telegram': 'Telegram',
  'Channel::Line': 'LINE',
  'Channel::Email': 'Email',
  'Channel::Sms': 'SMS',
  'Channel::TiktokChannel': 'TikTok',
};

export const channelName = channelType =>
  CHANNEL_NAMES[channelType] || (channelType || '').replace('Channel::', '');

export const emptyAgent = () => ({
  name: '',
  enabled: false,
  instructions: '',
  knowledge: '',
  inbox_ids: [],
  capabilities: ['handoff'],
  handoff_team_id: null,
  handoff_assignee_id: null,
  handoff_message: '',
  max_replies_per_conversation: 20,
});

export const formFromAgent = agent => ({
  ...emptyAgent(),
  ...Object.fromEntries(
    Object.keys(emptyAgent()).map(key => [key, agent[key] ?? emptyAgent()[key]])
  ),
  inbox_ids: [...(agent.inbox_ids || [])],
  capabilities: [...(agent.capabilities || ['handoff'])],
});

const idOrNull = value =>
  value === '' || value === null || value === undefined ? null : Number(value);

export const buildPayload = form => ({
  name: form.name.trim(),
  enabled: Boolean(form.enabled),
  instructions: form.instructions,
  knowledge: form.knowledge,
  inbox_ids: [...form.inbox_ids],
  capabilities: form.capabilities.filter(item =>
    ACTIVE_CAPABILITIES.includes(item)
  ),
  handoff_team_id: idOrNull(form.handoff_team_id),
  handoff_assignee_id: idOrNull(form.handoff_assignee_id),
  handoff_message: form.handoff_message.trim(),
  max_replies_per_conversation: Number(form.max_replies_per_conversation),
});

export const validReplyLimit = value => {
  const number = Number(value);
  return (
    Number.isInteger(number) && number >= 1 && number <= LIMITS.MAX_REPLIES
  );
};

// Why AI agents cannot answer yet, from the CRM AI settings endpoint, or null.
export const setupProblem = data => {
  if (!data) return null;
  if (!data.settings?.enabled) return 'DISABLED';
  if (!data.settings?.monthly_budget_cents) return 'NO_BUDGET';
  if (!data.provider_status?.configured) return 'NO_KEY';
  return null;
};

export const apiErrorMessage = (error, fallback) =>
  error?.response?.data?.message || fallback;
