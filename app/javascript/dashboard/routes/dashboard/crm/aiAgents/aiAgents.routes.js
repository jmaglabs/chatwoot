import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import {
  KNOWLEDGE_TABS,
  MCP_ROUTE,
  MCP_SECTION_ID,
  OLD_TAB_ROUTES,
  ROUTES,
  knowledgeTab,
} from './helpers';

const administrators = {
  permissions: ['administrator'],
  featureFlag: FEATURE_FLAGS.AI_AGENTS,
};

// Old links to a tab of the AI agents page (?tab=) go to the page it became.
// The access for an external AI moved to Settings > Integrations > API e MCP.
export const redirectOldTab = to => {
  if (to.hash === `#${MCP_SECTION_ID}`) {
    return {
      name: MCP_ROUTE,
      params: { accountId: to.params.accountId },
      hash: to.hash,
      replace: true,
    };
  }
  const name = OLD_TAB_ROUTES[to.query?.tab];
  if (!name) return true;
  return { name, params: { accountId: to.params.accountId }, replace: true };
};

// The knowledge page always shows its tab in the address. No replace here:
// the redirect keeps the push of the menu click, so Back still returns to the
// page before (a guard with replace would drop that page from the history).
export const keepKnowledgeTab = to => {
  const aba = knowledgeTab(to.query);
  if (to.query?.aba === aba) return true;
  return {
    name: to.name,
    params: to.params,
    query: { ...to.query, aba },
    hash: to.hash,
  };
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
    path: 'ai-tools',
    name: ROUTES.TOOLS,
    meta: administrators,
    component: () => import('./pages/AiToolsIndexPage.vue'),
  },
  {
    path: 'ai-tools/new',
    name: ROUTES.TOOL_NEW,
    meta: administrators,
    component: () => import('./pages/AiToolFormPage.vue'),
  },
  {
    path: 'ai-tools/:toolId(\\d+)',
    name: ROUTES.TOOL_EDIT,
    meta: administrators,
    component: () => import('./pages/AiToolFormPage.vue'),
  },
  {
    path: 'ai-knowledge',
    name: ROUTES.KNOWLEDGE,
    meta: administrators,
    beforeEnter: keepKnowledgeTab,
    component: () => import('./pages/AiKnowledgePage.vue'),
  },
  {
    // The company memory had its own page: it is a tab of the knowledge page now.
    path: 'ai-memory',
    name: ROUTES.MEMORY,
    meta: administrators,
    redirect: to => ({
      name: ROUTES.KNOWLEDGE,
      params: to.params,
      query: { aba: KNOWLEDGE_TABS.MEMORY },
    }),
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
