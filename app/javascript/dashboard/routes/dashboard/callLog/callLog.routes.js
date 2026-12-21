export const CALL_LOG_ROUTE = 'call_log';

// "Ligações": every call of the account in one list. It only reads what is
// already stored, so it stays open also when a kind of call is turned off.
export const routes = [
  {
    path: 'calls',
    name: CALL_LOG_ROUTE,
    meta: { permissions: ['administrator', 'agent', 'custom_role'] },
    component: () => import('./CallLogPage.vue'),
  },
];
