import { ROUTES } from './helpers/constants';

// Follow-up flows are configured by administrators only.
const administrators = { permissions: ['administrator'] };

export const routes = [
  {
    path: 'crm/followups',
    name: ROUTES.INDEX,
    meta: administrators,
    component: () => import('./pages/FollowupsListPage.vue'),
  },
  {
    path: 'crm/followups/new',
    name: ROUTES.NEW,
    meta: administrators,
    component: () => import('./pages/FollowupBuilderPage.vue'),
  },
  {
    path: 'crm/followups/:flowId(\\d+)',
    name: ROUTES.BUILDER,
    meta: administrators,
    component: () => import('./pages/FollowupBuilderPage.vue'),
  },
];
