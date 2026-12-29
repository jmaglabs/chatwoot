import { createMemoryHistory, createRouter } from 'vue-router';
import { routes } from '../activityLog.routes';

const router = createRouter({
  history: createMemoryHistory(),
  routes: routes.map(route => ({
    ...route,
    path: `/accounts/:accountId/${route.path}`,
    ...(route.component && { component: { template: '<div />' } }),
  })),
});
const open = async path => {
  await router.push(`/accounts/1/${path}`);
  return router.currentRoute.value;
};

describe('routes of Registro de atividades', () => {
  it.each([
    ['settings/audit-logs', '/accounts/1/activity-log?tipo=configuracoes'],
    [
      'settings/audit-logs/list?q=ana&type=Inbox&page=2',
      '/accounts/1/activity-log?tipo=configuracoes&busca=ana&evento=Inbox',
    ],
    ['crm/activity', '/accounts/1/activity-log?tipo=vendas'],
  ])('takes the old address %s to the new page', async (path, address) => {
    expect((await open(path)).fullPath).toBe(address);
  });

  it('gives each rating an address, open to who was rated too', async () => {
    const rating = await open('activity-log/ratings/55');
    expect(rating.name).toBe('activity_log_rating');
    expect(rating.params.reviewId).toBe('55');
    expect(rating.meta.permissions).toContain('agent');
    expect((await open('activity-log')).meta.permissions).toEqual([
      'administrator',
    ]);
  });
});
