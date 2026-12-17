export const ROUTES = {
  INDEX: 'crm_funnels',
  MANAGE: 'crm_funnels_manage',
  NEW: 'crm_funnels_new',
  BOARD: 'crm_funnel',
  SETTINGS: 'crm_funnel_settings',
  STAGE_NEW: 'crm_funnel_stage_new',
  STAGE: 'crm_funnel_stage',
  TASK_NEW: 'crm_funnel_task_new',
  TASK: 'crm_funnel_task',
  LEAD_SOURCES: 'crm_lead_sources',
  LEAD_SOURCE_NEW: 'crm_lead_source_new',
  LEAD_SOURCE: 'crm_lead_source',
  LEAD_RULES: 'crm_lead_rules',
  LEAD_RULE_NEW: 'crm_lead_rule_new',
  LEAD_RULE: 'crm_lead_rule',
};

export const FUNNEL_ROUTE_NAMES = Object.values(ROUTES);

// Same list as CrmLeadRule::CONDITION_TYPES.
export const LEAD_CONDITIONS = [
  'whatsapp_ad',
  'inbox',
  'label',
  'lead_source',
  'first_message',
  'whatsapp_flow',
];

// Lead rule "Lead chegou pela fonte de captação" for every source.
export const ANY_LEAD_SOURCE = 'any';

export const PRIORITIES = ['low', 'medium', 'high', 'urgent'];

export const NO_VALUE = 'none';

export const PRIORITY_ICONS = {
  low: 'i-lucide-signal-low',
  medium: 'i-lucide-signal-medium',
  high: 'i-lucide-signal-high',
  urgent: 'i-lucide-signal',
};

export const TEMPLATES = ['blank', 'sales', 'support', 'recruitment'];

export const TEMPLATE_ICONS = {
  blank: 'i-lucide-square-dashed',
  sales: 'i-lucide-briefcase',
  support: 'i-lucide-headset',
  recruitment: 'i-lucide-user-plus',
};

export const AUTOMATION_FLAGS = [
  'auto_create_tasks',
  'auto_assign_task',
  'auto_assign_conversation',
  'resolve_conversation_on_task_done',
  'win_task_on_conversation_resolved',
];

export const STAGE_KINDS = ['open', 'won', 'lost'];

// Same list as CrmFunnelStage::MEANINGS: what a stage means for the business.
export const STAGE_MEANINGS = [
  'new_lead',
  'contacted',
  'qualified',
  'proposal',
  'negotiation',
  'scheduled',
  'became_customer',
  'gave_up',
  'no_response',
  'no_show',
];

export const AI_DESCRIPTION_MAX = 500;

// Same list as CrmFunnel::ROUTABLE_EVENTS, in display order.
export const ROUTABLE_EVENTS = [
  'lead_received',
  'customer_replied',
  'conversation_resolved',
  'conversation_reopened',
  'case_opened',
  'followup_no_reply',
  'appointment_scheduled',
  'appointment_no_show',
];

// Events that nothing sends yet (agenda comes in a later release). Their
// routes can already be saved.
export const ROUTABLE_EVENTS_COMING_SOON = [
  'appointment_scheduled',
  'appointment_no_show',
];

// Same palette as CrmFunnelStage::PALETTE. Red and amber stay out on purpose:
// they only mean failure and pending in the UI.
export const STAGE_COLORS = [
  '#64748B',
  '#3B82F6',
  '#6366F1',
  '#8B5CF6',
  '#D946EF',
  '#06B6D4',
  '#14B8A6',
  '#22C55E',
];

export const METRIC_PERIODS = [7, 30, 90];
export const DEFAULT_METRIC_PERIOD = 30;

// Metrics are recalculated a little after a change on the board, once.
export const METRICS_REFRESH_DELAY_MS = 3000;

export const SEARCH_DEBOUNCE_MS = 300;

export const LAST_FUNNEL_STORAGE_KEY = 'crmLastFunnel';

// Sections of the funnel settings page, stacked in this order. Old links
// with ?section=<key> scroll to the matching section.
export const SETTINGS_SECTIONS = [
  'general',
  'stages',
  'members',
  'inboxes',
  'automations',
  'routes',
  'danger',
];
