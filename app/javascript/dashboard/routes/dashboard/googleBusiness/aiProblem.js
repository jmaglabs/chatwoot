import { aiErrorLabel } from '../settings/crmAi/helpers';

// Why the AI is not writing answers now, and who solves it where.
const FIXES = {
  unauthorized: t => t('GOOGLE_BUSINESS.AI.PROBLEM.KEY'),
  provider_missing: t => t('GOOGLE_BUSINESS.AI.PROBLEM.KEY'),
  payment_required: t => t('GOOGLE_BUSINESS.AI.PROBLEM.CREDIT'),
  over_budget: t => t('GOOGLE_BUSINESS.AI.PROBLEM.BUDGET'),
  disabled: t => t('GOOGLE_BUSINESS.AI.PROBLEM.OFF'),
};

export const aiProblemText = (t, code, isAdmin = true) => {
  if (!code) return '';
  const fix = isAdmin
    ? FIXES[code]?.(t) || t('GOOGLE_BUSINESS.AI.PROBLEM.OTHER')
    : t('GOOGLE_BUSINESS.AI.PROBLEM.ASK_ADMIN');
  return t('GOOGLE_BUSINESS.AI.PROBLEM.TEXT', {
    reason: aiErrorLabel(t, code),
    fix,
  });
};
