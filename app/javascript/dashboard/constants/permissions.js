// Access of the fixed Agent role, by the keys an account role can hold
// (CustomRole::AGENT_PERMISSIONS on the server).
export const AGENT_PERMISSIONS = [
  'conversation_manage',
  'conversation_reply',
  'conversation_assign',
  'conversation_update',
  'conversation_export',
  'attendance_view',
  'webmail_view',
  'call_view',
  'call_make',
  'call_recording',
  'contact_view',
  'contact_edit',
  'crm_view',
  'crm_edit',
  'crm_delete',
];

export const ROLES = ['agent', 'administrator'];

// Areas the account roles do not limit yet: everyone of the account.
export const EVERYONE = [...ROLES, 'custom_role'];

export const CONVERSATION_PERMISSIONS = [
  'conversation_manage',
  'conversation_unassigned_manage',
  'conversation_participating_manage',
];

export const MANAGE_ALL_CONVERSATION_PERMISSIONS = 'conversation_manage';

export const CONVERSATION_UNASSIGNED_PERMISSIONS =
  'conversation_unassigned_manage';

export const CONVERSATION_PARTICIPATING_PERMISSIONS =
  'conversation_participating_manage';

export const CONTACT_PERMISSIONS = 'contact_view';

export const CRM_PERMISSIONS = 'crm_view';

export const CRM_EDIT_PERMISSIONS = 'crm_edit';

export const ATTENDANCE_PERMISSIONS = 'attendance_view';

export const WEBMAIL_PERMISSIONS = 'webmail_view';

export const CALL_PERMISSIONS = 'call_view';

export const CALL_MAKE_PERMISSIONS = 'call_make';

export const REPORTS_PERMISSIONS = 'report_manage';

export const PORTAL_PERMISSIONS = 'knowledge_base_manage';

// Areas the fixed Agent role does not manage: a role grants them one by one
// (CustomRole::MANAGE_PERMISSIONS on the server).
export const CAMPAIGN_PERMISSIONS = 'campaign_manage';

export const TEMPLATE_PERMISSIONS = 'template_manage';

export const AI_AGENT_PERMISSIONS = 'ai_agent_manage';

export const TEAM_PERMISSIONS = 'team_manage';

export const LABEL_PERMISSIONS = 'label_manage';

export const CUSTOM_ATTRIBUTE_PERMISSIONS = 'custom_attribute_manage';

export const AUTOMATION_PERMISSIONS = 'automation_manage';

export const SOCIAL_PERMISSIONS = 'social_manage';

export const ASSIGNEE_TYPE_TAB_PERMISSIONS = {
  me: {
    count: 'mineCount',
    permissions: [...ROLES, ...CONVERSATION_PERMISSIONS],
  },
  unassigned: {
    count: 'unAssignedCount',
    permissions: [
      ...ROLES,
      MANAGE_ALL_CONVERSATION_PERMISSIONS,
      CONVERSATION_UNASSIGNED_PERMISSIONS,
    ],
  },
  all: {
    count: 'allCount',
    permissions: [...ROLES, ...CONVERSATION_PERMISSIONS],
  },
};
