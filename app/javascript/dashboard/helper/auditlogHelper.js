import { SYSTEM_NAMES } from 'dashboard/helper/systems';

const roleMapping = {
  0: 'agent',
  1: 'administrator',
};

const availabilityMapping = {
  0: 'online',
  1: 'offline',
  2: 'busy',
};

const translationKeys = {
  // Reply limit of the AI agents, on the bot tab of the inbox.
  'inbox:update:ai_reply_limit': `AUDIT_LOGS.INBOX.AI_REPLY_LIMIT`,
  // "Digitando…" shown to the customer while the AI answers (same tab).
  'inbox:update:ai_typing_indicator:on': `AUDIT_LOGS.INBOX.AI_TYPING_INDICATOR_ON`,
  'inbox:update:ai_typing_indicator:off': `AUDIT_LOGS.INBOX.AI_TYPING_INDICATOR_OFF`,
  // WhatsApp secret revealed (eye or Copy) on the inbox Configuration tab: only which one, never the value.
  'inbox:secret_revealed:webhook_verify_token': `AUDIT_LOGS.INBOX.SECRET_REVEALED_WEBHOOK_VERIFY_TOKEN`,
  'inbox:secret_revealed:api_key': `AUDIT_LOGS.INBOX.SECRET_REVEALED_API_KEY`,
  'inbox:secret_revealed:app_secret': `AUDIT_LOGS.INBOX.SECRET_REVEALED_APP_SECRET`,
  // Message templates: they have no record of their own, so they are told by the inbox.
  'inbox:template_create': `AUDIT_LOGS.INBOX.TEMPLATE_ADD`,
  'inbox:template_update': `AUDIT_LOGS.INBOX.TEMPLATE_EDIT`,
  'inbox:template_destroy': `AUDIT_LOGS.INBOX.TEMPLATE_DELETE`,
  // Comments of the networks: only where, never what was written.
  'instagramcomment:hide': `AUDIT_LOGS.INSTAGRAM_COMMENT.HIDE`,
  'instagramcomment:unhide': `AUDIT_LOGS.INSTAGRAM_COMMENT.UNHIDE`,
  'instagramcomment:destroy': `AUDIT_LOGS.INSTAGRAM_COMMENT.DELETE`,
  'crmfunnelmember:create': `AUDIT_LOGS.CRM_FUNNEL_MEMBER.ADD`,
  'crmfunnelmember:destroy': `AUDIT_LOGS.CRM_FUNNEL_MEMBER.REMOVE`,
  'crmfunnelinbox:create': `AUDIT_LOGS.CRM_FUNNEL_INBOX.ADD`,
  'crmfunnelinbox:destroy': `AUDIT_LOGS.CRM_FUNNEL_INBOX.REMOVE`,
  'user:sign_in': `AUDIT_LOGS.USER_ACTION.SIGN_IN`,
  'user:sign_out': `AUDIT_LOGS.USER_ACTION.SIGN_OUT`,
  // Older entries of super admins were stored with the STI class name.
  'superadmin:sign_in': `AUDIT_LOGS.USER_ACTION.SIGN_IN`,
  'superadmin:sign_out': `AUDIT_LOGS.USER_ACTION.SIGN_OUT`,
  'accountuser:create': `AUDIT_LOGS.ACCOUNT_USER.ADD`,
  'accountuser:update:self': `AUDIT_LOGS.ACCOUNT_USER.EDIT.SELF`,
  'accountuser:update:other': `AUDIT_LOGS.ACCOUNT_USER.EDIT.OTHER`,
  'accountuser:update:deleted': `AUDIT_LOGS.ACCOUNT_USER.EDIT.DELETED`,
  'accountuser:destroy': `AUDIT_LOGS.ACCOUNT_USER.REMOVE`,
  'inboxmember:create': `AUDIT_LOGS.INBOX_MEMBER.ADD`,
  'inboxmember:destroy': `AUDIT_LOGS.INBOX_MEMBER.REMOVE`,
  // AI agents that answer in an inbox.
  'crmaiagentinbox:create': `AUDIT_LOGS.CRM_AI_AGENT_INBOX.ADD`,
  'crmaiagentinbox:destroy': `AUDIT_LOGS.CRM_AI_AGENT_INBOX.REMOVE`,
  'crmairouterinbox:create': `AUDIT_LOGS.CRM_AI_ROUTER_INBOX.ADD`,
  'crmairouterinbox:destroy': `AUDIT_LOGS.CRM_AI_ROUTER_INBOX.REMOVE`,
  'teammember:create': `AUDIT_LOGS.TEAM_MEMBER.ADD`,
  'teammember:destroy': `AUDIT_LOGS.TEAM_MEMBER.REMOVE`,
  'account:update:bots_private_notes:on': `AUDIT_LOGS.ACCOUNT.BOTS_PRIVATE_NOTES_ON`,
  'account:update:bots_private_notes:off': `AUDIT_LOGS.ACCOUNT.BOTS_PRIVATE_NOTES_OFF`,
  'conversation:destroy': `AUDIT_LOGS.CONVERSATION.DELETE`,
  'conversation:export_pdf': `AUDIT_LOGS.CONVERSATION.EXPORT_PDF`,
  'conversation:export_download': `AUDIT_LOGS.CONVERSATION.EXPORT_DOWNLOAD`,
  'message:destroy': `AUDIT_LOGS.MESSAGE.DELETE`,
  'message:destroy:private': `AUDIT_LOGS.MESSAGE.DELETE_PRIVATE`,
  // Dados de uma pessoa (LGPD): só o número do contato, nunca nome, telefone ou e-mail.
  'contact:person_export': `AUDIT_LOGS.CONTACT.PERSON_EXPORT`,
  'contact:person_export_download': `AUDIT_LOGS.CONTACT.PERSON_EXPORT_DOWNLOAD`,
  // Contato anonimizado (LGPD): por um admin ou pela retenção automática.
  'contact:anonymize': `AUDIT_LOGS.CONTACT.ANONYMIZE`,
  'contact:anonymize:retention': `AUDIT_LOGS.CONTACT.ANONYMIZE_RETENTION`,
  // Two contacts of the same person made one: the one that left.
  'contact:merge': `AUDIT_LOGS.CONTACT.MERGE`,
  // Blacklist: só o número do contato; ':deleted' quando ele já foi apagado.
  'contact:blacklist_add': `AUDIT_LOGS.CONTACT.BLACKLIST_ADD`,
  'contact:blacklist_remove': `AUDIT_LOGS.CONTACT.BLACKLIST_REMOVE`,
  'contact:blacklist_remove:deleted': `AUDIT_LOGS.CONTACT.BLACKLIST_REMOVE_DELETED`,
  // "Bloquear IA": só o número do contato; ':bulk' quando veio da ação em massa.
  'contact:ai_block': `AUDIT_LOGS.CONTACT.AI_BLOCK`,
  'contact:ai_block:bulk': `AUDIT_LOGS.CONTACT.AI_BLOCK_BULK`,
  'contact:ai_unblock': `AUDIT_LOGS.CONTACT.AI_UNBLOCK`,
  'contact:ai_unblock:bulk': `AUDIT_LOGS.CONTACT.AI_UNBLOCK_BULK`,
  'account:lgpd_retention:on': `AUDIT_LOGS.ACCOUNT.LGPD_RETENTION_ON`,
  'account:lgpd_retention:off': `AUDIT_LOGS.ACCOUNT.LGPD_RETENTION_OFF`,
  'account:lgpd_retention:months': `AUDIT_LOGS.ACCOUNT.LGPD_RETENTION_MONTHS`,
  'agentbot:mcp_call': `AUDIT_LOGS.AGENT_BOT.MCP_CALL`,
  'agentbot:mcp_call:failed': `AUDIT_LOGS.AGENT_BOT.MCP_CALL_FAILED`,
  'agentbot:mcp_call:conversation': `AUDIT_LOGS.AGENT_BOT.MCP_CALL_CONVERSATION`,
  'agentbot:mcp_call:conversation:failed': `AUDIT_LOGS.AGENT_BOT.MCP_CALL_CONVERSATION_FAILED`,
  'crmaisetting:create': `AUDIT_LOGS.CRM_AI_SETTING.EDIT`,
  'crmaisetting:update': `AUDIT_LOGS.CRM_AI_SETTING.EDIT`,
  // External AI that configures the AI agents by MCP (Agentes de IA page).
  'crmaimcpaccess:create': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.ADD`,
  'crmaimcpaccess:update': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.EDIT`,
  'crmaimcpaccess:update:revoked': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.REVOKE`,
  'crmaimcpaccess:mcp_call': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.CALL`,
  'crmaimcpaccess:mcp_call:failed': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.CALL_FAILED`,
  'crmaimcpaccess:mcp_call:agent': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.CALL_AGENT`,
  'crmaimcpaccess:mcp_call:agent:failed': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.CALL_AGENT_FAILED`,
  'crmaimcpaccess:mcp_call:article': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.CALL_ARTICLE`,
  'crmaimcpaccess:mcp_call:article:failed': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.CALL_ARTICLE_FAILED`,
  'crmaimcpaccess:mcp_call:inbox': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.CALL_INBOX`,
  'crmaimcpaccess:mcp_call:inbox:failed': `AUDIT_LOGS.CRM_AI_MCP_ACCESS.CALL_INBOX_FAILED`,
  // Chatbots (flows) in the inboxes they answer in.
  'crmchatbotinbox:create': `AUDIT_LOGS.CRM_CHATBOT_INBOX.ADD`,
  'crmchatbotinbox:update': `AUDIT_LOGS.CRM_CHATBOT_INBOX.EDIT`,
  'crmchatbotinbox:destroy': `AUDIT_LOGS.CRM_CHATBOT_INBOX.REMOVE`,
};

// Everything else is told in the same way: "Ana excluiu a etiqueta vip".
const ITEM_KEYS = {
  create: `AUDIT_LOGS.ITEM.ADD`,
  update: `AUDIT_LOGS.ITEM.EDIT`,
  destroy: `AUDIT_LOGS.ITEM.DELETE`,
};
const ITEM_OTHER_KEY = `AUDIT_LOGS.ITEM.OTHER`;
const ITEM_UNKNOWN_KEY = `AUDIT_LOGS.ITEM.UNKNOWN`;

// There is one of each in the account, or their name says nothing: no number
// after them when there is no name.
const WITHOUT_NUMBER = [
  'Account',
  'CrmAiAuditSetting',
  'CrmAiProviderKey',
  'CrmAiTeamAgent',
  'CrmAiTeamSchedule',
  'CrmAiVoiceKey',
  'CrmAiWebSearchKey',
  'CrmCompanyMemory',
  'CrmGoogleConnection',
  'CrmMetaConnection',
  'CrmSendSetting',
  'GoogleBusinessConnection',
  'InstagramCommentAgent',
];
// Said by the contact they are of.
const OF_A_CONTACT = ['CrmContactMemory', 'CrmContactOwner', 'Note'];

// 'Integrations::Hook' => 'INTEGRATIONS_HOOK'
const constantCase = value =>
  value
    .replace(/::/g, '_')
    .replace(/([a-z0-9])([A-Z])/g, '$1_$2')
    .toUpperCase();

// The text for the kind of record: AUDIT_LOGS.ITEMS.<TYPE>, "a etiqueta".
export const itemKey = type => `AUDIT_LOGS.ITEMS.${constantCase(type)}`;
export { ITEM_UNKNOWN_KEY };

// Rows that take something out of the account.
export const isDeletion = ({ action }) =>
  ['destroy', 'merge', 'anonymize', 'template_destroy'].includes(action);

function extractAttrChange(attrChange) {
  if (Array.isArray(attrChange)) {
    return attrChange[attrChange.length - 1];
  }
  return attrChange;
}

// A role of the account in the values of an agent change: 'custom_role:12'.
const CUSTOM_ROLE_PREFIX = 'custom_role:';

// The role after the change: one of the account, or the fixed ones.
const changedRole = ({ role, custom_role_id: customRoleId }) => {
  const newCustomRole = extractAttrChange(customRoleId);
  if (newCustomRole) return `${CUSTOM_ROLE_PREFIX}${newCustomRole}`;
  if (role?.length) return roleMapping[extractAttrChange(role)];
  return customRoleId?.length ? 'agent' : null;
};

// The systems a person opens, in the values of an agent change:
// 'systems:chat+social'.
const SYSTEMS_PREFIX = 'systems:';

// The list after the change ([before, after]), or null when it did not change.
const changedSystems = ({ systems }) => {
  const after = Array.isArray(systems) ? systems[systems.length - 1] : null;
  return Array.isArray(after) ? after : null;
};

export function extractChangedAccountUserValues(auditedChanges) {
  let changes = [];
  let values = [];

  // Check roles
  const role = changedRole(auditedChanges);
  if (role) {
    changes.push('role');
    values.push(role);
  }

  // Check availability
  if (auditedChanges.availability && auditedChanges.availability.length) {
    changes.push('availability');
    values.push(
      availabilityMapping[extractAttrChange(auditedChanges.availability)]
    );
  }

  // Check systems
  const systems = changedSystems(auditedChanges);
  if (systems) {
    changes.push('systems');
    values.push(`${SYSTEMS_PREFIX}${systems.join('+')}`);
  }

  return { changes, values };
}

// Someone with no name to show: 'system' (no author) or 'removed' (a user who
// no longer exists).
const defaultActorLabel = (kind, userId) =>
  kind === 'system' ? 'System' : userId;

// The name comes with the row; the agents of the account are for the changes
// that mention a person in another way.
function getAgentName(
  userId,
  agentList,
  actorLabel = defaultActorLabel,
  knownName = null
) {
  if (userId === null || userId === undefined) {
    return actorLabel('system', userId);
  }

  return (
    knownName ||
    (agentList || []).find(agent => agent.id === userId)?.name ||
    actorLabel('removed', userId)
  );
}

// The name of what a row mentions, or its number.
const nameOr = (name, id) => name || (id ? `#${id}` : '');

function handleAccountUserCreate(
  auditLogItem,
  translationPayload,
  agentList,
  actorLabel
) {
  translationPayload.invitee = getAgentName(
    auditLogItem.audited_changes.user_id,
    agentList,
    actorLabel,
    auditLogItem.names?.user_id
  );

  const { role: roleKey, custom_role_id: customRoleId } =
    auditLogItem.audited_changes;
  translationPayload.role = customRoleId
    ? `${CUSTOM_ROLE_PREFIX}${customRoleId}`
    : roleMapping[roleKey] || 'unknown'; // 'unknown' as a fallback in case an unrecognized key is provided

  return translationPayload;
}

function handleAccountUserUpdate(
  auditLogItem,
  translationPayload,
  agentList,
  actorLabel
) {
  if (auditLogItem.user_id !== auditLogItem.auditable?.user_id) {
    translationPayload.user = getAgentName(
      auditLogItem.auditable?.user_id,
      agentList,
      actorLabel
    );
  }

  const accountUserChanges = extractChangedAccountUserValues(
    auditLogItem.audited_changes
  );
  if (accountUserChanges) {
    translationPayload.attributes = accountUserChanges.changes;
    translationPayload.values = accountUserChanges.values;
  }
  return translationPayload;
}

function setUserInPayload(
  auditLogItem,
  translationPayload,
  agentList,
  actorLabel
) {
  const userIdChange = extractAttrChange(auditLogItem.audited_changes.user_id);
  if (userIdChange) {
    translationPayload.user = getAgentName(
      userIdChange,
      agentList,
      actorLabel,
      auditLogItem.names?.user_id
    );
  }
  return translationPayload;
}

function handleInboxTeamMember(
  auditLogItem,
  translationPayload,
  agentList,
  actorLabel
) {
  if (auditLogItem.audited_changes) {
    translationPayload = setUserInPayload(
      auditLogItem,
      translationPayload,
      agentList,
      actorLabel
    );
  }
  return translationPayload;
}

function handleAccountUser(
  auditLogItem,
  translationPayload,
  agentList,
  action,
  actorLabel
) {
  if (action === 'create') {
    return handleAccountUserCreate(
      auditLogItem,
      translationPayload,
      agentList,
      actorLabel
    );
  }

  if (action === 'update') {
    return handleAccountUserUpdate(
      auditLogItem,
      translationPayload,
      agentList,
      actorLabel
    );
  }

  // Agent removed from the account: the record is gone, its user_id stays in the changes.
  if (action === 'destroy' && auditLogItem.audited_changes) {
    return setUserInPayload(
      auditLogItem,
      translationPayload,
      agentList,
      actorLabel
    );
  }

  return translationPayload;
}

// Access of an external AI: who created, changed or revoked it, and what the AI
// did with it. The changes of an update have only what changed, so no name.
const mcpAccessPayload = ({ auditable_id: id, audited_changes: changes }) => ({
  accessName:
    changes?.access_name || extractAttrChange(changes?.name) || `#${id}`,
  tool: changes?.tool,
  aiAgentName: changes?.agent_name,
  articleId: changes?.article_id,
  inboxName: changes?.inbox_name,
  from: changes?.reply_limit?.[0],
  to: changes?.reply_limit?.[1],
});

const mcpAccessSuffix = (action, changes) => {
  if (action === 'update') return changes.revoked_at ? ':revoked' : '';
  if (action !== 'mcp_call') return '';
  let target = '';
  if (changes.agent_name) target = ':agent';
  else if (changes.article_id) target = ':article';
  else if (changes.inbox_name) target = ':inbox';
  return `${target}${changes.ok === false ? ':failed' : ''}`;
};

// Only the reply limit of the AI agents changed: { ai_reply_limit: [20, 15] }.
const isReplyLimitChange = (auditableType, action, changes) =>
  auditableType === 'inbox' &&
  action === 'update' &&
  Array.isArray(changes?.ai_reply_limit);

// Option "Mostrar \"digitando…\" ao cliente": { ai_typing_indicator: [false, true] }.
const isTypingIndicatorChange = (auditableType, action, changes) =>
  auditableType === 'inbox' &&
  action === 'update' &&
  Array.isArray(changes?.ai_typing_indicator);

// Automatic retention (LGPD): { enabled: [before, after], months: [before, after] }.
const lgpdRetentionSuffix = changes => {
  if (Array.isArray(changes?.enabled)) {
    return changes.enabled[1] ? ':on' : ':off';
  }
  return ':months';
};

// The names of what the changes mention. An update has only what changed.
const mentionsPayload = ({ audited_changes: changes, names = {} }) => {
  const mention = key => nameOr(names[key], extractAttrChange(changes?.[key]));
  return {
    // The languages without the names yet say only the numbers.
    inbox_id: extractAttrChange(changes?.inbox_id),
    team_id: extractAttrChange(changes?.team_id),
    inboxName: mention('inbox_id'),
    teamName: mention('team_id'),
    funnelName: mention('funnel_id'),
    templateName: changes?.template_name || '',
    aiAgentName: mention('crm_ai_agent_id'),
    aiRouterName: mention('crm_ai_router_id'),
    chatbotName: mention('chatbot_id'),
  };
};

// How the record of the row is called.
const recordName = ({
  auditable_id: id,
  auditable_type: type,
  audited_changes: changes,
  names,
}) => {
  if (names?.record) return names.record;
  if (WITHOUT_NUMBER.includes(type)) return '';
  if (OF_A_CONTACT.includes(type)) {
    return nameOr(names?.contact_id, changes?.contact_id);
  }
  return nameOr(null, changes?.display_id || id);
};

// actorLabel(kind, userId): the name shown for 'system' or for a 'removed'
// user; the page passes the translated labels.
export function generateTranslationPayload(
  auditLogItem,
  agentList,
  actorLabel = defaultActorLabel
) {
  let translationPayload = {
    agentName: getAgentName(
      auditLogItem.user_id,
      agentList,
      actorLabel,
      auditLogItem.user_name
    ),
    id: auditLogItem.auditable_id,
    name: recordName(auditLogItem),
    ...mentionsPayload(auditLogItem),
  };

  const auditableType = auditLogItem.auditable_type.toLowerCase();
  const action = auditLogItem.action.toLowerCase();

  const isConversationExport =
    auditableType === 'conversation' && action.startsWith('export_');
  if (
    (auditableType === 'conversation' && action === 'destroy') ||
    isConversationExport
  ) {
    translationPayload.id =
      auditLogItem.audited_changes?.display_id || auditLogItem.auditable_id;
  }

  // Exportar conversa (PDF) ou dados da pessoa: pedido e download, com o número da exportação.
  if (isConversationExport || action.startsWith('person_export')) {
    translationPayload.exportId = auditLogItem.audited_changes?.export_id;
  }

  if (auditableType === 'account' && action === 'lgpd_retention') {
    translationPayload.months = extractAttrChange(
      auditLogItem.audited_changes?.months
    );
  }

  if (auditableType === 'message' && action === 'destroy') {
    translationPayload.conversationId =
      auditLogItem.audited_changes?.display_id;
  }

  // Chamada do servidor MCP: o autor é o robô, não um agente.
  if (auditableType === 'agentbot' && action === 'mcp_call') {
    const changes = auditLogItem.audited_changes || {};
    translationPayload.botName =
      changes.bot_name || `#${auditLogItem.auditable_id}`;
    translationPayload.tool = changes.tool;
    translationPayload.conversationId = changes.conversation_id;
  }

  if (auditableType === 'crmaimcpaccess') {
    Object.assign(translationPayload, mcpAccessPayload(auditLogItem));
  }

  const changes = auditLogItem.audited_changes;
  if (isReplyLimitChange(auditableType, action, changes)) {
    [translationPayload.from, translationPayload.to] = changes.ai_reply_limit;
  }

  if (auditableType === 'accountuser') {
    translationPayload = handleAccountUser(
      auditLogItem,
      translationPayload,
      agentList,
      action,
      actorLabel
    );
  }

  if (
    ['inboxmember', 'teammember', 'crmfunnelmember'].includes(auditableType)
  ) {
    translationPayload = handleInboxTeamMember(
      auditLogItem,
      translationPayload,
      agentList,
      actorLabel
    );
  }

  return translationPayload;
}

function getAccountUserUpdateSuffix(auditLogItem) {
  if (auditLogItem.auditable === null) {
    // If the user is deleted, we don't need to check if the user is the same as the auditLogItem.user_id
    // Else we can use the deleted translation key
    // It doesn't need the agent name
    return ':deleted';
  }
  return auditLogItem.user_id === auditLogItem.auditable.user_id
    ? ':self'
    : ':other';
}

export const generateLogActionKey = auditLogItem => {
  const auditableType = auditLogItem.auditable_type.toLowerCase();
  const action = auditLogItem.action.toLowerCase();
  let logActionKey = `${auditableType}:${action}`;

  if (auditableType === 'accountuser' && action === 'update') {
    logActionKey += getAccountUserUpdateSuffix(auditLogItem);
  }

  // Option "External bots can read private notes" (Settings > Bots).
  const botsPrivateNotes =
    auditLogItem.audited_changes?.bots_read_private_notes;
  if (auditableType === 'account' && action === 'update' && botsPrivateNotes) {
    const enabled = extractAttrChange(botsPrivateNotes) !== false;
    logActionKey += `:bots_private_notes:${enabled ? 'on' : 'off'}`;
  }

  if (isReplyLimitChange(auditableType, action, auditLogItem.audited_changes)) {
    logActionKey += ':ai_reply_limit';
  } else if (
    isTypingIndicatorChange(auditableType, action, auditLogItem.audited_changes)
  ) {
    const enabled = auditLogItem.audited_changes.ai_typing_indicator[1];
    logActionKey += `:ai_typing_indicator:${enabled ? 'on' : 'off'}`;
  }

  if (auditableType === 'inbox' && action === 'secret_revealed') {
    logActionKey += `:${auditLogItem.audited_changes?.field}`;
  }

  if (
    auditableType === 'message' &&
    action === 'destroy' &&
    auditLogItem.audited_changes?.private
  ) {
    logActionKey += ':private';
  }

  if (action === 'blacklist_remove' && !auditLogItem.auditable_id) {
    logActionKey += ':deleted';
  }

  if (
    auditableType === 'contact' &&
    ['ai_block', 'ai_unblock'].includes(action) &&
    auditLogItem.audited_changes?.source === 'bulk'
  ) {
    logActionKey += ':bulk';
  }

  if (auditableType === 'contact' && action === 'anonymize') {
    if (auditLogItem.audited_changes?.source === 'retention') {
      logActionKey += ':retention';
    }
  }

  if (auditableType === 'account' && action === 'lgpd_retention') {
    logActionKey += lgpdRetentionSuffix(auditLogItem.audited_changes);
  }

  if (auditableType === 'agentbot' && action === 'mcp_call') {
    const changes = auditLogItem.audited_changes || {};
    if (changes.conversation_id) logActionKey += ':conversation';
    if (changes.ok === false) logActionKey += ':failed';
  }

  if (auditableType === 'crmaimcpaccess') {
    logActionKey += mcpAccessSuffix(action, auditLogItem.audited_changes || {});
  }

  return (
    translationKeys[logActionKey] ||
    translationKeys[`${auditableType}:${action}`] ||
    ITEM_KEYS[action] ||
    ITEM_OTHER_KEY
  );
};

// What changed in a record, by the names of its columns, for the rows whose
// text does not say it.
export const changedFields = auditLogItem => {
  const { action, audited_changes: changes } = auditLogItem;
  if (action !== 'update' || !changes) return [];
  if (generateLogActionKey(auditLogItem) !== ITEM_KEYS.update) return [];
  return changes.fields || Object.keys(changes);
};

export const EVENT_TYPE_GROUPS = [
  { key: 'ACCESS', types: [{ value: 'User', key: 'SIGN_IN_OUT' }] },
  {
    key: 'AGENTS_TEAMS',
    types: [
      { value: 'AccountUser', key: 'AGENTS' },
      { value: 'CustomRole', key: 'CUSTOM_ROLES' },
      { value: 'Team', key: 'TEAMS' },
      { value: 'TeamMember', key: 'TEAM_MEMBERS' },
      { value: 'InboxMember', key: 'INBOX_MEMBERS' },
    ],
  },
  {
    key: 'CONVERSATIONS',
    types: [
      { value: 'Conversation', key: 'CONVERSATION_DELETIONS' },
      { value: 'Message', key: 'MESSAGE_DELETIONS' },
      { value: 'Contact', key: 'CONTACTS' },
      { value: 'Label', key: 'LABELS' },
      { value: 'CannedResponse', key: 'CANNED_RESPONSES' },
    ],
  },
  {
    key: 'AI',
    types: [
      { value: 'CrmAiAgent', key: 'AI_AGENTS' },
      { value: 'CrmAiAgentInbox', key: 'AI_AGENT_INBOXES' },
      { value: 'CrmAiRouterInbox', key: 'AI_ROUTER_INBOXES' },
      { value: 'CrmKnowledgeItem', key: 'KNOWLEDGE' },
      { value: 'CrmAiTool', key: 'AI_TOOLS' },
      { value: 'CrmAiSetting', key: 'AI_BUDGET' },
      { value: 'CrmAiProviderKey', key: 'AI_KEYS' },
      { value: 'CrmAiMcpAccess', key: 'EXTERNAL_AI' },
      { value: 'CrmChatbot', key: 'CHATBOTS' },
      { value: 'CrmChatbotInbox', key: 'CHATBOT_INBOXES' },
      { value: 'AgentBot', key: 'MCP_CALLS' },
    ],
  },
  {
    key: 'SALES',
    types: [
      { value: 'CrmFunnel', key: 'FUNNELS' },
      { value: 'CrmGoal', key: 'CRM_GOALS' },
      { value: 'CrmCampaign', key: 'CAMPAIGNS' },
      { value: 'SocialPublication', key: 'SOCIAL' },
    ],
  },
  {
    key: 'CONFIGURATION',
    types: [
      { value: 'Account', key: 'ACCOUNT' },
      { value: 'Inbox', key: 'INBOXES' },
      { value: 'AutomationRule', key: 'AUTOMATION_RULES' },
      { value: 'Macro', key: 'MACROS' },
      { value: 'Integrations::Hook', key: 'INTEGRATIONS' },
      { value: 'Webhook', key: 'WEBHOOKS' },
      { value: 'Portal', key: 'HELP_CENTER' },
    ],
  },
  // Every event type without a filter of its own (the API sends them for Other).
  { key: 'OTHER', types: [{ value: 'Other', key: 'OTHER' }] },
];

// Role, availability and attribute names of an agent change, said in the
// language of the page ("administrator" was shown in English in pt-BR).
// translate(key) returns the text of AUDIT_LOGS.ACCOUNT_USER_VALUES.<key>;
// roleName(id), the name of a role of the account.
const ACCOUNT_USER_WORDS = [
  'agent',
  'administrator',
  'online',
  'offline',
  'busy',
  'role',
  'availability',
  'systems',
  'unknown',
];

export const localizeAccountUserPayload = (
  payload,
  translate,
  roleName = id => `#${id}`
) => {
  const word = value => {
    if (String(value).startsWith(CUSTOM_ROLE_PREFIX)) {
      return roleName(Number(value.slice(CUSTOM_ROLE_PREFIX.length)));
    }
    if (String(value).startsWith(SYSTEMS_PREFIX)) {
      // "Chat + Social media": the comma already separates the values.
      return value
        .slice(SYSTEMS_PREFIX.length)
        .split('+')
        .filter(Boolean)
        .map(name => (SYSTEM_NAMES.includes(name) ? translate(name) : name))
        .join(' + ');
    }
    return ACCOUNT_USER_WORDS.includes(value) ? translate(value) : value;
  };
  const words = value => (Array.isArray(value) ? value.map(word) : value);
  const result = { ...payload };
  if (result.role !== undefined) result.role = word(result.role);
  if (result.attributes !== undefined) {
    result.attributes = words(result.attributes);
  }
  if (result.values !== undefined) result.values = words(result.values);
  return result;
};
