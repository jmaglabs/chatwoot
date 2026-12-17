import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export const ACTIVITY_ROUTE = 'crm_activity';

export const routes = [
  {
    path: 'crm/activity',
    name: ACTIVITY_ROUTE,
    meta: {
      permissions: ['administrator'],
      featureFlag: FEATURE_FLAGS.CRM_FUNNELS,
    },
    component: () => import('./CrmActivityPage.vue'),
  },
];
