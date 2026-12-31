import { AI_SETTINGS_ROUTE, ROUTES } from './helpers';

// How a run of the AI (GET crm/ai_runs) reads on the screen.

// Codes with a text: the ones the administrator may solve (WHAT and DO) and the
// ones that only explain how the run ended (WHAT).
export const CODES_TO_SOLVE = [
  'rate_limited',
  'unauthorized',
  'payment_required',
  'context_too_long',
  'content_filtered',
  'provider_unavailable',
  'bad_request',
  'model_not_found',
  'configuration',
  'timeout',
  'connection_failed',
  'provider_error',
  'endpoint_blocked',
  'internal',
  'disabled',
  'over_budget',
  'provider_missing',
  'empty_reply',
  'invalid_transfer',
  'internal_error',
  'interrupted',
  'agent_changed',
  'messaging_window_closed',
  'channel_rejected',
  'account_paused',
  'contact_opted_out',
  'contact_blocked',
  'contact_blacklisted',
  'inbox_disconnected',
  'inbox_missing',
  'inbox_changed',
  'module_disabled',
  'message_invalid',
  'requested_by_ai',
  'possible_spam',
  'possible_bot',
  'ai_unavailable',
  'audio_not_accepted',
  'audio_too_big',
  'audio_too_long',
  'audio_format',
  'audio_unreadable',
  'photo_not_accepted',
  'photo_too_big',
  'photo_format',
  'photo_unreadable',
  'pdf_not_accepted',
  'pdf_too_big',
  'pdf_too_long',
  'pdf_password',
  'pdf_scan',
  'pdf_unreadable',
  'video_not_accepted',
  'video_too_big',
  'video_too_long',
  'video_format',
  'video_unreadable',
  'tool_failed',
];
export const CODES_TO_EXPLAIN = [
  'conversation_missing',
  'human_took_over',
  'contact_ai_blocked',
  'conversation_closed',
  'ai_turned_off',
  'newer_message',
  'already_answered',
  'customer_asked',
  'out_of_hours',
  'filtered',
  // Only in old runs: there is no limit any more.
  'reply_limit',
];

const undelivered = run =>
  ['partial', 'not_sent'].includes(run.delivery?.status);

// Key of CRM_AI_RUNS.STATUS.
export const runStatus = run => {
  if (run.problem === 'interrupted') return 'INTERRUPTED';
  if (run.outcome === 'running') return 'RUNNING';
  if (run.outcome === 'handoff') {
    return run.problem ? 'HANDOFF_FAILED' : 'HANDOFF';
  }
  if (run.outcome === 'not_used') return 'NOT_USED';
  if (run.outcome === 'not_sent') return 'NOT_SENT';
  if (run.delivery?.status === 'queued') return 'QUEUED';
  if (run.delivery?.status === 'partial') return 'PARTIAL';
  return undelivered(run) ? 'NOT_DELIVERED' : 'REPLIED';
};

// Codes of CRM_AI_RUNS.CODES that explain the run: why the AI failed or
// stopped and, when a message was lost too, why it did not arrive.
export const runCodes = run => {
  const codes = [run.problem || run.reason];
  if (undelivered(run)) codes.push(run.delivery.reason);
  return [...new Set(codes.filter(Boolean))];
};

const LINKS = {
  unauthorized: 'SETTINGS',
  provider_missing: 'SETTINGS',
  configuration: 'SETTINGS',
  endpoint_blocked: 'SETTINGS',
  payment_required: 'SETTINGS',
  over_budget: 'COSTS',
  model_not_found: 'AGENT',
  bad_request: 'AGENT',
  context_too_long: 'AGENT',
  content_filtered: 'AGENT',
  provider_error: 'AGENT',
  empty_reply: 'AGENT',
  invalid_transfer: 'AGENT',
  audio_not_accepted: 'AGENT',
  photo_not_accepted: 'AGENT',
  pdf_not_accepted: 'AGENT',
  pdf_scan: 'AGENT',
  video_not_accepted: 'AGENT',
  account_paused: 'SEND_STOP',
  inbox_disconnected: 'INBOXES',
  tool_failed: 'TOOLS',
};

// Where the administrator solves it: { key, name, params } or null. The agent
// may be gone already.
export const runLink = run => {
  const key = runCodes(run)
    .map(code => LINKS[code])
    .find(Boolean);
  if (!key || (key === 'AGENT' && !run.agent_id)) return null;
  const routes = {
    SETTINGS: { name: AI_SETTINGS_ROUTE },
    COSTS: { name: ROUTES.USAGE },
    AGENT: { name: ROUTES.EDIT, params: { agentId: run.agent_id } },
    SEND_STOP: { name: 'crm_send_stop_settings' },
    INBOXES: { name: 'settings_inbox_list' },
    TOOLS: { name: ROUTES.TOOLS },
  };
  return { key, ...routes[key] };
};
