import { ROUTES as AI_ROUTES } from '../aiAgents/helpers';
import { AUDIT_TABS } from '../aiAgents/audit';

export const ATTENDANCE_ROUTE = 'crm_attendance';

// The Histórico of Atendimento moved to Uso e auditoria da IA (Auditoria >
// Histórico). Old links (?tab=history, the bell, notifications) open it there,
// keeping the type and conversation filters.
export const historyLocation = to => {
  const { tab, ...query } = to.query || {};
  return {
    name: AI_ROUTES.ACTIVITY,
    params: to.params,
    query: { ...query, aba: AUDIT_TABS.HISTORY },
  };
};

const leaveHistory = to =>
  to.query?.tab === 'history' ? historyLocation(to) : true;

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
    beforeEnter: leaveHistory,
    component: () => import('./CrmAttendancePage.vue'),
  },
];
