export const ACTIVITY_ROUTE = 'crm_activity';

export const routes = [
  {
    path: 'crm/activity',
    name: ACTIVITY_ROUTE,
    meta: { permissions: ['administrator'] },
    component: () => import('./CrmActivityPage.vue'),
  },
];
