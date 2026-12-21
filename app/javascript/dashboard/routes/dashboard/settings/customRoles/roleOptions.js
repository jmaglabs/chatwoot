import {
  AGENT_PERMISSIONS,
  CONVERSATION_PERMISSIONS,
} from 'dashboard/constants/permissions';

// What a role can hold (CustomRole::PERMISSIONS on the server), by area of the form.
// Of the conversation levels, a role has exactly one.
export const CONVERSATION_LEVELS = CONVERSATION_PERMISSIONS;
export const CONVERSATION_ACTIONS = [
  'conversation_export',
  'conversation_delete',
];
export const CONTACT_ACTIONS = [
  'contact_view',
  'contact_edit',
  'contact_import',
  'contact_export',
  'contact_delete',
];
// Only for who sees the contact list.
const NEEDS_CONTACT_LIST = [
  'contact_import',
  'contact_export',
  'contact_delete',
];

export const NAME_LIMIT = 60;
export const DESCRIPTION_LIMIT = 200;

export const ROLE_TEMPLATES = [
  { key: 'AGENT', permissions: AGENT_PERMISSIONS },
  {
    key: 'QUEUE',
    permissions: ['conversation_unassigned_manage', 'contact_edit'],
  },
  {
    key: 'OWN',
    permissions: ['conversation_participating_manage', 'contact_edit'],
  },
  {
    key: 'SUPERVISOR',
    permissions: [
      'conversation_manage',
      ...CONVERSATION_ACTIONS,
      ...CONTACT_ACTIONS,
    ],
  },
];

export const needsContactList = (permission, permissions) =>
  NEEDS_CONTACT_LIST.includes(permission) &&
  !permissions.includes('contact_view');

export const togglePermission = (permissions, permission) => {
  const toggled = permissions.includes(permission)
    ? permissions.filter(item => item !== permission)
    : [...permissions, permission];
  return toggled.filter(item => !needsContactList(item, toggled));
};

export const setConversationLevel = (permissions, level) => [
  level,
  ...permissions.filter(item => !CONVERSATION_LEVELS.includes(item)),
];
