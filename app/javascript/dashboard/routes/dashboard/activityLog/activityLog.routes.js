import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export const ACTIVITY_LOG_ROUTES = {
  LOG: 'activity_log',
  RATING: 'activity_log_rating',
};

const toLog = query => to => ({
  name: ACTIVITY_LOG_ROUTES.LOG,
  params: { accountId: to.params.accountId },
  query: query(to.query),
});

// The audit log and the CRM feed were pages of their own: links to them open
// the same thing here.
const fromAuditLog = toLog(({ q, type }) => ({
  tipo: 'configuracoes',
  ...(q && { busca: q }),
  ...(type && { evento: type }),
}));

export const routes = [
  {
    path: 'activity-log',
    name: ACTIVITY_LOG_ROUTES.LOG,
    meta: { permissions: ['administrator'] },
    component: () => import('./ActivityLogPage.vue'),
  },
  {
    // An attendant opens only their own ratings, when they are shared.
    path: 'activity-log/ratings/:reviewId(\\d+)',
    name: ACTIVITY_LOG_ROUTES.RATING,
    meta: {
      permissions: ['administrator', 'agent', 'custom_role'],
      featureFlag: FEATURE_FLAGS.AI_AGENTS,
    },
    component: () => import('./RatingPage.vue'),
  },
  { path: 'crm/activity', redirect: toLog(() => ({ tipo: 'vendas' })) },
  { path: 'settings/audit-logs', redirect: fromAuditLog },
  { path: 'settings/audit-logs/list', redirect: fromAuditLog },
];
