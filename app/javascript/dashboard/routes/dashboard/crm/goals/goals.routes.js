import { CRM_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export const GOALS_ROUTE = 'crm_goals';

// Who sees the CRM opens it: agents see their own row and the team total; only
// administrators change goals (the API enforces it too).
export const routes = [
  {
    path: 'crm/goals',
    name: GOALS_ROUTE,
    meta: {
      permissions: [...ROLES, CRM_PERMISSIONS],
      featureFlag: FEATURE_FLAGS.CRM_FUNNELS,
    },
    component: () => import('./CrmGoalsPage.vue'),
  },
];
