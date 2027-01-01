import { createMemoryHistory, createRouter } from 'vue-router';
import { routes as alertRoutes } from '../alerts.routes';
import { routes as attendanceRoutes } from '../../attendance/attendance.routes';
import { routes as caseRoutes } from '../../supportCaseRoutes';
import { routes as needsYouRoutes } from '../../../needsYou/needsYou.routes';

const makeRouter = () =>
  createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId',
        component: { template: '<router-view />' },
        children: [
          ...[
            ...alertRoutes,
            ...attendanceRoutes,
            ...caseRoutes,
            ...needsYouRoutes,
          ].map(route =>
            route.component
              ? { ...route, component: { template: '<div />' } }
              : route
          ),
          {
            path: 'ai-activity',
            name: 'crm_ai_activity',
            component: { template: '<div />' },
          },
        ],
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
    ['crm/alerts', { tab: 'guidance' }],
    ['crm/alerts?tab=open&type=handoff', { tab: 'guidance', type: 'handoff' }],
    ['crm/alerts?tab=acknowledged', { tab: 'mine' }],
    ['crm/cases', { tab: 'guidance', type: 'case' }],
  ])('opens %s on the matching tab', async (address, query) => {
    const route = await open(`/app/accounts/3/${address}`);

    expect(route.name).toBe('needs_you');
    expect(route.path).toBe('/app/accounts/3/needs-you');
    expect(route.query).toEqual(query);
  });

  it('opens what was released on Uso e auditoria da IA > Auditoria > Histórico', async () => {
    const route = await open(
      '/app/accounts/3/crm/alerts?tab=released&type=case&conversation=50'
    );

    expect(route.name).toBe('crm_ai_activity');
    expect(route.path).toBe('/app/accounts/3/ai-activity');
    expect(route.query).toEqual({
      type: 'case',
      conversation: '50',
      aba: 'historico',
    });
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
