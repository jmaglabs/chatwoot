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
  'automationrule:create': `AUDIT_LOGS.AUTOMATION_RULE.ADD`,
  'automationrule:update': `AUDIT_LOGS.AUTOMATION_RULE.EDIT`,
  'automationrule:destroy': `AUDIT_LOGS.AUTOMATION_RULE.DELETE`,
  'webhook:create': `AUDIT_LOGS.WEBHOOK.ADD`,
  'webhook:update': `AUDIT_LOGS.WEBHOOK.EDIT`,
  'webhook:destroy': `AUDIT_LOGS.WEBHOOK.DELETE`,
  'inbox:create': `AUDIT_LOGS.INBOX.ADD`,
  'inbox:update': `AUDIT_LOGS.INBOX.EDIT`,
  // Reply limit of the AI agents, on the bot tab of the inbox.
  'inbox:update:ai_reply_limit': `AUDIT_LOGS.INBOX.AI_REPLY_LIMIT`,
  // "Digitando…" shown to the customer while the AI answers (same tab).
  'inbox:update:ai_typing_indicator:on': `AUDIT_LOGS.INBOX.AI_TYPING_INDICATOR_ON`,
  'inbox:update:ai_typing_indicator:off': `AUDIT_LOGS.INBOX.AI_TYPING_INDICATOR_OFF`,
  'inbox:destroy': `AUDIT_LOGS.INBOX.DELETE`,
  // WhatsApp secret revealed (eye or Copy) on the inbox Configuration tab: only which one, never the value.
  'inbox:secret_revealed:webhook_verify_token': `AUDIT_LOGS.INBOX.SECRET_REVEALED_WEBHOOK_VERIFY_TOKEN`,
  'inbox:secret_revealed:api_key': `AUDIT_LOGS.INBOX.SECRET_REVEALED_API_KEY`,
  'inbox:secret_revealed:app_secret': `AUDIT_LOGS.INBOX.SECRET_REVEALED_APP_SECRET`,
  'user:sign_in': `AUDIT_LOGS.USER_ACTION.SIGN_IN`,
  'user:sign_out': `AUDIT_LOGS.USER_ACTION.SIGN_OUT`,
  // Older entries of super admins were stored with the STI class name.
  'superadmin:sign_in': `AUDIT_LOGS.USER_ACTION.SIGN_IN`,
  'superadmin:sign_out': `AUDIT_LOGS.USER_ACTION.SIGN_OUT`,
  'team:create': `AUDIT_LOGS.TEAM.ADD`,
  'team:update': `AUDIT_LOGS.TEAM.EDIT`,
  'team:destroy': `AUDIT_LOGS.TEAM.DELETE`,
  'macro:create': `AUDIT_LOGS.MACRO.ADD`,
  'macro:update': `AUDIT_LOGS.MACRO.EDIT`,
  'macro:destroy': `AUDIT_LOGS.MACRO.DELETE`,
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
  'account:create': `AUDIT_LOGS.ACCOUNT.ADD`,
  'account:update': `AUDIT_LOGS.ACCOUNT.EDIT`,
  'account:update:bots_private_notes:on': `AUDIT_LOGS.ACCOUNT.BOTS_PRIVATE_NOTES_ON`,
  'account:update:bots_private_notes:off': `AUDIT_LOGS.ACCOUNT.BOTS_PRIVATE_NOTES_OFF`,
  'account:update:modules:on': `AUDIT_LOGS.ACCOUNT.MODULES_ON`,
  'account:update:modules:off': `AUDIT_LOGS.ACCOUNT.MODULES_OFF`,
  'account:update:modules:both': `AUDIT_LOGS.ACCOUNT.MODULES_BOTH`,
  'conversation:destroy': `AUDIT_LOGS.CONVERSATION.DELETE`,
  'conversation:export_pdf': `AUDIT_LOGS.CONVERSATION.EXPORT_PDF`,
  'conversation:export_download': `AUDIT_LOGS.CONVERSATION.EXPORT_DOWNLOAD`,
  'message:destroy': `AUDIT_LOGS.MESSAGE.DELETE`,
  // Dados de uma pessoa (LGPD): só o número do contato, nunca nome, telefone ou e-mail.
  'contact:person_export': `AUDIT_LOGS.CONTACT.PERSON_EXPORT`,
  'contact:person_export_download': `AUDIT_LOGS.CONTACT.PERSON_EXPORT_DOWNLOAD`,
  // Contato anonimizado (LGPD): por um admin ou pela retenção automática.
  'contact:anonymize': `AUDIT_LOGS.CONTACT.ANONYMIZE`,
  'contact:anonymize:retention': `AUDIT_LOGS.CONTACT.ANONYMIZE_RETENTION`,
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
  // Orçamento da IA: definido no Super Admin, por quem não é agente da conta.
  'crmaisetting:create': `AUDIT_LOGS.CRM_AI_SETTING.EDIT`,
  'crmaisetting:update': `AUDIT_LOGS.CRM_AI_SETTING.EDIT`,
  'crmaiproviderkey:create': `AUDIT_LOGS.CRM_AI_PROVIDER_KEY.ADD`,
  'crmaiproviderkey:update': `AUDIT_LOGS.CRM_AI_PROVIDER_KEY.EDIT`,
  'crmaiproviderkey:destroy': `AUDIT_LOGS.CRM_AI_PROVIDER_KEY.DELETE`,
  'crmaisetting:create:platform': `AUDIT_LOGS.CRM_AI_SETTING.EDIT_BY_PLATFORM`,
  'crmaisetting:update:platform': `AUDIT_LOGS.CRM_AI_SETTING.EDIT_BY_PLATFORM`,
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
  // CRM > Metas: who created, changed or deleted a sales goal.
  'crmgoal:create': `AUDIT_LOGS.CRM_GOAL.ADD`,
  'crmgoal:update': `AUDIT_LOGS.CRM_GOAL.EDIT`,
  'crmgoal:destroy': `AUDIT_LOGS.CRM_GOAL.DELETE`,
  // Chatbots (flows) and the inboxes they answer in.
  'crmchatbot:create': `AUDIT_LOGS.CRM_CHATBOT.ADD`,
  'crmchatbot:update': `AUDIT_LOGS.CRM_CHATBOT.EDIT`,
  'crmchatbot:destroy': `AUDIT_LOGS.CRM_CHATBOT.DELETE`,
  'crmchatbotinbox:create': `AUDIT_LOGS.CRM_CHATBOT_INBOX.ADD`,
  'crmchatbotinbox:update': `AUDIT_LOGS.CRM_CHATBOT_INBOX.EDIT`,
  'crmchatbotinbox:destroy': `AUDIT_LOGS.CRM_CHATBOT_INBOX.REMOVE`,
  // Tools the AI agents can call (never the URL or the secret on screen).
  'crmaitool:create': `AUDIT_LOGS.CRM_AI_TOOL.ADD`,
  'crmaitool:update': `AUDIT_LOGS.CRM_AI_TOOL.EDIT`,
  'crmaitool:destroy': `AUDIT_LOGS.CRM_AI_TOOL.DELETE`,
  // Roles the account creates for its team (Configurações > Funções).
  'customrole:create': `AUDIT_LOGS.CUSTOM_ROLE.ADD`,
  'customrole:update': `AUDIT_LOGS.CUSTOM_ROLE.EDIT`,
  'customrole:destroy': `AUDIT_LOGS.CUSTOM_ROLE.DELETE`,
};

// Any other event still says who did what, so no line is ever blank.
const GENERIC_KEYS = {
  create: `AUDIT_LOGS.GENERIC.ADD`,
  update: `AUDIT_LOGS.GENERIC.EDIT`,
  destroy: `AUDIT_LOGS.GENERIC.DELETE`,
};
const GENERIC_OTHER_KEY = `AUDIT_LOGS.GENERIC.OTHER`;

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

  return { changes, values };
}

// Who made a change that is not an agent of the account: kind is 'system'
// (no author), 'super_admin' or 'removed' (a user no longer in the account).
const defaultActorLabel = (kind, userId) =>
  ({ system: 'System', super_admin: 'Super Admin' })[kind] ?? userId;

function getAgentName(
  userId,
  agentList,
  actorLabel = defaultActorLabel,
  userKind = null
) {
  if (userId === null || userId === undefined) {
    return actorLabel('system', userId);
  }

  const agentName = (agentList || []).find(agent => agent.id === userId)?.name;
  if (agentName) return agentName;

  return actorLabel(
    userKind === 'super_admin' ? 'super_admin' : 'removed',
    userId
  );
}

function handleAccountUserCreate(
  auditLogItem,
  translationPayload,
  agentList,
  actorLabel
) {
  translationPayload.invitee = getAgentName(
    auditLogItem.audited_changes.user_id,
    agentList,
    actorLabel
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
    translationPayload.user = getAgentName(userIdChange, agentList, actorLabel);
  }
  return translationPayload;
}

function setTeamIdInPayload(auditLogItem, translationPayload) {
  if (auditLogItem.audited_changes.team_id) {
    translationPayload.team_id = auditLogItem.audited_changes.team_id;
  }
  return translationPayload;
}

function setInboxIdInPayload(auditLogItem, translationPayload) {
  if (auditLogItem.audited_changes.inbox_id) {
    translationPayload.inbox_id = auditLogItem.audited_changes.inbox_id;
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
    translationPayload = setTeamIdInPayload(auditLogItem, translationPayload);
    translationPayload = setInboxIdInPayload(auditLogItem, translationPayload);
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

// Account modules switched in Super Admin (AuditLogs::Recorder.account_modules):
// audited_changes { modules: [before, after], enabled, disabled, super_admin }.
const isAccountModulesChange = (auditableType, action, changes) =>
  auditableType === 'account' &&
  action === 'update' &&
  Array.isArray(changes?.modules);

const modulesSuffix = ({ enabled = [], disabled = [] }) => {
  if (enabled.length && disabled.length) return ':modules:both';
  return disabled.length ? ':modules:off' : ':modules:on';
};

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

// actorLabel(kind, userId): the name shown for 'system', 'super_admin' or a
// 'removed' user; the page passes the translated labels.
export function generateTranslationPayload(
  auditLogItem,
  agentList,
  moduleName = name => name,
  actorLabel = defaultActorLabel
) {
  let translationPayload = {
    agentName: getAgentName(
      auditLogItem.user_id,
      agentList,
      actorLabel,
      auditLogItem.user_kind
    ),
    id: auditLogItem.auditable_id,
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
  if (isAccountModulesChange(auditableType, action, changes)) {
    if (changes.super_admin) translationPayload.agentName = changes.super_admin;
    const names = list => (list || []).map(moduleName).join(', ');
    translationPayload.enabled = names(changes.enabled);
    translationPayload.disabled = names(changes.disabled);
  }

  if (isReplyLimitChange(auditableType, action, changes)) {
    [translationPayload.from, translationPayload.to] = changes.ai_reply_limit;
  }

  if (auditableType === 'crmaiagentinbox') {
    translationPayload.aiAgentId = changes?.crm_ai_agent_id;
    translationPayload.inboxId = changes?.inbox_id;
  }

  if (auditableType === 'crmairouterinbox') {
    translationPayload.aiRouterId = changes?.crm_ai_router_id;
    translationPayload.inboxId = changes?.inbox_id;
  }

  // Chatbots, roles and AI tools: the name, never the URL or the secret of a tool.
  if (['crmchatbot', 'crmaitool', 'customrole'].includes(auditableType)) {
    translationPayload.name =
      extractAttrChange(changes?.name) || `#${auditLogItem.auditable_id}`;
  }

  if (auditableType === 'crmchatbotinbox') {
    translationPayload.chatbotId = extractAttrChange(changes?.chatbot_id);
    translationPayload.inboxId = extractAttrChange(changes?.inbox_id);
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

  if (auditableType === 'inboxmember' || auditableType === 'teammember') {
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

// The AI budget used to be changed in Super Admin: in those old entries the
// author is not an agent of the account, so it is the platform administrator.
// Today the account admin changes the AI settings (key, model, limit).
const isPlatformAuthor = (auditLogItem, agentList) =>
  Array.isArray(agentList) &&
  auditLogItem.user_id !== null &&
  auditLogItem.user_id !== undefined &&
  !agentList.some(agent => agent.id === auditLogItem.user_id);

export const generateLogActionKey = (auditLogItem, agentList) => {
  const auditableType = auditLogItem.auditable_type.toLowerCase();
  const action = auditLogItem.action.toLowerCase();
  let logActionKey = `${auditableType}:${action}`;

  if (
    auditableType === 'crmaisetting' &&
    isPlatformAuthor(auditLogItem, agentList)
  ) {
    logActionKey += ':platform';
  }

  if (auditableType === 'accountuser' && action === 'update') {
    logActionKey += getAccountUserUpdateSuffix(auditLogItem);
  }

  // Option "External bots can read private notes" (Settings > Bots).
  const botsPrivateNotes =
    auditLogItem.audited_changes?.bots_read_private_notes;
  if (auditableType === 'account' && action === 'update' && botsPrivateNotes) {
    const enabled = extractAttrChange(botsPrivateNotes) !== false;
    logActionKey += `:bots_private_notes:${enabled ? 'on' : 'off'}`;
  } else if (
    isAccountModulesChange(auditableType, action, auditLogItem.audited_changes)
  ) {
    logActionKey += modulesSuffix(auditLogItem.audited_changes);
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
    GENERIC_KEYS[action] ||
    GENERIC_OTHER_KEY
  );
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
    key: 'CONFIGURATION',
    types: [
      { value: 'Account', key: 'ACCOUNT' },
      { value: 'Inbox', key: 'INBOXES' },
      { value: 'Webhook', key: 'WEBHOOKS' },
      { value: 'AutomationRule', key: 'AUTOMATION_RULES' },
      { value: 'Macro', key: 'MACROS' },
      { value: 'AgentBot', key: 'MCP_CALLS' },
      { value: 'CrmAiAgentInbox', key: 'AI_AGENT_INBOXES' },
      { value: 'CrmAiRouterInbox', key: 'AI_ROUTER_INBOXES' },
      { value: 'CrmAiSetting', key: 'AI_BUDGET' },
      { value: 'CrmAiProviderKey', key: 'AI_KEYS' },
      { value: 'CrmAiMcpAccess', key: 'EXTERNAL_AI' },
      { value: 'CrmGoal', key: 'CRM_GOALS' },
      { value: 'CrmChatbot', key: 'CHATBOTS' },
      { value: 'CrmChatbotInbox', key: 'CHATBOT_INBOXES' },
      { value: 'CrmAiTool', key: 'AI_TOOLS' },
    ],
  },
  {
    key: 'CONVERSATIONS',
    types: [
      { value: 'Conversation', key: 'CONVERSATION_DELETIONS' },
      { value: 'Message', key: 'MESSAGE_DELETIONS' },
      { value: 'Contact', key: 'PERSON_EXPORTS' },
    ],
  },
  // Every event type without a filter of its own (the API sends them for Other).
  { key: 'OTHER', types: [{ value: 'Other', key: 'OTHER' }] },
];

const SUPPORTED_TYPES = EVENT_TYPE_GROUPS.flatMap(({ types }) =>
  types.map(({ value }) => value)
);
const SORT_ORDERS = ['asc', 'desc'];

export const auditLogFiltersFromQuery = (query = {}) => {
  const filters = { page: Number(query.page) || 1 };

  if (query.q) filters.q = query.q;
  if (SUPPORTED_TYPES.includes(query.type)) filters.types = [query.type];
  if (SORT_ORDERS.includes(query.sort)) filters.sort = query.sort;

  const since = Number(query.since);
  const until = Number(query.until);
  if (since > 0 && until > 0) {
    filters.since = since;
    filters.until = until;
  }

  return filters;
};

export const buildAuditLogRouteQuery = (query = {}) =>
  Object.fromEntries(
    Object.entries(query).filter(
      ([, value]) => value !== undefined && value !== ''
    )
  );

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

const AUDIT_TIME_FORMAT = new Intl.DateTimeFormat('pt-BR', {
  timeZone: 'America/Sao_Paulo',
  day: '2-digit',
  month: '2-digit',
  year: 'numeric',
  hour: '2-digit',
  minute: '2-digit',
  hourCycle: 'h23',
});

// When an event happened, as dd/mm/aaaa hh:mm in Brasília time (the header
// says so), whatever the language or the zone of the browser.
export const formatAuditLogTime = unixSeconds =>
  AUDIT_TIME_FORMAT.format(new Date(Number(unixSeconds) * 1000)).replace(
    ',',
    ''
  );
