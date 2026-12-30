import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { RATINGS } from './filters';

export const ACTIVITY_LOG_ROUTES = {
  LOG: 'activity_log',
  RATINGS: 'activity_log_ratings',
  RATING: 'activity_log_rating',
  MY_RATINGS: 'activity_log_my_ratings',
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

// The ratings were a filter of the log (?tipo=avaliacoes) before they had an address.
const toRatings = to => {
  const { tipo, ...query } = to.query;
  if (tipo !== RATINGS) return true;
  return {
    name: ACTIVITY_LOG_ROUTES.RATINGS,
    params: { accountId: to.params.accountId },
    query,
    replace: true,
  };
};

export const routes = [
  {
    path: 'activity-log',
    name: ACTIVITY_LOG_ROUTES.LOG,
    meta: { permissions: ['administrator'] },
    beforeEnter: toRatings,
    component: () => import('./ActivityLogPage.vue'),
  },
  {
    path: 'activity-log/ratings',
    name: ACTIVITY_LOG_ROUTES.RATINGS,
    meta: {
      permissions: ['administrator'],
      featureFlag: FEATURE_FLAGS.AI_AGENTS,
    },
    component: () => import('./ActivityLogPage.vue'),
  },
  {
    // Only one's own, whoever opens it (the API refuses who may not see them).
    path: 'activity-log/my-ratings',
    name: ACTIVITY_LOG_ROUTES.MY_RATINGS,
    meta: {
      permissions: ['administrator', 'agent', 'custom_role'],
      featureFlag: FEATURE_FLAGS.AI_AGENTS,
    },
    component: () => import('./MyRatingsPage.vue'),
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
