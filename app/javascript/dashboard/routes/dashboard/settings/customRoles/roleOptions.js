import {
  AGENT_PERMISSIONS,
  CONVERSATION_PERMISSIONS,
} from 'dashboard/constants/permissions';

// What a role can hold (CustomRole::PERMISSIONS on the server), by area of the form.
// Of the conversation levels, a role has exactly one.
export const CONVERSATION_LEVELS = CONVERSATION_PERMISSIONS;
// The day-to-day of the team (the Supervisor template holds all of it).
const ATTENDANCE_GROUPS = [
  {
    key: 'CONVERSATIONS',
    actions: [
      'conversation_reply',
      'conversation_assign',
      'conversation_update',
      'attendance_view',
      'webmail_view',
      'conversation_export',
      'conversation_delete',
    ],
  },
  { key: 'CALLS', actions: ['call_view', 'call_make', 'call_recording'] },
  {
    key: 'CONTACTS',
    actions: [
      'contact_view',
      'contact_edit',
      'contact_import',
      'contact_export',
      'contact_delete',
    ],
  },
  {
    key: 'CRM',
    actions: ['crm_view', 'crm_edit', 'crm_delete', 'crm_all_funnels'],
  },
  { key: 'REPORTS', actions: ['report_manage'] },
];
// Areas the fixed Agent role does not manage (CustomRole::MANAGE_PERMISSIONS).
// People, inboxes, integrations, roles, the AI settings and the account
// settings stay with administrators.
export const ACTION_GROUPS = [
  ...ATTENDANCE_GROUPS,
  { key: 'CAMPAIGNS', actions: ['campaign_manage', 'template_manage'] },
  { key: 'SOCIAL', actions: ['social_manage'] },
  { key: 'KNOWLEDGE', actions: ['knowledge_base_manage'] },
  { key: 'AI', actions: ['ai_agent_manage'] },
  {
    key: 'SETTINGS',
    actions: [
      'team_manage',
      'label_manage',
      'custom_attribute_manage',
      'automation_manage',
    ],
  },
];
// Only for who sees the area (CustomRole::NEEDS on the server).
const NEEDS = {
  contact_import: 'contact_view',
  contact_export: 'contact_view',
  contact_delete: 'contact_view',
  crm_edit: 'crm_view',
  crm_delete: 'crm_view',
  crm_all_funnels: 'crm_view',
  campaign_manage: 'contact_view',
  // Automations run on every conversation: only for who sees all of them.
  automation_manage: 'conversation_manage',
};

export const NAME_LIMIT = 60;
export const DESCRIPTION_LIMIT = 200;

export const ROLE_TEMPLATES = [
  { key: 'AGENT', permissions: AGENT_PERMISSIONS },
  {
    key: 'QUEUE',
    permissions: [
      'conversation_unassigned_manage',
      'conversation_reply',
      'conversation_assign',
      'conversation_update',
      'attendance_view',
      'webmail_view',
      'call_view',
      'call_make',
      'contact_edit',
      'crm_view',
      'crm_edit',
    ],
  },
  {
    key: 'OWN',
    permissions: [
      'conversation_participating_manage',
      'conversation_reply',
      'conversation_assign',
      'conversation_update',
      'attendance_view',
      'webmail_view',
      'call_make',
      'contact_edit',
    ],
  },
  {
    key: 'SUPERVISOR',
    permissions: [
      'conversation_manage',
      ...ATTENDANCE_GROUPS.flatMap(group => group.actions),
    ],
  },
];

// An action of an area the role does not see.
export const isOutOfReach = (permission, permissions) =>
  !!NEEDS[permission] && !permissions.includes(NEEDS[permission]);

export const togglePermission = (permissions, permission) => {
  const toggled = permissions.includes(permission)
    ? permissions.filter(item => item !== permission)
    : [...permissions, permission];
  return toggled.filter(item => !isOutOfReach(item, toggled));
};

export const setConversationLevel = (permissions, level) => {
  const changed = [
    level,
    ...permissions.filter(item => !CONVERSATION_LEVELS.includes(item)),
  ];
  return changed.filter(item => !isOutOfReach(item, changed));
};
