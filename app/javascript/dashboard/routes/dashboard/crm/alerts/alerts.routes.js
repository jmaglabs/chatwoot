import {
  ATTENDANCE_ROUTE,
  historyLocation,
} from '../attendance/attendance.routes';

// The Central de alertas became part of Atendimento. Its address keeps working
// (saved links, the bell, notifications): it opens the matching tab, keeping
// the type and conversation filters. The tabs of the old page were "open",
// "acknowledged" and "released"; what was released (the history) is in Uso e
// auditoria da IA > Auditoria > Histórico now.
export const ALERTS_ROUTE = 'crm_alerts';

const OLD_TABS = { open: 'guidance', acknowledged: 'mine' };

export const alertsToAttendance = to => {
  const { tab, ...query } = to.query || {};
  if (tab === 'released') return historyLocation(to);
  return {
    name: ATTENDANCE_ROUTE,
    params: to.params,
    query: { ...query, tab: OLD_TABS[tab] || 'guidance' },
  };
};

export const routes = [
  { path: 'crm/alerts', name: ALERTS_ROUTE, redirect: alertsToAttendance },
];
