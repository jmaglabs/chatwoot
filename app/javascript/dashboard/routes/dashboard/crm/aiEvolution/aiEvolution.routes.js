import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export const AI_EVOLUTION_ROUTE = 'crm_ai_evolution';

export const routes = [
  {
    path: 'crm/ai-evolution',
    name: AI_EVOLUTION_ROUTE,
    meta: {
      permissions: ['administrator'],
      featureFlag: FEATURE_FLAGS.AI_AGENTS,
    },
    component: () => import('./CrmAiEvolutionPage.vue'),
  },
];
