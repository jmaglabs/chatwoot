import { createMemoryHistory, createRouter } from 'vue-router';
import { routes } from '../aiAgents.routes';
import { routes as teamRoutes } from '../../aiTeam/aiTeam.routes';
import crmAiRoutes from '../../../settings/crmAi/crmAi.routes';

vi.mock('../../../settings/SettingsWrapper.vue', () => ({ default: {} }));
vi.mock('../../../settings/crmAi/AiSettingsPage.vue', () => ({ default: {} }));

const page = { template: '<div />' };
const base = '/app/accounts/7';

const buildRouter = () =>
  createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/', component: page },
      ...[...routes, ...teamRoutes].map(route => ({
        ...route,
        path: `/app/accounts/:accountId/${route.path}`,
        component: page,
      })),
      {
        path: `${base}/crm/attendance`,
        name: 'crm_attendance',
        component: page,
      },
      { path: `${base}/settings/ai`, name: 'settings_ai', component: page },
      {
        path: `${base}/settings/integrations/api-mcp`,
        name: 'settings_integrations_api_mcp',
        component: page,
      },
      crmAiRoutes.routes.find(route => route.name === 'crm_ai_settings_index'),
    ],
  });

const open = async path => {
  const router = buildRouter();
  await router.push(`${base}/${path}`);
  return router.currentRoute.value;
};

describe('AI agent routes', () => {
  it('sends the old address of the comment agent to the Equipe de IA', async () => {
    const route = await open('ai-agents/comments?x=1');

    expect(route.name).toBe('crm_ai_comment_agent');
    expect(route.path).toBe(`${base}/ai-team/relationship`);
    expect(route.query).toEqual({ x: '1' });
  });

  it.each([
    ['ai-team/relationship', 'crm_ai_comment_agent'],
    ['ai-agents', 'crm_ai_agents_index'],
    ['ai-agents/new', 'crm_ai_agents_new'],
    ['ai-agents/3', 'crm_ai_agents_edit'],
    ['ai-routers', 'crm_ai_routers_index'],
    ['ai-routers/new', 'crm_ai_routers_new'],
    ['ai-routers/2', 'crm_ai_routers_edit'],
    ['ai-knowledge', 'crm_ai_knowledge'],
  ])('opens %s with its own address', async (path, name) => {
    const route = await open(path);

    expect(route.name).toBe(name);
    // Also for the roles with ai_agent_manage.
    expect(route.meta).toEqual({
      permissions: ['administrator', 'ai_agent_manage'],
      featureFlag: 'ai_agents',
    });
  });

  it.each([
    ['ai-tools', 'crm_ai_tools_index'],
    ['ai-tools/new', 'crm_ai_tools_new'],
    ['setup', 'crm_setup'],
  ])('keeps %s with administrators', async (path, name) => {
    const route = await open(path);

    expect(route.name).toBe(name);
    expect(route.meta.permissions).toEqual(['administrator']);
  });

  it('opens Uso e auditoria da IA to attendants too, for their own summary', async () => {
    const route = await open('ai-activity?aba=resumo');

    expect(route.name).toBe('crm_ai_activity');
    // The page shows an attendant only their summary, when it is shared.
    expect(route.meta).toEqual({
      permissions: ['administrator', 'agent', 'custom_role'],
      featureFlag: 'ai_agents',
    });
  });

  it.each([
    ['ai-agents?tab=agents', 'crm_ai_agents_index', '/ai-agents?tab=agents'],
    ['ai-agents?tab=knowledge', 'crm_ai_knowledge', '/ai-knowledge?aba=tudo'],
    ['ai-knowledge', 'crm_ai_knowledge', '/ai-knowledge?aba=tudo'],
    ['ai-knowledge?aba=nada', 'crm_ai_knowledge', '/ai-knowledge?aba=tudo'],
    ['ai-knowledge?aba=base', 'crm_ai_knowledge', '/ai-knowledge?aba=base'],
    [
      'ai-knowledge?aba=aprovar',
      'crm_ai_knowledge',
      '/ai-knowledge?aba=aprovar',
    ],
    [
      'ai-knowledge?aba=memoria',
      'crm_ai_knowledge',
      '/ai-knowledge?aba=memoria',
    ],
    ['ai-memory', 'crm_ai_knowledge', '/ai-knowledge?aba=memoria'],
    ['ai-activity', 'crm_ai_activity', '/ai-activity?aba=resumo'],
    ['ai-activity?aba=nada', 'crm_ai_activity', '/ai-activity?aba=resumo'],
    ['ai-activity?aba=custos', 'crm_ai_activity', '/ai-activity?aba=custos'],
    [
      'ai-activity?aba=conversas',
      'crm_ai_activity',
      '/ai-activity?aba=conversas',
    ],
    // Em segundo plano is a view of Execuções now.
    [
      'ai-activity?aba=segundo-plano',
      'crm_ai_activity',
      '/ai-activity?aba=execucoes&ver=segundo-plano',
    ],
    // Relatório and Evolução are both in Resumo do dia now.
    ['ai-activity?aba=evolucao', 'crm_ai_activity', '/ai-activity?aba=resumo'],
    // Auditoria da IA is the same page.
    ['ai-audit', 'crm_ai_activity', '/ai-activity?aba=resumo'],
    ['ai-audit?aba=nada', 'crm_ai_activity', '/ai-activity?aba=resumo'],
    // Critérios opens the audit setup window over Resumo do dia.
    [
      'ai-audit?aba=criterios',
      'crm_ai_activity',
      '/ai-activity?aba=resumo&configurar=1',
    ],
    ['ai-audit?aba=evolucao', 'crm_ai_activity', '/ai-activity?aba=resumo'],
    [
      'ai-audit?aba=relatorio&dia=2026-12-19',
      'crm_ai_activity',
      '/ai-activity?aba=resumo&dia=2026-12-19',
    ],
    ['ai-audit/conversations', 'crm_ai_activity', '/ai-activity?aba=conversas'],
    // Histórico came from Atendimento: a tab of the Auditoria block.
    ['ai-history', 'crm_ai_activity', '/ai-activity?aba=historico'],
    [
      'ai-activity?aba=historico&type=case',
      'crm_ai_activity',
      '/ai-activity?aba=historico&type=case',
    ],
    ['ai-runs', 'crm_ai_activity', '/ai-activity?aba=execucoes'],
    [
      'ai-runs?failures=1&agent=3',
      'crm_ai_activity',
      '/ai-activity?failures=1&agent=3&aba=execucoes',
    ],
    ['ai-usage', 'crm_ai_activity', '/ai-activity?aba=custos'],
    ['ai-agents?tab=costs', 'crm_ai_activity', '/ai-activity?aba=custos'],
    [
      'ai-agents?tab=handoffs',
      'crm_attendance',
      '/crm/attendance?tab=guidance',
    ],
    ['ai-agents?tab=provider', 'settings_ai', '/settings/ai'],
    [
      'ai-agents#external-ai',
      'settings_integrations_api_mcp',
      '/settings/integrations/api-mcp#external-ai',
    ],
    ['settings/crm-ai', 'crm_ai_activity', '/ai-activity?aba=custos'],
  ])('keeps the old address %s working', async (path, name, address) => {
    const route = await open(path);

    expect(route.name).toBe(name);
    expect(route.fullPath).toBe(`${base}${address}`);
  });

  it.each([
    ['ai-knowledge', '/ai-knowledge?aba=tudo'],
    ['ai-memory', '/ai-knowledge?aba=memoria'],
    ['ai-activity', '/ai-activity?aba=resumo'],
    ['ai-usage', '/ai-activity?aba=custos'],
    ['ai-audit', '/ai-activity?aba=resumo'],
    ['ai-audit/conversations', '/ai-activity?aba=conversas'],
    ['ai-history', '/ai-activity?aba=historico'],
  ])(
    'keeps the page before in the history when opening %s',
    async (path, address) => {
      const router = buildRouter();
      await router.push(`${base}/alerts`);
      await router.push(`${base}/ai-agents`);
      await router.push(`${base}/${path}`);
      expect(router.currentRoute.value.fullPath).toBe(`${base}${address}`);

      router.back();
      await new Promise(resolve => {
        router.afterEach(() => resolve());
      });
      expect(router.currentRoute.value.fullPath).toBe(`${base}/ai-agents`);
    }
  );
});
