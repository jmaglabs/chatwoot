import {
  AGENT_PERMISSIONS,
  CONVERSATION_PERMISSIONS,
} from 'dashboard/constants/permissions';

// What a role can hold (CustomRole::PERMISSIONS on the server), by area of the form.
// Of the conversation levels, a role has exactly one.
export const CONVERSATION_LEVELS = CONVERSATION_PERMISSIONS;
export const ACTION_GROUPS = [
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
// Only for who sees the area (CustomRole::NEEDS on the server).
const NEEDS = {
  contact_import: 'contact_view',
  contact_export: 'contact_view',
  contact_delete: 'contact_view',
  crm_edit: 'crm_view',
  crm_delete: 'crm_view',
  crm_all_funnels: 'crm_view',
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
      ...ACTION_GROUPS.flatMap(group => group.actions),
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

export const setConversationLevel = (permissions, level) => [
  level,
  ...permissions.filter(item => !CONVERSATION_LEVELS.includes(item)),
];
