import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { AI_AGENT_PERMISSIONS } from 'dashboard/constants/permissions';
import {
  ACTIVITY_TABS,
  KNOWLEDGE_TABS,
  MCP_ROUTE,
  MCP_SECTION_ID,
  OLD_TAB_ROUTES,
  ROUTES,
  activityQuery,
  knowledgeTab,
} from './helpers';

const administrators = {
  permissions: ['administrator'],
  featureFlag: FEATURE_FLAGS.AI_AGENTS,
};

// The agents, routers, knowledge and memory also open for the roles with
// ai_agent_manage. The tools page stays with administrators, like the AI
// settings: a tool sends data to other systems (an agent form only lists them).
const managers = {
  permissions: ['administrator', AI_AGENT_PERMISSIONS],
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
  return {
    name,
    params: { accountId: to.params.accountId },
    // What the AI passed on is one tab of Atendimento.
    ...(to.query.tab === 'handoffs' && { query: { tab: 'guidance' } }),
    replace: true,
  };
};

// A page with tabs always shows its tab in the address. No replace here: the
// redirect keeps the push of the menu click, so Back still returns to the page
// before (a guard with replace would drop that page from the history).
const keepTab = tabOf => to => {
  const aba = tabOf(to.query);
  if (to.query?.aba === aba) return true;
  return {
    name: to.name,
    params: to.params,
    query: { ...to.query, aba },
    hash: to.hash,
  };
};
export const keepKnowledgeTab = keepTab(knowledgeTab);
// Uso e auditoria da IA also turns a tab of before into the new one (the
// criteria open the audit dialog, Em segundo plano is a view of Execuções).
export const keepActivityTab = to => {
  const query = activityQuery(to.query);
  if (Object.keys(query).every(key => query[key] === to.query?.[key])) {
    return true;
  }
  return { name: to.name, params: to.params, query, hash: to.hash };
};

// An old page that became a tab: its address opens the tab, with its filters.
const toTab = (name, aba) => to => ({
  name,
  params: to.params,
  query: { ...to.query, aba },
  hash: to.hash,
});

export const routes = [
  {
    // Configuração inicial: opens by itself on the first visit of an
    // administrator (see shouldOpenSetup) and from the AI agents page.
    path: 'setup',
    name: ROUTES.SETUP,
    meta: administrators,
    component: () => import('../setup/SetupPage.vue'),
  },
  {
    // The full step-by-step guide to turn the AI on, the same for every
    // account. Linked from the last setup step and the empty agents list.
    path: 'setup/guide',
    name: ROUTES.SETUP_GUIDE,
    meta: administrators,
    component: () => import('../setup/SetupGuidePage.vue'),
  },
  {
    path: 'ai-agents',
    name: ROUTES.INDEX,
    meta: managers,
    beforeEnter: redirectOldTab,
    component: () => import('./pages/AiAgentsIndexPage.vue'),
  },
  {
    path: 'ai-agents/organization',
    name: ROUTES.ORG,
    meta: managers,
    component: () => import('./pages/AiOrgPage.vue'),
  },
  {
    path: 'ai-agents/store',
    name: ROUTES.STORE,
    meta: managers,
    component: () => import('./pages/AiAgentStorePage.vue'),
  },
  {
    path: 'ai-agents/deliveries',
    name: ROUTES.DELIVERIES,
    meta: managers,
    component: () => import('./pages/AiDeliveriesPage.vue'),
  },
  {
    path: 'ai-agents/routines',
    name: ROUTES.ROUTINES,
    meta: managers,
    component: () => import('./pages/AiRoutinesPage.vue'),
  },
  {
    path: 'ai-agents/new',
    name: ROUTES.NEW,
    meta: managers,
    component: () => import('./pages/AiAgentFormPage.vue'),
  },
  {
    path: 'ai-agents/:agentId(\\d+)',
    name: ROUTES.EDIT,
    meta: managers,
    component: () => import('./pages/AiAgentFormPage.vue'),
  },
  {
    // The comment agent had its page here: it is the Relacionamento of the
    // Equipe de IA now. Saved links go there.
    path: 'ai-agents/comments',
    meta: managers,
    redirect: to => ({
      name: ROUTES.COMMENT_AGENT,
      params: to.params,
      query: to.query,
      hash: to.hash,
    }),
  },
  {
    path: 'ai-routers',
    name: ROUTES.ROUTERS,
    meta: managers,
    component: () => import('./pages/AiRoutersIndexPage.vue'),
  },
  {
    path: 'ai-routers/new',
    name: ROUTES.ROUTER_NEW,
    meta: managers,
    component: () => import('./pages/AiRouterFormPage.vue'),
  },
  {
    path: 'ai-routers/:routerId(\\d+)',
    name: ROUTES.ROUTER_EDIT,
    meta: managers,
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
    meta: managers,
    beforeEnter: keepKnowledgeTab,
    component: () => import('./pages/AiKnowledgePage.vue'),
  },
  {
    // The company memory had its own page: it is a tab of the knowledge page now.
    path: 'ai-memory',
    name: ROUTES.MEMORY,
    meta: managers,
    redirect: to => ({
      name: ROUTES.KNOWLEDGE,
      params: to.params,
      query: { aba: KNOWLEDGE_TABS.MEMORY },
    }),
  },
  {
    // Uso e auditoria da IA: the daily audit (Resumo do dia, Conversas), the
    // runs, the Histórico and the costs. Administrators see every tab; an
    // attendant sees only their own audit summary, when the administrator
    // shares it (the page decides, the API checks again).
    path: 'ai-activity',
    name: ROUTES.ACTIVITY,
    meta: {
      permissions: ['administrator', 'agent', 'custom_role'],
      featureFlag: FEATURE_FLAGS.AI_AGENTS,
    },
    beforeEnter: keepActivityTab,
    component: () => import('./pages/AiActivityPage.vue'),
  },
  {
    // Auditoria da IA had its own page: it is in the tabs of the page above
    // now. Saved links keep their tab and the day (?dia=). The meta is for the
    // command bar only (a redirect has no guard of its own).
    path: 'ai-audit',
    name: ROUTES.AUDIT,
    meta: administrators,
    redirect: to => ({
      name: ROUTES.ACTIVITY,
      params: to.params,
      query: activityQuery(to.query),
      hash: to.hash,
    }),
  },
  {
    // The conversations of a period and their audit (command bar only).
    path: 'ai-audit/conversations',
    name: ROUTES.AUDIT_CONVERSATIONS,
    meta: administrators,
    redirect: toTab(ROUTES.ACTIVITY, ACTIVITY_TABS.CONVERSATIONS),
  },
  {
    // Histórico was a tab of Atendimento: it is a tab of the page above now.
    // The address is for the command bar (administrators only).
    path: 'ai-history',
    name: ROUTES.HISTORY,
    meta: administrators,
    redirect: toTab(ROUTES.ACTIVITY, ACTIVITY_TABS.HISTORY),
  },
  {
    // Runs and costs had a page each: they are tabs of the page above now. Links
    // with filters (?failures=1) keep them.
    path: 'ai-runs',
    name: ROUTES.RUNS,
    meta: administrators,
    redirect: toTab(ROUTES.ACTIVITY, ACTIVITY_TABS.RUNS),
  },
  {
    path: 'ai-usage',
    name: ROUTES.USAGE,
    meta: administrators,
    redirect: toTab(ROUTES.ACTIVITY, ACTIVITY_TABS.COSTS),
  },
];
