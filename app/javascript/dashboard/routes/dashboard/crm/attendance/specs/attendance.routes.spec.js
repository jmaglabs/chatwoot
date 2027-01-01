import { createMemoryHistory, createRouter } from 'vue-router';
import { routes, ATTENDANCE_ROUTE } from '../attendance.routes';
import {
  routes as needsYouRoutes,
  NEEDS_YOU_ROUTE,
} from '../../../needsYou/needsYou.routes';

const makeRouter = () =>
  createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId',
        component: { template: '<router-view />' },
        children: [
          ...[...routes, ...needsYouRoutes].map(route =>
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

describe('attendance routes', () => {
  it('sends the old Radar de respostas address to the late conversations', async () => {
    const router = makeRouter();
    await router.push('/app/accounts/3/crm/radar?from=bookmark');

    expect(router.currentRoute.value.name).toBe(NEEDS_YOU_ROUTE);
    expect(router.currentRoute.value.params).toEqual({ accountId: '3' });
    expect(router.currentRoute.value.query).toEqual({
      from: 'bookmark',
      tab: 'late',
    });
    expect(router.currentRoute.value.path).toBe('/app/accounts/3/needs-you');
  });

  it('sends the old Histórico tab to Uso e auditoria da IA > Auditoria > Histórico', async () => {
    const router = makeRouter();
    await router.push(
      '/app/accounts/3/crm/attendance?tab=history&type=case&conversation=50'
    );

    expect(router.currentRoute.value.name).toBe('crm_ai_activity');
    expect(router.currentRoute.value.params).toEqual({ accountId: '3' });
    expect(router.currentRoute.value.query).toEqual({
      type: 'case',
      conversation: '50',
      aba: 'historico',
    });
  });

  it.each([
    ['?tab=mine', { tab: 'mine' }],
    ['?tab=team&assignee_id=9', { tab: 'team', assignee_id: '9' }],
    ['', { tab: 'queue' }],
    ['?type=case', { tab: 'guidance', type: 'case' }],
    ['?conversation=50', { tab: 'queue', conversation: '50' }],
  ])(
    'opens crm/attendance%s on the same tab of Precisa de você',
    async (search, query) => {
      const router = makeRouter();
      await router.push(`/app/accounts/3/crm/attendance${search}`);

      expect(router.currentRoute.value.name).toBe(NEEDS_YOU_ROUTE);
      expect(router.currentRoute.value.query).toEqual(query);
    }
  );

  it('keeps the old address for the fixed roles and who has it in the role', () => {
    const page = routes.find(route => route.name === ATTENDANCE_ROUTE);
    expect(page.meta.permissions).toEqual([
      'agent',
      'administrator',
      'attendance_view',
    ]);
  });
});
