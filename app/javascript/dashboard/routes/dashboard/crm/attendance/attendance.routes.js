import { ATTENDANCE_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';
import { ACTIVITY_TABS, ROUTES as AI_ROUTES } from '../aiAgents/helpers';
import { NEEDS_YOU_ROUTE } from '../../needsYou/needsYou.routes';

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

// Atendimento is now part of "Precisa de você". Its address (and name) keep
// working, on the same tab: saved links, notifications, the old Central de
// alertas. Without a tab it opens the Fila, as before.
const toNeedsYou = to => {
  if (to.query?.tab === 'history') return historyLocation(to);

  const asked = ['handoff', 'case'].includes(to.query?.type);
  const tab = to.query?.tab || (asked ? 'guidance' : 'queue');
  return {
    name: NEEDS_YOU_ROUTE,
    params: to.params,
    query: { ...to.query, tab },
  };
};

// The Radar de respostas is the "Espera" filter of the conversations; its old address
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
    redirect: toNeedsYou,
  },
];
