// Texts of Execuções > Em segundo plano, by kind. Literal keys only (no
// dynamic i18n keys); an unknown kind (a newer image) gets a generic text.
export const KNOWLEDGE_KINDS = ['self_learning', 'instruction_coach'];

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const plural = (t, key, n) => t(key, { n }, n);

const KIND_NAMES = {
  self_learning: t => t('CRM_AI_BACKGROUND.KINDS.SELF_LEARNING'),
  instruction_coach: t => t('CRM_AI_BACKGROUND.KINDS.INSTRUCTION_COACH'),
  daily_audit: t => t('CRM_AI_BACKGROUND.KINDS.DAILY_AUDIT'),
  audit_on_demand: t => t('CRM_AI_BACKGROUND.KINDS.AUDIT_ON_DEMAND'),
  web_search: t => t('CRM_AI_BACKGROUND.KINDS.WEB_SEARCH'),
  conversation_classifier: t =>
    t('CRM_AI_BACKGROUND.KINDS.CONVERSATION_CLASSIFIER'),
  classify_reply: t => t('CRM_AI_BACKGROUND.KINDS.CLASSIFY_REPLY'),
  reply_suggestion: t => t('CRM_AI_BACKGROUND.KINDS.REPLY_SUGGESTION'),
  setup_assistant: t => t('CRM_AI_BACKGROUND.KINDS.SETUP_ASSISTANT'),
  test: t => t('CRM_AI_BACKGROUND.KINDS.TEST'),
  lgpd_retention: t => t('CRM_AI_BACKGROUND.KINDS.LGPD_RETENTION'),
  pending_analysis: t => t('CRM_AI_BACKGROUND.KINDS.PENDING_ANALYSIS'),
};

export const kindName = (t, kind) =>
  KIND_NAMES[kind]?.(t) || t('CRM_AI_BACKGROUND.KINDS.OTHER', { kind });

// What a finished run did, in one sentence.
const RUN_SUMMARIES = {
  self_learning: (t, row) =>
    `${plural(t, 'CRM_AI_BACKGROUND.SUMMARY.READ', row.items_processed)} ${plural(t, 'CRM_AI_BACKGROUND.SUMMARY.SUGGESTED', row.items_created)}`,
  instruction_coach: (t, row) =>
    `${plural(t, 'CRM_AI_BACKGROUND.SUMMARY.REVIEWED', row.items_processed)} ${plural(t, 'CRM_AI_BACKGROUND.SUMMARY.INSTRUCTIONS', row.items_created)}`,
  // One reading of the day, used to rate and to learn.
  daily_audit: (t, row) =>
    `${plural(t, 'CRM_AI_BACKGROUND.SUMMARY.READ', row.items_processed)} ${plural(t, 'CRM_AI_BACKGROUND.SUMMARY.SUGGESTED', row.items_created)}`,
  audit_on_demand: (t, row) =>
    plural(t, 'CRM_AI_BACKGROUND.SUMMARY.AUDITED', row.items_processed),
  web_search: (t, row) =>
    plural(t, 'CRM_AI_BACKGROUND.SUMMARY.SEARCHED', row.items_processed),
  lgpd_retention: (t, row) =>
    plural(t, 'CRM_AI_BACKGROUND.SUMMARY.ANONYMIZED', row.items_processed),
  pending_analysis: (t, row) =>
    plural(t, 'CRM_AI_BACKGROUND.SUMMARY.ANALYSED', row.items_processed),
};

// Calls made one at a time, summed per day.
const GROUPED_SUMMARIES = {
  conversation_classifier: 'CRM_AI_BACKGROUND.GROUPED.CONVERSATION_CLASSIFIER',
  classify_reply: 'CRM_AI_BACKGROUND.GROUPED.CLASSIFY_REPLY',
  reply_suggestion: 'CRM_AI_BACKGROUND.GROUPED.REPLY_SUGGESTION',
  setup_assistant: 'CRM_AI_BACKGROUND.GROUPED.SETUP_ASSISTANT',
  test: 'CRM_AI_BACKGROUND.GROUPED.TEST',
  self_learning: 'CRM_AI_BACKGROUND.GROUPED.SELF_LEARNING',
  instruction_coach: 'CRM_AI_BACKGROUND.GROUPED.INSTRUCTION_COACH',
  pending_analysis: 'CRM_AI_BACKGROUND.GROUPED.PENDING_ANALYSIS',
};

export const rowSummary = (t, row) => {
  if (row.grouped) {
    const key = GROUPED_SUMMARIES[row.kind];
    return key
      ? plural(t, key, row.calls)
      : `${kindName(t, row.kind)}: ${plural(t, 'CRM_AI_BACKGROUND.GROUPED.OTHER', row.calls)}`;
  }
  if (row.status === 'skipped' || row.status === 'running') {
    return kindName(t, row.kind);
  }
  const summary = RUN_SUMMARIES[row.kind];
  return summary
    ? summary(t, row)
    : `${kindName(t, row.kind)}: ${plural(t, 'CRM_AI_BACKGROUND.SUMMARY.ITEMS', row.items_processed)}`;
};

const SKIP_REASONS = {
  off: t => t('CRM_AI_BACKGROUND.SKIP.OFF'),
  nothing_new: t => t('CRM_AI_BACKGROUND.SKIP.NOTHING_NEW'),
  queue_full: t => t('CRM_AI_BACKGROUND.SKIP.QUEUE_FULL'),
  over_budget: t => t('CRM_AI_BACKGROUND.SKIP.OVER_BUDGET'),
  blocked_budget: t => t('CRM_AI_BACKGROUND.SKIP.OVER_BUDGET'),
  disabled: t => t('CRM_AI_BACKGROUND.SKIP.DISABLED'),
  blocked_disabled: t => t('CRM_AI_BACKGROUND.SKIP.DISABLED'),
  provider_missing: t => t('CRM_AI_BACKGROUND.SKIP.PROVIDER_MISSING'),
  blocked_provider: t => t('CRM_AI_BACKGROUND.SKIP.PROVIDER_MISSING'),
  limit_reached: t => t('CRM_AI_BACKGROUND.SKIP.LIMIT_REACHED'),
  audit_off: t => t('CRM_AI_BACKGROUND.SKIP.AUDIT_OFF'),
  no_criteria: t => t('CRM_AI_BACKGROUND.SKIP.NO_CRITERIA'),
  rate_limited: t => t('CRM_AI_BACKGROUND.SKIP.RATE_LIMITED'),
  unauthorized: t => t('CRM_AI_BACKGROUND.SKIP.UNAUTHORIZED'),
  payment_required: t => t('CRM_AI_BACKGROUND.SKIP.PAYMENT_REQUIRED'),
};

export const skipText = (t, reason) =>
  SKIP_REASONS[reason]?.(t) ||
  t('CRM_AI_BACKGROUND.SKIP.OTHER', { reason: reason || '' });

// "45 s", "2 min 5 s", "1 h 3 min".
export const durationText = (t, seconds) => {
  if (seconds === null || seconds === undefined) return '';
  const total = Math.max(0, Math.round(seconds));
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const rest = total % 60;
  if (hours) return t('CRM_AI_BACKGROUND.DURATION.HOURS', { hours, minutes });
  if (minutes) {
    return t('CRM_AI_BACKGROUND.DURATION.MINUTES', { minutes, seconds: rest });
  }
  return t('CRM_AI_BACKGROUND.DURATION.SECONDS', { seconds: rest });
};
