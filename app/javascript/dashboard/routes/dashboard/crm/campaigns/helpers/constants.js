export const ROUTES = {
  INDEX: 'crm_campaigns',
  NEW: 'crm_campaign_new',
  DETAIL: 'crm_campaign',
  EDIT: 'crm_campaign_edit',
};

// Same lists as CrmCampaign::KINDS and CrmCampaignRecipient::STATUSES.
export const KINDS = ['message', 'flow'];

export const KIND_ICONS = {
  message: 'i-lucide-message-square-text',
  flow: 'i-lucide-workflow',
};

// Counters of the detail page, per kind ("sent" is derived from the outbound
// queue, never stored; only follow-ups are "enrolled").
export const COUNTERS = {
  message: ['pending', 'queued', 'sent', 'skipped', 'failed', 'cancelled'],
  flow: ['pending', 'enrolled', 'skipped', 'failed', 'cancelled'],
};

// Red is a failure, amber is still waiting; everything else stays neutral.
const TONES = {
  failure: 'bg-n-ruby-3 text-n-ruby-11',
  waiting: 'bg-n-amber-3 text-n-amber-11',
  done: 'bg-n-teal-3 text-n-teal-11',
  neutral: 'bg-n-alpha-2 text-n-slate-11',
};

const CAMPAIGN_TONES = {
  draft: 'neutral',
  running: 'waiting',
  finished: 'done',
  cancelled: 'neutral',
};

const RECIPIENT_TONES = {
  pending: 'waiting',
  queued: 'waiting',
  sent: 'done',
  enrolled: 'done',
  skipped: 'neutral',
  failed: 'failure',
  cancelled: 'neutral',
};

export const campaignStatusClass = status =>
  TONES[CAMPAIGN_TONES[status] || 'neutral'];

export const recipientStatusClass = status =>
  TONES[RECIPIENT_TONES[status] || 'neutral'];

// Colour of a counter number: only failures and what is waiting stand out.
export const counterTextClass = (status, count) => {
  if (!count) return 'text-n-slate-12';
  if (RECIPIENT_TONES[status] === 'failure') return 'text-n-ruby-11';
  if (RECIPIENT_TONES[status] === 'waiting') return 'text-n-amber-11';
  return 'text-n-slate-12';
};

// Same variables as Crm::Followups::StepsValidator::VARIABLES.
export const MESSAGE_VARIABLES = [
  'contact.name',
  'contact.first_name',
  'agent.name',
  'inbox.name',
];

export const LIMITS = {
  NAME_MAX: 120,
  CONTENT_MAX: 4000,
};

// Body of create/update from the form state. Only the field of the chosen
// kind is sent; the audience ids go as numbers.
export const campaignPayload = form => {
  const payload = {
    name: (form.name || '').trim(),
    kind: form.kind,
    audience: {
      funnel_id: form.funnelId ? Number(form.funnelId) : null,
      stage_ids: (form.stageIds || []).map(Number),
      inbox_ids: (form.inboxIds || []).map(Number),
      label: form.label || null,
    },
  };
  if (form.kind === 'message') payload.content = form.content || '';
  if (form.kind === 'flow') {
    payload.followup_flow_id = form.flowId ? Number(form.flowId) : null;
  }
  return payload;
};

// Form state from a campaign of the API (or an empty form). Nothing is
// preselected: kind, funnel and flow start empty.
export const campaignForm = (campaign = null) => ({
  name: campaign?.name || '',
  kind: campaign?.kind || '',
  content: campaign?.content || '',
  flowId: campaign?.followup_flow?.id ? String(campaign.followup_flow.id) : '',
  funnelId: campaign?.audience?.funnel_id
    ? String(campaign.audience.funnel_id)
    : '',
  stageIds: (campaign?.audience?.stage_ids || []).map(String),
  inboxIds: (campaign?.audience?.inbox_ids || []).map(String),
  label: campaign?.audience?.label || '',
});
