import { createMemoryHistory, createRouter } from 'vue-router';
import { routes } from '../activityLog.routes';

const router = createRouter({
  history: createMemoryHistory(),
  routes: [
    { path: '/', component: { template: '<div />' } },
    ...routes.map(route => ({
      ...route,
      path: `/accounts/:accountId/${route.path}`,
      ...(route.component && { component: { template: '<div />' } }),
    })),
  ],
});
const open = async path => {
  await router.push('/');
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
    [
      'activity-log?tipo=avaliacoes&nota=baixa',
      '/accounts/1/activity-log/ratings?nota=baixa',
    ],
    ['ai-team/activity', '/accounts/1/activity-log/ai-team'],
    [
      'activity-log?tipo=equipe&situacao=proposed',
      '/accounts/1/activity-log/ai-team?situacao=proposed',
    ],
  ])('takes the old address %s to the new page', async (path, address) => {
    expect((await open(path)).fullPath).toBe(address);
  });

  it('gives the ratings an address, for administrators with AI agents', async () => {
    const ratings = await open('activity-log/ratings');
    expect(ratings.name).toBe('activity_log_ratings');
    expect(ratings.meta).toEqual({
      permissions: ['administrator'],
      featureFlag: 'ai_agents',
    });
  });

  it('opens the Equipe de IA list to who may use the Central', async () => {
    const team = await open('activity-log/ai-team');
    expect(team.name).toBe('activity_log_ai_team');
    expect(team.meta).toEqual({
      permissions: [
        'administrator',
        'report_manage',
        'contact_edit',
        'attendance_view',
      ],
      featureFlag: 'ai_agents',
    });
  });

  it("gives one's own ratings an address for the whole team", async () => {
    const mine = await open('activity-log/my-ratings');
    expect(mine.name).toBe('activity_log_my_ratings');
    expect(mine.meta).toEqual({
      permissions: ['administrator', 'agent', 'custom_role'],
      featureFlag: 'ai_agents',
    });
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
