import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export const GOALS_ROUTE = 'crm_goals';

// Everyone opens it: agents see their own row and the team total; only
// administrators change goals (the API enforces it too).
export const routes = [
  {
    path: 'crm/goals',
    name: GOALS_ROUTE,
    meta: {
      permissions: ['administrator', 'agent', 'custom_role'],
      featureFlag: FEATURE_FLAGS.CRM_FUNNELS,
    },
    component: () => import('./CrmGoalsPage.vue'),
  },
];
