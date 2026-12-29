import { ATTENDANCE_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';
import { ACTIVITY_TABS, ROUTES as AI_ROUTES } from '../aiAgents/helpers';

export const ATTENDANCE_ROUTE = 'crm_attendance';

// The Histórico of Atendimento moved to Uso e auditoria da IA (tab
// Histórico). Old links (?tab=history, the bell, notifications) open it there,
// keeping the type and conversation filters.
export const historyLocation = to => {
  const { tab, ...query } = to.query || {};
  return {
    name: AI_ROUTES.ACTIVITY,
    params: to.params,
    query: { ...query, aba: ACTIVITY_TABS.HISTORY },
  };
};

const leaveHistory = to =>
  to.query?.tab === 'history' ? historyLocation(to) : true;

// The Radar de respostas is now the "Espera" filter of Atendimento; its old address
// keeps working (saved links, bookmarks): ?tab=late opens the first tab with late ones.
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
    meta: { permissions: [...ROLES, ATTENDANCE_PERMISSIONS] },
    beforeEnter: leaveHistory,
    component: () => import('./CrmAttendancePage.vue'),
  },
];
