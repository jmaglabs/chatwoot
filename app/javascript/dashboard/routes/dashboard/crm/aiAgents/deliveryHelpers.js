// Entregas and Rotinas of the AI agents.

const ERROR_KEYS = {
  provider_missing: 'CRM_AI_DELIVERIES.ERRORS.NO_KEY',
  disabled: 'CRM_AI_DELIVERIES.ERRORS.AI_OFF',
  over_budget: 'CRM_AI_DELIVERIES.ERRORS.BUDGET',
  module_off: 'CRM_AI_DELIVERIES.ERRORS.MODULE_OFF',
  agent_gone: 'CRM_AI_DELIVERIES.ERRORS.AGENT_GONE',
  agent_off: 'CRM_AI_DELIVERIES.ERRORS.GENERAL_OFF',
  not_allowed: 'CRM_AI_DELIVERIES.ERRORS.NOT_ALLOWED',
  saver_gone: 'CRM_AI_DELIVERIES.ERRORS.SAVER_GONE',
  daily_limit: 'CRM_AI_DELIVERIES.ERRORS.DAILY_LIMIT',
  interrupted: 'CRM_AI_DELIVERIES.ERRORS.INTERRUPTED',
};

// Why a delivery or the last run of a routine failed.
export const errorKey = code =>
  ERROR_KEYS[code] || 'CRM_AI_DELIVERIES.ERRORS.FAILED';

export const isPending = delivery =>
  delivery.status === 'queued' || delivery.status === 'running';

// Puts the latest page over the list: what changed is replaced and what is new
// goes on top.
export const mergeDeliveries = (current, latest) => {
  const fresh = new Map(latest.map(item => [item.id, item]));
  const known = new Set(current.map(item => item.id));
  return [
    ...latest.filter(item => !known.has(item.id)),
    ...current.map(item => fresh.get(item.id) || item),
  ];
};

export const toLocaleTag = locale => String(locale || 'en').replace('_', '-');

export const hourLabel = hour => `${String(hour).padStart(2, '0')}:00`;

// 0 = Sunday, as the API counts. 2023-01-01 was a Sunday.
export const weekdayName = (weekday, locale) =>
  new Intl.DateTimeFormat(toLocaleTag(locale), {
    weekday: 'long',
    timeZone: 'UTC',
  }).format(new Date(Date.UTC(2023, 0, 1 + weekday)));

export const emptyRoutine = () => ({
  id: null,
  title: '',
  request: '',
  agent_id: null,
  frequency: 'weekly',
  weekday: 1,
  month_day: 1,
  hour: 8,
  enabled: false,
});
