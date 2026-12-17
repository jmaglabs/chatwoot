import { FEATURE_FLAGS } from 'dashboard/featureFlags';

const meta = {
  permissions: ['administrator', 'agent'],
  featureFlag: FEATURE_FLAGS.SUPPORT_CASES,
};

export const routes = [
  {
    path: 'crm/cases',
    name: 'crm_cases',
    meta,
    component: () => import('./SupportCases.vue'),
  },
  {
    path: 'crm/cases/new',
    name: 'crm_case_new',
    meta,
    component: () => import('./SupportCaseDetails.vue'),
  },
  {
    path: 'crm/cases/:caseId',
    name: 'crm_case',
    meta,
    component: () => import('./SupportCaseDetails.vue'),
  },
];
