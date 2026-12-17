import { FEATURE_FLAGS } from 'dashboard/featureFlags';

// Cases live in the Central de alertas (crm_alerts) next to the AI handoffs;
// only the AI agent opens them. The old addresses still work: the list goes to
// the alerts filtered by cases, a case goes to its page under alerts, and the
// manual "open a case" page is gone.
export const CASE_ROUTE = 'crm_alert_case';

const toAlerts = to => ({
  name: 'crm_alerts',
  params: to.params,
  query: { ...to.query, type: 'case' },
});

export const routes = [
  { path: 'crm/cases', name: 'crm_cases', redirect: toAlerts },
  { path: 'crm/cases/new', name: 'crm_case_new', redirect: toAlerts },
  {
    path: 'crm/cases/:caseId',
    name: 'crm_case',
    redirect: to => ({ name: CASE_ROUTE, params: to.params }),
  },
  {
    path: 'crm/alerts/cases/:caseId',
    name: CASE_ROUTE,
    meta: {
      permissions: ['administrator', 'agent'],
      featureFlag: FEATURE_FLAGS.SUPPORT_CASES,
    },
    component: () => import('./SupportCaseDetails.vue'),
  },
];
