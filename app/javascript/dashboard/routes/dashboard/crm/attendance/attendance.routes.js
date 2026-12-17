export const ATTENDANCE_ROUTE = 'crm_attendance';

// The Radar de respostas is now the "Atrasadas" tab of Atendimento; its old
// address keeps working (saved links, bookmarks).
export const routes = [
  {
    path: 'crm/radar',
    name: 'crm_radar',
    redirect: to => ({
      name: ATTENDANCE_ROUTE,
      params: to.params,
      query: { ...to.query, tab: 'late' },
    }),
  },
  {
    path: 'crm/attendance',
    name: ATTENDANCE_ROUTE,
    meta: { permissions: ['administrator', 'agent'] },
    component: () => import('./CrmAttendancePage.vue'),
  },
];
