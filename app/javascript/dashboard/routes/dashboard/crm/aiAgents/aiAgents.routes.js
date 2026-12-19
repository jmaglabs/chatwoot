import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { OLD_TAB_ROUTES, ROUTES } from './helpers';

const administrators = {
  permissions: ['administrator'],
  featureFlag: FEATURE_FLAGS.AI_AGENTS,
};

// Old links to a tab of the AI agents page (?tab=) go to the page it became.
export const redirectOldTab = to => {
  const name = OLD_TAB_ROUTES[to.query?.tab];
  if (!name) return true;
  return { name, params: { accountId: to.params.accountId }, replace: true };
};

export const routes = [
  {
    path: 'ai-agents',
    name: ROUTES.INDEX,
    meta: administrators,
    beforeEnter: redirectOldTab,
    component: () => import('./pages/AiAgentsIndexPage.vue'),
  },
  {
    path: 'ai-agents/new',
    name: ROUTES.NEW,
    meta: administrators,
    component: () => import('./pages/AiAgentFormPage.vue'),
  },
  {
    path: 'ai-agents/:agentId(\\d+)',
    name: ROUTES.EDIT,
    meta: administrators,
    component: () => import('./pages/AiAgentFormPage.vue'),
  },
  {
    path: 'ai-routers',
    name: ROUTES.ROUTERS,
    meta: administrators,
    component: () => import('./pages/AiRoutersIndexPage.vue'),
  },
  {
    path: 'ai-routers/new',
    name: ROUTES.ROUTER_NEW,
    meta: administrators,
    component: () => import('./pages/AiRouterFormPage.vue'),
  },
  {
    path: 'ai-routers/:routerId(\\d+)',
    name: ROUTES.ROUTER_EDIT,
    meta: administrators,
    component: () => import('./pages/AiRouterFormPage.vue'),
  },
  {
    path: 'ai-knowledge',
    name: ROUTES.KNOWLEDGE,
    meta: administrators,
    component: () => import('./pages/AiKnowledgePage.vue'),
  },
  {
    path: 'ai-memory',
    name: ROUTES.MEMORY,
    meta: administrators,
    component: () => import('./pages/AiCompanyMemoryPage.vue'),
  },
  {
    path: 'ai-runs',
    name: ROUTES.RUNS,
    meta: administrators,
    component: () => import('./pages/AiRunsPage.vue'),
  },
  {
    path: 'ai-usage',
    name: ROUTES.USAGE,
    meta: administrators,
    component: () => import('./pages/AiUsagePage.vue'),
  },
];
