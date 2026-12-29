import { createMemoryHistory, createRouter } from 'vue-router';
import { routes, ATTENDANCE_ROUTE } from '../attendance.routes';

const makeRouter = () =>
  createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId',
        component: { template: '<router-view />' },
        children: [
          ...routes.map(route =>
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

    expect(router.currentRoute.value.name).toBe(ATTENDANCE_ROUTE);
    expect(router.currentRoute.value.params).toEqual({ accountId: '3' });
    expect(router.currentRoute.value.query).toEqual({
      from: 'bookmark',
      tab: 'late',
    });
    expect(router.currentRoute.value.path).toBe(
      '/app/accounts/3/crm/attendance'
    );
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

  it('keeps the other tabs on Atendimento', async () => {
    const router = makeRouter();
    await router.push('/app/accounts/3/crm/attendance?tab=mine');

    expect(router.currentRoute.value.name).toBe(ATTENDANCE_ROUTE);
    expect(router.currentRoute.value.query).toEqual({ tab: 'mine' });
  });

  it('opens the attendance page to the fixed roles and to who has it in the role', () => {
    const page = routes.find(route => route.name === ATTENDANCE_ROUTE);
    expect(page.meta.permissions).toEqual([
      'agent',
      'administrator',
      'attendance_view',
    ]);
  });
});
