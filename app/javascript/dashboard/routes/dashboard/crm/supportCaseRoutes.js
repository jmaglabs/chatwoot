import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { ATTENDANCE_ROUTE } from './attendance/attendance.routes';

// Cases live in Atendimento, merged into the card of their conversation; only
// the AI agent opens them. The old addresses still work: the list goes to
// Atendimento filtered by cases, a case goes to its page under Atendimento,
// and the manual "open a case" page is gone.
export const CASE_ROUTE = 'crm_attendance_case';

const toCases = to => ({
  name: ATTENDANCE_ROUTE,
  params: to.params,
  query: { ...to.query, tab: 'guidance', type: 'case' },
});

const toCase = to => ({ name: CASE_ROUTE, params: to.params });

export const routes = [
  { path: 'crm/cases', name: 'crm_cases', redirect: toCases },
  { path: 'crm/cases/new', name: 'crm_case_new', redirect: toCases },
  { path: 'crm/cases/:caseId', name: 'crm_case', redirect: toCase },
  {
    path: 'crm/alerts/cases/:caseId',
    name: 'crm_alert_case',
    redirect: toCase,
  },
  {
    path: 'crm/attendance/cases/:caseId',
    name: CASE_ROUTE,
    meta: {
      permissions: ['administrator', 'agent', 'custom_role'],
      featureFlag: FEATURE_FLAGS.SUPPORT_CASES,
    },
    component: () => import('./SupportCaseDetails.vue'),
  },
];
