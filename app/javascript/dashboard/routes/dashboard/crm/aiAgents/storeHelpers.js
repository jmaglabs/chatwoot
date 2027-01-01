// Agent store and work requests: limits checked again by the server and the
// message of each reason the AI may not answer.
export const STORE_LIMITS = {
  INTERVIEW_TURNS: 12,
  INTERVIEW_MESSAGE: 2000,
  WORK_TURNS: 10,
  WORK_MESSAGE: 4000,
  NAME: 80,
  SUMMARY: 500,
  INSTRUCTIONS: 8000,
  HANDOFF_MESSAGE: 1000,
};

export const STORE_AREAS = ['marketing', 'sales'];

const STORE_ERRORS = {
  disabled: 'CRM_AI_STORE.ERRORS.DISABLED',
  provider_missing: 'CRM_AI_STORE.ERRORS.PROVIDER_MISSING',
  over_budget: 'CRM_AI_STORE.ERRORS.OVER_BUDGET',
  unauthorized: 'CRM_AI_STORE.ERRORS.UNAUTHORIZED',
  payment_required: 'CRM_AI_STORE.ERRORS.PAYMENT_REQUIRED',
  invalid_answer: 'CRM_AI_STORE.ERRORS.INVALID_ANSWER',
};

export const storeErrorKey = error =>
  STORE_ERRORS[error?.response?.data?.reason] || 'CRM_AI_STORE.ERRORS.FAILED';
