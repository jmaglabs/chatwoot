export const ROUTES = {
  INDEX: 'crm_ai_agents_index',
  NEW: 'crm_ai_agents_new',
  EDIT: 'crm_ai_agents_edit',
  KNOWLEDGE: 'crm_ai_knowledge',
  USAGE: 'crm_ai_usage',
  RUNS: 'crm_ai_runs',
};

// Screens of the "Agentes de IA" menu item: the list and the agent form. The
// knowledge base and the costs have their own items.
export const AGENT_ROUTE_NAMES = [ROUTES.INDEX, ROUTES.NEW, ROUTES.EDIT];

export const AI_SETTINGS_ROUTE = 'settings_ai';

// The AI agents page used to have tabs (?tab=). Each one is a page now, and
// the old addresses still open the right one.
export const OLD_TAB_ROUTES = {
  knowledge: ROUTES.KNOWLEDGE,
  costs: ROUTES.USAGE,
  handoffs: 'crm_alerts',
  provider: AI_SETTINGS_ROUTE,
};

// triage answers first in an inbox and passes the conversation on.
export const ROLES = ['triage', 'specialist'];

export const LIMITS = {
  NAME: 80,
  INSTRUCTIONS: 8000,
  KNOWLEDGE: 30000,
  HANDOFF_MESSAGE: 1000,
  MAX_REPLIES: 200,
  ROUTING_DESCRIPTION: 500,
};

// Order shown in the form. Handoff is always on; the other actions start off
// and each agent gets only the ones an admin ticks.
export const CAPABILITIES = [
  'handoff',
  'move_card',
  'open_case',
  'schedule_followup',
];
export const FIXED_CAPABILITIES = ['handoff'];
export const ACTIVE_CAPABILITIES = [...CAPABILITIES];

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
  role: 'specialist',
  provider: '',
  model: '',
  routing_description: '',
  route_agent_ids: [],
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
  route_agent_ids: [...(agent.route_agent_ids || [])],
  capabilities: [...(agent.capabilities || ['handoff'])],
});

// The form opens with the draft when there is one, else with what is published.
export const formToEdit = agent =>
  formFromAgent({ ...agent, ...(agent.draft?.config || {}) });

const idOrNull = value =>
  value === '' || value === null || value === undefined ? null : Number(value);

// What a draft, a version and a test hold. The inboxes and the on/off switch
// are not part of it: they change right away.
export const buildConfig = form => ({
  name: form.name.trim(),
  role: ROLES.includes(form.role) ? form.role : 'specialist',
  provider: form.provider || null,
  model: (form.model || '').trim() || null,
  routing_description: (form.routing_description || '').trim(),
  instructions: form.instructions,
  knowledge: form.knowledge,
  route_agent_ids: [...form.route_agent_ids],
  capabilities: form.capabilities.filter(item =>
    ACTIVE_CAPABILITIES.includes(item)
  ),
  handoff_team_id: idOrNull(form.handoff_team_id),
  handoff_assignee_id: idOrNull(form.handoff_assignee_id),
  handoff_message: form.handoff_message.trim(),
  max_replies_per_conversation: Number(form.max_replies_per_conversation),
});

export const buildPayload = form => ({
  ...buildConfig(form),
  inbox_ids: [...form.inbox_ids],
});

export const validReplyLimit = value => {
  const number = Number(value);
  return (
    Number.isInteger(number) && number >= 1 && number <= LIMITS.MAX_REPLIES
  );
};

const providersWithKey = data =>
  (data?.provider_status?.providers || [])
    .filter(item => item.key_present)
    .map(item => item.id);

// What is missing in the provider and model of an agent: 'NO_KEY', 'PROVIDER',
// 'MODEL' or null. Both are required, but an agent whose key was removed can
// still save its other fields while that choice stays as it was.
export const providerChoiceProblem = (form, saved, data) => {
  const ready = providersWithKey(data);
  const unchanged =
    saved && form.provider === saved.provider && form.model === saved.model;
  if (unchanged && !ready.includes(form.provider)) return null;
  if (data && !ready.length) return 'NO_KEY';
  if (!form.provider) return 'PROVIDER';
  return (form.model || '').trim() ? null : 'MODEL';
};

// Why AI agents cannot answer yet, from the CRM AI settings endpoint, or null.
// DISABLED only happens when support paused AI for the account (no UI switch).
// The monthly limit is optional, so no limit is not a problem.
export const setupProblem = data => {
  if (!data) return null;
  if (!data.settings?.enabled) return 'DISABLED';
  if (!data.provider_status?.configured) return 'NO_KEY';
  return null;
};

// Inbox ids of an agent with `inboxId` added or removed.
export const toggledIds = (ids, id, checked) =>
  checked
    ? [...new Set([...(ids || []), id])]
    : (ids || []).filter(item => item !== id);

export const apiErrorMessage = (error, fallback) =>
  error?.response?.data?.message || fallback;

// Versions and tests of an agent.
export const formatDate = (date, locale) =>
  date
    ? new Intl.DateTimeFormat(locale.replace('_', '-'), {
        dateStyle: 'short',
        timeStyle: 'short',
      }).format(new Date(date))
    : '';

// Accesses that let an external AI configure the agents by MCP. Reading is
// always allowed; testing spends the AI limit and publishing reaches customers,
// so both start off.
export const MCP_SECTION_ID = 'external-ai';
export const MCP_DEFAULT_PERMISSIONS = {
  can_save_drafts: true,
  can_write_articles: true,
  can_test: false,
  can_publish: false,
};
export const MCP_PERMISSIONS = Object.keys(MCP_DEFAULT_PERMISSIONS);
