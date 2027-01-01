import { EVERYONE } from 'dashboard/constants/permissions';

export const NEEDS_YOU_ROUTE = 'needs_you';

// Open to everyone: each tab and group of the page asks for its own permission.
export const routes = [
  {
    path: 'needs-you',
    name: NEEDS_YOU_ROUTE,
    meta: { permissions: EVERYONE },
    component: () => import('../crm/attendance/CrmAttendancePage.vue'),
  },
];
