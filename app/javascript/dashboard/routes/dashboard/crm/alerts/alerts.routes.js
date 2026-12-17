export const ALERTS_ROUTE = 'crm_alerts';

export const routes = [
  {
    path: 'crm/alerts',
    name: ALERTS_ROUTE,
    meta: { permissions: ['administrator', 'agent'] },
    component: () => import('./CrmAlertsPage.vue'),
  },
];
