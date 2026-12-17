import { formatDateTime } from '../../funnels/helpers/time';
import { ACTIVE_RUN_STATUSES } from './constants';

export const isActiveRun = run => ACTIVE_RUN_STATUSES.includes(run?.status);

// Amber while it runs or waits, red when it failed, green when it finished,
// neutral when someone (or something) stopped it.
export const runTone = status => {
  if (ACTIVE_RUN_STATUSES.includes(status)) return 'pending';
  if (status === 'failed') return 'failure';
  if (status === 'completed') return 'success';
  return 'neutral';
};

export const TONE_CLASSES = {
  pending: 'bg-n-amber-3 text-n-amber-11',
  failure: 'bg-n-ruby-3 text-n-ruby-11',
  success: 'bg-n-teal-3 text-n-teal-11',
  neutral: 'bg-n-alpha-2 text-n-slate-11',
};

// Kinds of timeline events that mean something went wrong.
const FAILURE_EVENTS = ['action_failed', 'failed'];

export const eventTone = kind =>
  FAILURE_EVENTS.includes(kind) ? 'failure' : 'neutral';

const translatedOr = (t, te, key, fallback) => (te(key) ? t(key) : fallback);

// Mode "ai": "read by AI" when the AI answered, "keywords decided" when it
// was off, out of budget or failed. Keyword mode keeps the plain text.
export const replyClassifiedKey = detail => {
  if (detail?.ai === 'ok') return 'reply_classified_ai';
  if (detail?.fallback) return 'reply_classified_fallback';
  return 'reply_classified';
};

// Plain sentence for one timeline event of a run.
export const eventText = (event, { t, te, locale }) => {
  const detail = event.detail || {};
  const base = 'CRM_FOLLOWUPS.EVENTS';
  const reasonKey = reason => `CRM_FOLLOWUPS.END_REASONS.${reason}`;
  switch (event.kind) {
    case 'started':
      return t(`${base}.started`, {
        reason: translatedOr(
          t,
          te,
          `CRM_FOLLOWUPS.START_REASONS.${detail.reason}`,
          detail.reason || ''
        ),
      });
    case 'wait_started':
    case 'reply_awaited':
      return t(`${base}.${event.kind}`, {
        time: formatDateTime(locale, detail.until),
      });
    case 'message_queued':
      return t(`${base}.message_queued`, { preview: detail.preview || '' });
    case 'condition_checked':
      return detail.result
        ? t(`${base}.condition_yes`)
        : t(`${base}.condition_no`);
    case 'reply_classified':
      return t(`${base}.${replyClassifiedKey(detail)}`, {
        category: translatedOr(
          t,
          te,
          `CRM_FOLLOWUPS.BRANCHES.${String(detail.category).toUpperCase()}`,
          detail.label || detail.category || ''
        ),
      });
    case 'action_done':
      return t(`${base}.action_done`, {
        action: translatedOr(
          t,
          te,
          `CRM_FOLLOWUPS.ACTION_KINDS.${detail.kind}`,
          detail.kind || ''
        ),
      });
    case 'action_failed':
      return t(`${base}.action_failed`, {
        action: translatedOr(
          t,
          te,
          `CRM_FOLLOWUPS.ACTION_KINDS.${detail.kind}`,
          detail.kind || ''
        ),
      });
    case 'repeat_jump':
      return t(`${base}.repeat_jump`, {
        count: detail.count,
        max: detail.max_times,
      });
    case 'completed':
    case 'cancelled':
    case 'failed':
      return t(`${base}.${event.kind}`, {
        reason: translatedOr(t, te, reasonKey(detail.reason), ''),
      });
    default:
      return translatedOr(t, te, `${base}.${event.kind}`, event.kind);
  }
};
