// Agente de IA > Auditoria da IA: tabs, limits and how a score is shown.
// Literal i18n keys only.

// The open tab is in the address (?aba=). Histórico (what the AI passed to
// the team and is over) came from Atendimento.
export const AUDIT_TABS = {
  REPORT: 'relatorio',
  CRITERIA: 'criterios',
  EVOLUTION: 'evolucao',
  HISTORY: 'historico',
};
// Filters of the Histórico tab, kept in the address like on Atendimento.
export const HISTORY_TYPES = ['all', 'handoff', 'case', 'budget'];
export const auditTab = query =>
  Object.values(AUDIT_TABS).includes(query?.aba)
    ? query.aba
    : AUDIT_TABS.REPORT;

// Same limits as the API (CrmAiAuditCriterion, CrmAiAuditSetting).
export const AUDIT_LIMITS = {
  NAME: 80,
  DESCRIPTION: 300,
  CRITERIA: 15,
  DAILY_LIMIT: 200,
};
export const WEIGHTS = [1, 2, 3, 4, 5];
export const SCALES = ['score', 'yes_no'];
export const AUDIENCES = ['both', 'humans', 'ai'];
export const EVOLUTION_PERIODS = [7, 30, 90];
// A score under this one is a low score (CrmAiAuditReview::LOW_SCORE).
export const LOW_SCORE = 6;
const GOOD_SCORE = 8;

export const scoreTone = score => {
  if (score === null || score === undefined) return 'none';
  if (score < LOW_SCORE) return 'low';
  if (score < GOOD_SCORE) return 'mid';
  return 'good';
};

export const SCORE_CLASSES = {
  none: 'bg-n-slate-3 text-n-slate-11',
  low: 'bg-n-ruby-3 text-n-ruby-11',
  mid: 'bg-n-amber-3 text-n-amber-11',
  good: 'bg-n-teal-3 text-n-teal-11',
};

// "7,5" in pt-BR, "7.5" in English; a dash when there is no score.
export const scoreText = (score, locale) =>
  score === null || score === undefined
    ? '–'
    : new Intl.NumberFormat((locale || 'en').replace('_', '-'), {
        minimumFractionDigits: 1,
        maximumFractionDigits: 1,
      }).format(score);

// A day of the API (YYYY-MM-DD) in the person's language, without moving it
// to another day by the time zone.
export const dayText = (date, locale, options = { dateStyle: 'short' }) =>
  date
    ? new Intl.DateTimeFormat((locale || 'en').replace('_', '-'), {
        ...options,
        timeZone: 'UTC',
      }).format(new Date(`${date}T12:00:00Z`))
    : '';

// What the settings form sends: inbox ids as numbers, a whole daily limit.
export const settingParams = form => ({
  enabled: Boolean(form.enabled),
  audience: AUDIENCES.includes(form.audience) ? form.audience : 'both',
  run_at: form.run_at,
  daily_limit: Number(form.daily_limit),
  include_calls: Boolean(form.include_calls),
  share_with_agents: Boolean(form.share_with_agents),
  inbox_ids: [...(form.inbox_ids || [])].map(Number).sort((a, b) => a - b),
});

export const validDailyLimit = value => {
  const number = Number(value);
  return (
    Number.isInteger(number) &&
    number >= 1 &&
    number <= AUDIT_LIMITS.DAILY_LIMIT
  );
};

export const validRunAt = value =>
  /^([01]\d|2[0-3]):[0-5]\d$/.test(value || '');

export const FIELD_CLASS =
  'w-full px-3 py-2 mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';
