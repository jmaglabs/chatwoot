export const ATTENDANCE_ROUTE = 'crm_attendance';

export const routes = [
  {
    path: 'crm/attendance',
    name: ATTENDANCE_ROUTE,
    meta: { permissions: ['administrator', 'agent'] },
    component: () => import('./CrmAttendancePage.vue'),
  },
];
