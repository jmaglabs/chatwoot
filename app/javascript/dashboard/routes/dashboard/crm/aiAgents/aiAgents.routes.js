import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { ROUTES } from './helpers';

const administrators = {
  permissions: ['administrator'],
  featureFlag: FEATURE_FLAGS.AI_AGENTS,
};

export const routes = [
  {
    path: 'ai-agents',
    name: ROUTES.INDEX,
    meta: administrators,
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
];
