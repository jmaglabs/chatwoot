import { createMemoryHistory, createRouter } from 'vue-router';
import { routes as alertRoutes } from '../alerts.routes';
import { routes as attendanceRoutes } from '../../attendance/attendance.routes';
import { routes as caseRoutes } from '../../supportCaseRoutes';

const makeRouter = () =>
  createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId',
        component: { template: '<router-view />' },
        children: [...alertRoutes, ...attendanceRoutes, ...caseRoutes].map(
          route =>
            route.component
              ? { ...route, component: { template: '<div />' } }
              : route
        ),
      },
    ],
  });

const open = async address => {
  const router = makeRouter();
  await router.push(address);
  const { name, path, query, params } = router.currentRoute.value;
  return { name, path, query, params };
};

describe('old Central de alertas addresses', () => {
  it.each([
    ['crm/alerts', {}],
    ['crm/alerts?tab=open&type=handoff', { type: 'handoff' }],
    ['crm/alerts?tab=acknowledged', { tab: 'mine' }],
    [
      'crm/alerts?tab=released&type=case&conversation=50',
      { tab: 'history', type: 'case', conversation: '50' },
    ],
    ['crm/cases', { type: 'case' }],
  ])('opens %s on the matching Atendimento tab', async (address, query) => {
    const route = await open(`/app/accounts/3/${address}`);

    expect(route.name).toBe('crm_attendance');
    expect(route.path).toBe('/app/accounts/3/crm/attendance');
    expect(route.query).toEqual(query);
  });

  it.each(['crm/alerts/cases/7', 'crm/cases/7'])(
    'opens the case of %s inside Atendimento',
    async address => {
      const route = await open(`/app/accounts/3/${address}`);

      expect(route.name).toBe('crm_attendance_case');
      expect(route.path).toBe('/app/accounts/3/crm/attendance/cases/7');
      expect(route.params).toEqual({ accountId: '3', caseId: '7' });
    }
  );
});
