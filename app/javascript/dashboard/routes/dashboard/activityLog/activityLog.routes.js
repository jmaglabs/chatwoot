import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import {
  ATTENDANCE_PERMISSIONS,
  REPORTS_PERMISSIONS,
} from 'dashboard/constants/permissions';
import { AI_TEAM, RATINGS } from './filters';

export const ACTIVITY_LOG_ROUTES = {
  LOG: 'activity_log',
  RATINGS: 'activity_log_ratings',
  RATING: 'activity_log_rating',
  MY_RATINGS: 'activity_log_my_ratings',
  AI_TEAM: 'activity_log_ai_team',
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

// The choices of "O que mostrar" with an address of their own. The ratings were
// a filter of the log (?tipo=avaliacoes) before they had one.
const OWN_ADDRESS = {
  [RATINGS]: ACTIVITY_LOG_ROUTES.RATINGS,
  [AI_TEAM]: ACTIVITY_LOG_ROUTES.AI_TEAM,
};
const toOwnAddress = to => {
  const { tipo, ...query } = to.query;
  if (!OWN_ADDRESS[tipo]) return true;
  return {
    name: OWN_ADDRESS[tipo],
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
    beforeEnter: toOwnAddress,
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
    // What the Equipe de IA answered, did and proposed. It opens for who may
    // use the Central: administrators see the whole account, the others only
    // what they asked (the API filters it) and nothing else of the log.
    path: 'activity-log/ai-team',
    name: ACTIVITY_LOG_ROUTES.AI_TEAM,
    meta: {
      permissions: [
        'administrator',
        REPORTS_PERMISSIONS,
        'contact_edit',
        ATTENDANCE_PERMISSIONS,
      ],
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
  // It was a tab of the Equipe de IA.
  {
    path: 'ai-team/activity',
    redirect: to => ({
      name: ACTIVITY_LOG_ROUTES.AI_TEAM,
      params: { accountId: to.params.accountId },
      query: to.query,
    }),
  },
  { path: 'settings/audit-logs', redirect: fromAuditLog },
  { path: 'settings/audit-logs/list', redirect: fromAuditLog },
];
