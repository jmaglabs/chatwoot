export const ROUTES = {
  INDEX: 'crm_followups',
  NEW: 'crm_followup_new',
  BUILDER: 'crm_followup',
  QUEUE: 'crm_followup_queue',
};

export const FOLLOWUP_ROUTE_NAMES = Object.values(ROUTES);

// Same list as CrmFollowupFlow::TRIGGER_TYPES. The agenda trigger is saved but
// nothing fires it yet.
export const TRIGGER_TYPES = [
  'manual',
  'silence',
  'stage_entered',
  'case_opened',
  'lead_received',
  'appointment_no_show',
];

export const TRIGGERS_COMING_SOON = ['appointment_no_show'];

export const TRIGGER_ICONS = {
  manual: 'i-lucide-hand',
  silence: 'i-lucide-hourglass',
  stage_entered: 'i-lucide-square-kanban',
  case_opened: 'i-lucide-clipboard-list',
  lead_received: 'i-lucide-inbox',
  appointment_no_show: 'i-lucide-calendar-x',
};

// Same limits as the backend (CrmFollowupFlow and StepsValidator).
export const LIMITS = {
  NAME_MAX: 120,
  DESCRIPTION_MAX: 1000,
  SILENCE_HOURS_MIN: 1,
  SILENCE_HOURS_MAX: 720,
  MAX_STEPS: 50,
  MAX_DEPTH: 5,
  WAIT_AMOUNT_MAX: 999,
  CONTENT_MAX: 4000,
  ALERT_TITLE_MAX: 160,
  REPEAT_MIN: 1,
  REPEAT_MAX: 10,
  MAX_CATEGORIES: 10,
  MAX_KEYWORDS: 30,
  CATEGORY_LABEL_MAX: 60,
};

export const STEP_TYPES = [
  'wait',
  'send_message',
  'condition',
  'classify_reply',
  'action',
  'repeat',
  'end',
];

export const STEP_ICONS = {
  wait: 'i-lucide-clock',
  send_message: 'i-lucide-message-square',
  condition: 'i-lucide-git-branch',
  classify_reply: 'i-lucide-tags',
  action: 'i-lucide-zap',
  repeat: 'i-lucide-repeat',
  end: 'i-lucide-flag',
};

export const BRANCHING_TYPES = ['condition', 'classify_reply'];

export const WAIT_UNITS = ['minutes', 'hours', 'days'];

export const CONDITION_RULES = [
  'replied',
  'has_label',
  'in_stage',
  'conversation_status',
];

export const CONVERSATION_STATUSES = ['open', 'resolved', 'pending', 'snoozed'];

export const ACTION_KINDS = [
  'move_stage',
  'add_label',
  'assign',
  'handoff_alert',
];

// Only macros resolve conversations now. A step saved before keeps working and
// still shows its choice, but no other step can pick it.
export const RESOLVE_KIND = 'resolve';

// Kinds renamed since a flow was saved: cases are opened by the AI only, so
// an old "open a case" step now raises a handoff alert.
export const LEGACY_ACTION_KINDS = { open_case: 'handoff_alert' };

export const CLASSIFY_MODES = ['keywords', 'ai'];

// Branches every "classify reply" step has besides its categories.
export const FIXED_REPLY_BRANCHES = ['other', 'no_reply'];

export const MESSAGE_VARIABLES = [
  'contact.name',
  'contact.first_name',
  'agent.name',
  'inbox.name',
];

// Filters of the queue, same as Crm::Followups::Queue::SITUATIONS.
export const QUEUE_SITUATIONS = ['scheduled', 'awaiting_reply', 'paused'];

export const ACTIVE_RUN_STATUSES = ['running', 'waiting'];
