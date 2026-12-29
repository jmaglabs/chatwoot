// Texts of the AI pending analysis (Atendimento > Pendências, the strip in the
// conversation, the "Analisar com IA" dialog of the list and "Analisar período"
// of Equipe de IA). Literal keys only (no dynamic
// i18n keys); an unknown value (a newer server) shows as it comes.
import { aiErrorLabel, providerName } from '../../settings/crmAi/helpers';

// The ones that still need someone of the team, most urgent first.
export const PENDING_SITUATIONS = ['needs_reply', 'team_promise'];

const SITUATIONS = {
  needs_reply: t => t('CRM_PENDING_ANALYSIS.SITUATIONS.NEEDS_REPLY'),
  team_promise: t => t('CRM_PENDING_ANALYSIS.SITUATIONS.TEAM_PROMISE'),
  waiting_customer: t => t('CRM_PENDING_ANALYSIS.SITUATIONS.WAITING_CUSTOMER'),
  resolved: t => t('CRM_PENDING_ANALYSIS.SITUATIONS.RESOLVED'),
  no_action: t => t('CRM_PENDING_ANALYSIS.SITUATIONS.NO_ACTION'),
};

export const situationLabel = (t, situation) =>
  SITUATIONS[situation]?.(t) || situation || '';

// Chip colours: amber for what needs a person, the rest in grey.
export const situationClass = situation =>
  PENDING_SITUATIONS.includes(situation)
    ? 'bg-n-amber-3 text-n-amber-11'
    : 'bg-n-slate-3 text-n-slate-11';

// The AI looks for what is left to do only when the attendance ended.
export const CLOSED_STATUSES = ['resolved', 'snoozed'];

const STATUSES = {
  resolved: t => t('CRM_PENDING_ANALYSIS.DIALOG.STATUS.RESOLVED'),
  snoozed: t => t('CRM_PENDING_ANALYSIS.DIALOG.STATUS.SNOOZED'),
};

export const statusLabel = (t, status) => STATUSES[status]?.(t) || status;

const ERRORS = {
  no_model: t => t('CRM_PENDING_ANALYSIS.ERRORS.NO_MODEL'),
  nothing_to_analyze: t => t('CRM_PENDING_ANALYSIS.ERRORS.NOTHING'),
  still_open: t => t('CRM_PENDING_ANALYSIS.ERRORS.STILL_OPEN'),
  running: t => t('CRM_PENDING_ANALYSIS.ERRORS.RUNNING'),
  already_reading: t => t('CRM_PENDING_ANALYSIS.ERRORS.ALREADY_READING'),
  invalid_period: t => t('CRM_PENDING_ANALYSIS.ERRORS.INVALID_PERIOD'),
  no_messages: t => t('CRM_PENDING_ANALYSIS.ERRORS.NO_MESSAGES'),
  invalid_answer: t => t('CRM_PENDING_ANALYSIS.ERRORS.INVALID_ANSWER'),
};

// Text of an error code of the API or of the last analysis.
export const errorText = (t, code) => {
  if (!code) return '';
  return ERRORS[code]?.(t) || aiErrorLabel(t, code);
};

// The error of a failed request, else a generic text.
export const requestErrorText = (t, error) => {
  const code = error?.response?.data?.error;
  return code ? errorText(t, code) : t('CRM_PENDING_ANALYSIS.ERRORS.GENERIC');
};

export const modelLabel = option =>
  [providerName(option?.provider), option?.model].filter(Boolean).join(' · ');

export const optionKey = option =>
  option ? `${option.provider}|${option.model}` : '';
