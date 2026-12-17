import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export const ALERTS_ROUTE = 'crm_alerts';

export const routes = [
  {
    path: 'crm/alerts',
    name: ALERTS_ROUTE,
    meta: {
      permissions: ['administrator', 'agent'],
      featureFlag: FEATURE_FLAGS.AI_AGENTS,
    },
    component: () => import('./CrmAlertsPage.vue'),
  },
];
